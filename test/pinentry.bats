#!/usr/bin/env bats

load test_helper

PASSPHRASE=test-passphrase

setup_file() {
  setup_gpg "$PASSPHRASE"
}

teardown_file() {
  teardown_gpg
}

setup() {
  setup_sandbox
  setup_store
  add_entry web/github.com 'gh-s3cret' 'login: octocat'
  add_entry web/gitlab.com 'gl-s3cret' 'username: tanuki'
  # Forget the passphrase, as when gpg-agent restarts or its cache expires.
  gpgconf --reload gpg-agent
}

teardown() {
  teardown_sandbox
}

# Starts tmux, applies `set-option -g` NAME VALUE pairs, loads the plugin and
# presses its key. The picker then asks for the passphrase before fzf starts.
launch_picker_with() {
  start_tmux
  while (($#)); do
    tmux set-option -g "$1" "$2"
    shift 2
  done
  load_plugin
  attach_client
  launch_picker
}

# Types the passphrase into pinentry, then pastes an entry from the list.
unlock_and_paste() {
  press -l "$PASSPHRASE"
  press Enter

  wait_for_screen 'enter=paste'
  press -l github
  wait_for_screen '1/2'
  wait_for_screen 'gh-s3cret'
  press Enter

  wait_for_picker_close
  wait_for_pane "$TARGET_PANE" 'gh-s3cret'
}

@test "a locked key asks for its passphrase in the picker before listing" {
  launch_picker_with
  wait_for_screen 'Passphrase'

  unlock_and_paste
}

@test "with @pass-popup a locked key asks in the popup without zooming" {
  launch_picker_with @pass-popup on
  wait_for_screen 'Passphrase'
  run tmux display-message -p -t "$TARGET_PANE" '#{window_zoomed_flag}'
  assert_output 0

  unlock_and_paste
}

@test "an unlocked key opens the list without zooming the picker" {
  gpg --batch --quiet --pinentry-mode loopback --passphrase "$PASSPHRASE" \
    --decrypt "$PASSWORD_STORE_DIR/web/github.com.gpg" >/dev/null
  launch_picker_with
  wait_for_screen 'enter=paste'

  run tmux display-message -p -t "$TARGET_PANE" '#{window_zoomed_flag}'
  assert_output 0
  wait_for_screen 'gh-s3cret'
}
