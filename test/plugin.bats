#!/usr/bin/env bats

load test_helper

setup() {
  setup_sandbox
  start_tmux
}

teardown() {
  teardown_sandbox
}

@test "binds prefix + b to open the picker in a 10-line split" {
  load_plugin

  run tmux list-keys -T prefix b

  assert_success
  assert_output --partial 'split-window -l 10'
  assert_output --partial "$REPO_DIR/scripts/main.sh '#{pane_id}'"
}

@test "honours @pass-key and @pass-window-size" {
  tmux set-option -g @pass-key P
  tmux set-option -g @pass-window-size 15
  load_plugin

  run tmux list-keys -T prefix P

  assert_success
  assert_output --partial 'split-window -l 15'
  assert_output --partial "$REPO_DIR/scripts/main.sh"
}
