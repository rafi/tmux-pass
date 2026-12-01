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
  add_entry web/github.com 'gh-s3cret' 'login: octocat'
  add_entry web/gitlab.com 'gl-s3cret' 'username: tanuki'
}

teardown() {
  teardown_sandbox
}

# Starts tmux, applies `set-option -g` NAME VALUE pairs, loads the plugin and
# opens the picker. Options must be set first, the picker reads them on start.
open_picker_with() {
  start_tmux
  while (($#)); do
    tmux set-option -g "$1" "$2"
    shift 2
  done
  load_plugin
  attach_client
  open_picker
}

# filter QUERY COUNT types QUERY into fzf and waits until it shows COUNT, such
# as 1/2. fzf filters in the background, so a key sent sooner would act on the
# previously selected entry.
filter() {
  press -l "$1"
  wait_for_screen "$2"
}

@test "@pass-popup opens the picker in a popup and types the password" {
  open_picker_with @pass-popup on
  if has_modal_panes; then
    run tmux list-panes -t test -F '#{pane_modal_flag}'
    assert_output "$(printf '0\n1')"
  else
    run tmux list-panes -t test -F '#{pane_id}'
    assert_output "$TARGET_PANE"
  fi
  filter github 1/2
  press Enter

  wait_for_picker_close
  wait_for_pane "$TARGET_PANE" 'gh-s3cret'
}

@test "@pass-popup closes the popup on esc without typing anything" {
  open_picker_with @pass-popup on
  press Escape

  wait_for_picker_close
  run pane_text "$TARGET_PANE"
  assert_output ''
}

@test "@pass-popup closes the popup after pasting when remain-on-exit is on" {
  open_picker_with @pass-popup on remain-on-exit on
  filter github 1/2
  press Enter

  wait_for_pane "$TARGET_PANE" 'gh-s3cret'
  wait_for_picker_close
}

# assert_popup WIDTHxHEIGHT checks the popup's size, border included, and that
# it is centered in the 240x48 window. tmux rounds the offsets of the two
# popup kinds differently, and 3.2 places display-popup a row higher, so
# centered allows three cells of difference.
assert_popup() {
  local box size left top
  box="$(wait_for_output popup_box "^$1 ")"
  read -r size left top <<<"$box"
  local width="${size%x*}" height="${size#*x}"
  local right=$((240 - left - width)) bottom=$((48 - top - height))
  if ((left - right > 3 || right - left > 3 || top - bottom > 3 || bottom - top > 3)); then
    fail "popup $box is not centered: margins $left/$right, $top/$bottom"
  fi
}

@test "@pass-popup-size sets the popup size in percent" {
  open_picker_with @pass-popup on @pass-popup-size 50%,40%

  assert_popup 120x19
}

@test "@pass-popup-size sets the popup size in cells" {
  open_picker_with @pass-popup on @pass-popup-size 100,20

  assert_popup 100x20
}

@test "@pass-popup-size uses one size for both dimensions" {
  open_picker_with @pass-popup on @pass-popup-size 50%

  assert_popup 120x24
}

@test "an invalid @pass-popup-size falls back to 70%" {
  open_picker_with @pass-popup on @pass-popup-size big

  assert_popup 168x33
}

@test "enter types the selected password into the original pane" {
  open_picker_with
  filter github 1/2
  press Enter

  wait_for_picker_close
  wait_for_pane "$TARGET_PANE" 'gh-s3cret'
  run pane_text "$TARGET_PANE"
  refute_output --partial 'gl-s3cret'
}

@test "enter types a password that starts with a dash" {
  add_entry web/dash.example '-123456'
  open_picker_with
  filter dash 1/3
  press Enter

  wait_for_picker_close
  wait_for_pane "$TARGET_PANE" '^-123456$'
}

@test "the picker closes after pasting when remain-on-exit is on" {
  open_picker_with remain-on-exit on
  filter github 1/2
  press Enter

  wait_for_pane "$TARGET_PANE" 'gh-s3cret'
  wait_for_picker_close
}

@test "alt-enter types the selected username into the original pane" {
  open_picker_with
  filter gitlab 1/2
  press M-Enter

  wait_for_picker_close
  wait_for_pane "$TARGET_PANE" 'tanuki'
  run pane_text "$TARGET_PANE"
  refute_output --partial 'gl-s3cret'
}

@test "alt-space types the current OTP code into the original pane" {
  add_entry web/otp.example 'otp-s3cret' "$OTP_URI"
  open_picker_with
  filter otp.ex 1/3
  local before after
  before="$(otp_code)"
  press M-Space

  wait_for_picker_close
  wait_for_pane "$TARGET_PANE" '[0-9]{6}'
  after="$(otp_code)"
  run pane_text "$TARGET_PANE"
  assert_regex "$output" "^($before|$after)\$"
}

@test "@pass-copy-to-clipboard copies the password and clears it later" {
  use_system_clipboard
  open_picker_with @pass-copy-to-clipboard on @pass-clipboard-clear-seconds 1
  filter github 1/2
  press Enter

  wait_for_picker_close
  wait_for_output clipboard '^gh-s3cret$'
  wait_for_output 'clipboard | grep -c gh-s3cret' '^0$'
  run pane_text "$TARGET_PANE"
  assert_output ''
}

@test "@pass-copy-to-clipboard copies to the Wayland clipboard" {
  start_wayland
  open_picker_with @pass-copy-to-clipboard on @pass-clipboard-clear-seconds 1
  filter github 1/2
  press Enter

  wait_for_picker_close
  wait_for_output clipboard '^gh-s3cret$'
  wait_for_output 'clipboard | grep -c gh-s3cret' '^0$'
  run pane_text "$TARGET_PANE"
  assert_output ''
}

@test "@pass-copy-to-clipboard copies the username instead of typing it" {
  use_system_clipboard
  open_picker_with @pass-copy-to-clipboard on
  filter gitlab 1/2
  press M-Enter

  wait_for_picker_close
  wait_for_output clipboard '^tanuki$'
  run pane_text "$TARGET_PANE"
  assert_output ''
}

@test "esc closes the picker without typing anything" {
  open_picker_with
  press Escape

  wait_for_picker_close
  run pane_text "$TARGET_PANE"
  assert_output ''
}

@test "ctrl-d deletes the entry and returns to the picker" {
  open_picker_with
  filter gitlab 1/2
  press C-d
  wait_for_screen 'Are you sure'
  press y Enter

  wait_for_screen 'enter=paste'
  wait_for_screen '1/1'
  run pass ls
  refute_output --partial gitlab.com
  assert_output --partial github.com
}

@test "ctrl-e edits the entry and returns to the picker" {
  local editor="$BATS_TEST_TMPDIR/editor"
  cat >"$editor" <<'EOF'
#!/bin/sh
echo "note: edited" >>"$1"
EOF
  chmod +x "$editor"
  export EDITOR="$editor"
  open_picker_with
  filter github 1/2
  press C-e

  wait_for_output 'pass show web/github.com' 'note: edited'
  wait_for_screen 'enter=paste'
}

@test "preview shows the entry and tab hides it" {
  open_picker_with
  press github
  wait_for_screen 'gh-s3cret'
  run screen_text
  assert_output --partial 'tab=preview'

  press Tab

  wait_for_output 'screen_text | grep -c gh-s3cret' '^0$'
}

@test "@pass-key-preview-toggle replaces tab as the preview toggle" {
  open_picker_with @pass-key-preview-toggle ctrl-p
  press github
  wait_for_screen 'gh-s3cret'
  run screen_text
  assert_output --partial 'ctrl-p=preview'
  refute_output --partial 'tab=preview'

  press C-p

  wait_for_output 'screen_text | grep -c gh-s3cret' '^0$'
}

@test "@pass-hide-preview starts with the preview hidden" {
  open_picker_with @pass-hide-preview on
  filter github 1/2
  run screen_text
  refute_output --partial '╭'

  press Tab

  wait_for_screen 'octocat'
}

@test "@pass-hide-pw-from-preview shows the entry without its password" {
  open_picker_with @pass-hide-pw-from-preview on
  press github

  wait_for_screen 'octocat'
  run screen_text
  refute_output --partial 'gh-s3cret'
}

@test "enter without a matching entry closes the picker quietly" {
  open_picker_with
  filter no-such-entry 0/2
  press Enter

  wait_for_picker_close
  run pane_text "$TARGET_PANE"
  assert_output ''
}

@test "enter on an empty store types nothing" {
  pass rm --force --recursive web >/dev/null
  open_picker_with
  wait_for_screen '1/1'
  press Enter

  wait_for_picker_close
  run pane_text "$TARGET_PANE"
  assert_output ''
}
