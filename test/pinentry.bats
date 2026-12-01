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

@test "a locked key asks for its passphrase in the picker before listing" {
  start_tmux
  load_plugin
  attach_client
  launch_picker
  wait_for_pane "$PICKER_PANE" 'Passphrase'
  tmux send-keys -t "$PICKER_PANE" -l "$PASSPHRASE"
  tmux send-keys -t "$PICKER_PANE" Enter

  wait_for_pane "$PICKER_PANE" 'enter=paste'
  tmux send-keys -t "$PICKER_PANE" -l github
  wait_for_pane "$PICKER_PANE" '1/2'
  wait_for_pane "$PICKER_PANE" 'gh-s3cret'
  tmux send-keys -t "$PICKER_PANE" Enter

  wait_for_picker_close
  wait_for_pane "$TARGET_PANE" 'gh-s3cret'
}

@test "an unlocked key opens the list without zooming the picker" {
  gpg --batch --quiet --pinentry-mode loopback --passphrase "$PASSPHRASE" \
    --decrypt "$PASSWORD_STORE_DIR/web/github.com.gpg" >/dev/null
  start_tmux
  load_plugin
  attach_client
  open_picker

  run tmux display-message -p -t "$PICKER_PANE" '#{window_zoomed_flag}'
  assert_output 0
  wait_for_pane "$PICKER_PANE" 'gh-s3cret'
}
