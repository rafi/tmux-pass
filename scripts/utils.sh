#!/usr/bin/env bash

# ------------------------------------------------------------------------------

get_tmux_option() {
  local option=$1
  local default_value=$2
  local option_value; option_value=$(tmux show-option -gqv "$option")

  if [[ -z "$option_value" ]]; then
    echo "$default_value"
  else
    echo "$option_value"
  fi
}

display_message() {
  tmux display-message "tmux-pass: $1"
}

is_cmd_exists() {
  command -v "$1" &> /dev/null
  return $?
}

# xclip and xsel keep running to serve the clipboard. setsid moves them out of
# the picker pane's process group, which tmux hangs up when the pane closes.
# --wait returns only once they own the clipboard and went to the background.
copy_to_clipboard() {
  if [[ "$(uname)" == "Darwin" ]] && is_cmd_exists "pbcopy"; then
    printf '%s' "$1" | pbcopy
  elif [[ "$(uname)" == "Linux" ]] && is_cmd_exists "xsel"; then
    printf '%s' "$1" | setsid --fork --wait xsel --clipboard --input
  elif [[ "$(uname)" == "Linux" ]] && is_cmd_exists "xclip"; then
    printf '%s' "$1" | setsid --fork --wait xclip -selection clipboard -in
  else
    return 1
  fi
}

clear_clipboard() {
  local -r SEC="$1"

  if [[ "$(uname)" == "Darwin" ]] && is_cmd_exists "pbcopy"; then
    tmux run-shell -b "sleep $SEC && echo '' | pbcopy"
  elif [[ "$(uname)" == "Linux" ]] && is_cmd_exists "xsel"; then
    tmux run-shell -b "sleep $SEC && xsel -c -b"
  elif [[ "$(uname)" == "Linux" ]] && is_cmd_exists "xclip"; then
    tmux run-shell -b "sleep $SEC && echo '' | xclip -selection clipboard -in"
  else
    return 1
  fi
}
