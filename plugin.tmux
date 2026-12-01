#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/utils.sh
source "${CURRENT_DIR}/scripts/utils.sh"

# tmux 3.8 added modal floating panes (new-pane -O). They work like popups but
# are real panes, so the picker can manage them like its split.
supports_modal_pane() {
  tmux list-commands new-pane 2>/dev/null | grep -q '^new-pane ([a-z]*) \[-[A-Za-z]*O'
}

main() {
  local -r opt_key="$(get_tmux_option "@pass-key" "b")"
  local -r opt_size="$(get_tmux_option "@pass-window-size" "10")"
  local -r opt_popup="$(get_tmux_option "@pass-popup" "off")"
  local -r picker="$CURRENT_DIR/scripts/main.sh '#{pane_id}'"
  local open

  if [ "$opt_popup" != "on" ]; then
    open="tmux split-window -l $opt_size \"$picker split\""
  elif supports_modal_pane; then
    open="tmux new-pane -O -x 70% -y 70% -X 15% -Y 15% \"$picker modal\""
  else
    open="tmux display-popup -E -w 70% -h 70% \"$picker popup\""
  fi

  tmux bind-key "$opt_key" run "$open"
}

main "$@"
