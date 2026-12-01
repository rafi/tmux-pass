#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/utils.sh
source "${CURRENT_DIR}/scripts/utils.sh"

# tmux 3.8 added modal floating panes (new-pane -O). They work like popups but
# are real panes, so the picker can manage them like its split.
supports_modal_pane() {
  tmux list-commands new-pane 2>/dev/null | grep -q '^new-pane ([a-z]*) \[-[A-Za-z]*O'
}

# Prints "WIDTH HEIGHT" for @pass-popup-size, which is one size for both or
# WIDTH,HEIGHT. Each is a number of cells or a percentage of the window.
popup_size() {
  local -r size="$1"
  local width="${size%%,*}" height="${size#*,}"
  if [[ ! "$width" =~ ^[0-9]+%?$ || ! "$height" =~ ^[0-9]+%?$ ]]; then
    display_message "invalid @pass-popup-size '$size', using 70%"
    width=70% height=70%
  fi
  echo "$width $height"
}

# center SIZE DIMENSION prints the -X or -Y offset that centers a modal pane
# of SIZE. DIMENSION is window_width or window_height. new-pane does not
# center by itself, unlike display-popup.
center() {
  if [[ "$1" == *% ]]; then
    echo "$(((100 - ${1%\%}) / 2))%"
  else
    echo "#{e|/|:#{e|-|:#{$2},$1},2}"
  fi
}

main() {
  local -r opt_key="$(get_tmux_option "@pass-key" "b")"
  local -r opt_size="$(get_tmux_option "@pass-window-size" "10")"
  local -r opt_popup="$(get_tmux_option "@pass-popup" "off")"
  local -r opt_popup_size="$(get_tmux_option "@pass-popup-size" "70%")"
  local -r picker="$CURRENT_DIR/scripts/main.sh '#{pane_id}'"
  local open width height

  read -r width height <<<"$(popup_size "$opt_popup_size")"

  if [ "$opt_popup" != "on" ]; then
    open="tmux split-window -l $opt_size \"$picker split\""
  elif supports_modal_pane; then
    open="tmux new-pane -O -x $width -y $height"
    open+=" -X '$(center "$width" window_width)' -Y '$(center "$height" window_height)'"
    open+=" \"$picker modal\""
  else
    open="tmux display-popup -E -w $width -h $height \"$picker popup\""
  fi
  tmux bind-key "$opt_key" run "$open"
}

main "$@"
