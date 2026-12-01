#!/usr/bin/env bats

load test_helper

setup_file() {
  setup_gpg
}

teardown_file() {
  teardown_gpg
}

setup() {
  setup_sandbox
  setup_store
  start_tmux
}

teardown() {
  teardown_sandbox
}

source_main() {
  # shellcheck source=scripts/main.sh
  source "$REPO_DIR/scripts/main.sh"
}

@test "get_items lists entries sorted, without the .gpg suffix" {
  add_entry web/github.com pw
  add_entry email/work pw
  add_entry bank pw
  source_main

  run get_items

  assert_success
  assert_output "$(printf '%s\n' bank email/work web/github.com)"
}

@test "get_items prints nothing for an empty store" {
  source_main

  run get_items

  assert_success
  assert_output ''
}

@test "get_items keeps .gpg inside an entry name" {
  add_entry www.gpg4win.org pw
  source_main

  run get_items

  assert_output www.gpg4win.org
}

@test "get_password prints only the first line" {
  add_entry site 'p4ss word' 'login: alice' 'url: https://example.com'
  source_main

  run get_password site

  assert_output 'p4ss word'
}

@test "get_password keeps a leading dash" {
  add_entry site '-n -e secret'
  source_main

  run get_password site

  assert_output '-n -e secret'
}

@test "get_otp prints the current code" {
  add_entry site pw "$OTP_URI"
  source_main
  local before after
  before="$(otp_code)"

  run get_otp site

  after="$(otp_code)"
  assert_success
  assert_regex "$output" "^($before|$after)\$"
}

@test "copy_to_clipboard copies the exact text" {
  use_system_clipboard
  source_main

  (copy_to_clipboard '-n s3cret') 3>&-

  run clipboard
  assert_output '-n s3cret'
}

@test "the X clipboard is served by xsel when it is installed" {
  if ! command -v xsel >/dev/null; then
    skip "xsel is not installed"
  fi
  start_xvfb
  source_main

  (copy_to_clipboard s3cret) 3>&-

  x_clipboard_owner xsel
  run clipboard
  assert_output s3cret
}

@test "the X clipboard is served by xclip when xsel is missing" {
  if command -v xsel >/dev/null; then
    skip "xsel is installed and takes precedence"
  fi
  start_xvfb
  source_main

  (copy_to_clipboard s3cret) 3>&-

  x_clipboard_owner xclip
  run clipboard
  assert_output s3cret
}

@test "clear_clipboard empties the clipboard after the delay" {
  # Restart tmux after the clipboard setup, so the clearing job sees DISPLAY.
  teardown_sandbox
  use_system_clipboard
  start_tmux
  set_clipboard s3cret
  source_main

  clear_clipboard 1

  run clipboard
  assert_output s3cret
  wait_for_output 'clipboard | grep -c s3cret' '^0$'
}

@test "copy_to_clipboard copies the exact text on Wayland" {
  start_wayland
  source_main

  (copy_to_clipboard '-n s3cret') 3>&-

  run clipboard
  assert_output '-n s3cret'
}

@test "copy_to_clipboard prefers Wayland when X runs too" {
  start_xvfb
  start_wayland
  source_main

  (copy_to_clipboard s3cret) 3>&-

  run wl-paste --no-newline
  assert_output s3cret
}

@test "clear_clipboard empties the Wayland clipboard after the delay" {
  # Restart tmux after sway, so the clearing job runs with its WAYLAND_DISPLAY.
  teardown_sandbox
  start_wayland
  start_tmux
  printf s3cret | wl-copy 3>&-
  source_main

  clear_clipboard 1

  run clipboard
  assert_output s3cret
  wait_for_output 'clipboard | grep -c s3cret' '^0$'
}

@test "get_login reads the login field" {
  add_entry site pw 'login: alice'
  source_main

  run get_login site

  assert_output alice
}

@test "get_login reads the username field" {
  add_entry site pw 'username: bob'
  source_main

  run get_login site

  assert_output bob
}

@test "get_login matches the field name case-insensitively" {
  add_entry site pw 'User: carol'
  source_main

  run get_login site

  assert_output carol
}

@test "get_login prefers user over login" {
  add_entry site pw 'login: second' 'user: first'
  source_main

  run get_login site

  assert_output first
}

@test "get_login prints nothing without a username field" {
  add_entry site pw 'url: https://example.com'
  source_main

  run get_login site

  assert_output ''
}

@test "get_login never returns the password line" {
  add_entry site 'superuser1' 'url: https://example.com'
  source_main

  run get_login site

  assert_output ''
}

@test "get_login ignores fields whose value mentions login" {
  add_entry site pw 'url: https://login.example.com'
  source_main

  run get_login site

  assert_output ''
}

@test "get_login keeps quotes and colons in the value" {
  add_entry site pw "user: o'brien:admin"
  source_main

  run get_login site

  assert_output "o'brien:admin"
}

@test "options fall back to their defaults when unset" {
  source_main

  assert_equal "$OPT_COPY_TO_CLIPBOARD" off
  assert_equal "$OPT_HIDE_PREVIEW" off
  assert_equal "$OPT_HIDE_PW_FROM_PREVIEW" off
  assert_equal "$OPT_DISABLE_SPINNER" on
  assert_equal "$OPT_KEY_PREVIEW_TOGGLE" tab
  assert_equal "$OPT_CLIPBOARD_CLEAR_SECONDS" 30
}

@test "options are read from tmux" {
  tmux set-option -g @pass-copy-to-clipboard on
  tmux set-option -g @pass-hide-preview on
  tmux set-option -g @pass-hide-pw-from-preview on
  tmux set-option -g @pass-enable-spinner off
  tmux set-option -g @pass-key-preview-toggle ctrl-p
  tmux set-option -g @pass-clipboard-clear-seconds 5
  source_main

  assert_equal "$OPT_COPY_TO_CLIPBOARD" on
  assert_equal "$OPT_HIDE_PREVIEW" on
  assert_equal "$OPT_HIDE_PW_FROM_PREVIEW" on
  assert_equal "$OPT_DISABLE_SPINNER" off
  assert_equal "$OPT_KEY_PREVIEW_TOGGLE" ctrl-p
  assert_equal "$OPT_CLIPBOARD_CLEAR_SECONDS" 5
}
