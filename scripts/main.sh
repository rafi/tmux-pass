#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/utils.sh
source "${CURRENT_DIR}/utils.sh"

if command -v direnv >/dev/null 2>&1; then
  eval "$(direnv export bash)"
fi

OPT_COPY_TO_CLIPBOARD="$(get_tmux_option "@pass-copy-to-clipboard" "off")"
OPT_HIDE_PREVIEW="$(get_tmux_option "@pass-hide-preview" "off")"
OPT_HIDE_PW_FROM_PREVIEW="$(get_tmux_option "@pass-hide-pw-from-preview" "off")"
OPT_DISABLE_SPINNER="$(get_tmux_option "@pass-enable-spinner" "on")"
OPT_KEY_PREVIEW_TOGGLE="$(get_tmux_option "@pass-key-preview-toggle" "tab")"
OPT_CLIPBOARD_CLEAR_SECONDS="$(get_tmux_option "@pass-clipboard-clear-seconds" "30")"

spinner_pid=""

# ------------------------------------------------------------------------------

# Taken from:
# https://github.com/yardnsm/dotfiles/blob/master/_setup/utils/spinner.sh
show_spinner() {
  local -r MSG="$1"
  local -r FRAMES="⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
  local -r DELAY=0.05

  local i=0
  local current_symbol

  trap 'exit 0' SIGTERM

  while true; do
    current_symbol="${FRAMES:i++%${#FRAMES}:1}"
    printf "\\e[0;34m%s\\e[0m  %s" "$current_symbol" "$MSG"
    printf "\\r"
    sleep $DELAY
  done

  return $?
}

spinner_start() {
  if [ "$OPT_DISABLE_SPINNER" = "on" ]; then
    tput civis
    show_spinner "$1" &
    spinner_pid=$!
  fi
}

spinner_stop() {
  if [ "$OPT_DISABLE_SPINNER" = "on" ]; then
    tput cnorm
    kill "$spinner_pid" &>/dev/null
    spinner_pid=""
  fi
}

# ------------------------------------------------------------------------------

get_items() {
  pushd "${PASSWORD_STORE_DIR:-$HOME/.password-store}" 1>/dev/null || exit 2
  find . -type f -name '*.gpg' | sed 's/\.gpg$//' | sed 's/^\.\///' | sort
  popd 1>/dev/null || exit 2
}

get_password() {
  pass show "${1}" | head -n1
}

get_otp() {
  pass otp "${1}" | head -n1
}

# Prints the value of the first user, login or username field, in that order.
# Only "name: value" lines after the password line count, and the value
# keeps any further colons.
get_login() {
  pass show "${1}" | awk '
    NR == 1 { next }
    {
      i = index($0, ":")
      if (!i) next
      name = tolower(substr($0, 1, i - 1))
      value = substr($0, i + 1)
      gsub(/^[ \t]+|[ \t]+$/, "", name)
      gsub(/^[ \t]+|[ \t]+$/, "", value)
      if (value != "" && !(name in fields)) fields[name] = value
    }
    END {
      n = split("user login username", names, " ")
      for (j = 1; j <= n; j++) {
        if (names[j] in fields) {
          print fields[names[j]]
          exit
        }
      }
    }'
}

# Decrypts the first entry, so a locked key asks for its passphrase now. fzf
# runs previews without a terminal, where pinentry-curses cannot prompt. The
# first try fails fast instead of prompting, so a split only zooms to fit the
# prompt when the key is locked. Popups are large enough as they are.
unlock_key() {
  local first="${1%%$'\n'*}"
  if [ -z "$first" ]; then
    return
  fi
  if PASSWORD_STORE_GPG_OPTS="${PASSWORD_STORE_GPG_OPTS:-} --pinentry-mode error" \
    pass show "$first" &>/dev/null; then
    return
  fi
  if [ "$PICKER_MODE" = "split" ]; then
    zoom_pane
    pass show "$first" >/dev/null
    zoom_pane
  else
    pass show "$first" >/dev/null
  fi
}

# Toggles zoom of the picker pane. tmux resizes the pane's terminal shortly
# after resize-pane returns, so wait until its size changed.
zoom_pane() {
  local size
  size="$(stty size)"
  tmux resize-pane -Z -t "$TMUX_PANE"
  for _ in {1..20}; do
    if [ "$(stty size)" != "$size" ]; then
      return
    fi
    sleep 0.1
  done
}

# ------------------------------------------------------------------------------

main() {
  local -r ACTIVE_PANE="$1"

  local items
  local sel
  local passwd
  local login
  local header="enter=paste, alt-enter=user, alt-space=otp, ctrl-e=edit, ctrl-d=delete"
  local preview_cmd
  local -a fzf_opts=(
    --no-multi
    --tiebreak=begin
    --inline-info
    --bind=alt-enter:accept
    '--expect=enter,ctrl-e,ctrl-d,ctrl-c,esc,alt-enter,alt-space'
  )

  if [ "$OPT_HIDE_PREVIEW" = "on" ]; then
    fzf_opts+=(--preview-window=hidden)
  fi

  if [ "$OPT_HIDE_PW_FROM_PREVIEW" = "on" ]; then
    preview_cmd='pass show {} | tail -n+2'
  else
    preview_cmd='pass show {}'
  fi

  if [ -n "$OPT_KEY_PREVIEW_TOGGLE" ]; then
    fzf_opts+=(--bind="$OPT_KEY_PREVIEW_TOGGLE:toggle-preview")
    header="$header, $OPT_KEY_PREVIEW_TOGGLE=preview"
  fi

  spinner_start "Fetching items"
  items="$(get_items)"
  spinner_stop
  unlock_key "$items"

  sel="$(echo "$items" |
    fzf "${fzf_opts[@]}" --preview="$preview_cmd" --header="$header")"

  # fzf exits with 1 when nothing matched the query.
  if [ $? -gt 1 ]; then
    echo "error: unable to complete command - check/report errors above"
    echo "You can also set the fzf path in options (see readme)."
    read -r
    exit
  fi

  key=$(head -1 <<<"$sel")
  text=$(tail -n +2 <<<"$sel")

  if [ -z "$text" ]; then
    exit 0
  fi

  case $key in

  enter)
    spinner_start "Fetching password"
    passwd="$(get_password "$text")"
    spinner_stop

    if [ "$OPT_COPY_TO_CLIPBOARD" = "on" ]; then
      copy_to_clipboard "$passwd"
      clear_clipboard "$OPT_CLIPBOARD_CLEAR_SECONDS"
    else
      tmux send-keys -t "$ACTIVE_PANE" -- "$passwd"
    fi
    ;;

  alt-enter)
    spinner_start "Fetching username"
    login="$(get_login "$text")"
    spinner_stop

    if [ "$OPT_COPY_TO_CLIPBOARD" = "on" ]; then
      copy_to_clipboard "$login"
    else
      tmux send-keys -t "$ACTIVE_PANE" -- "$login"
    fi
    ;;

  alt-space)
    spinner_start "Fetching otp"
    otp="$(get_otp "$text")"
    spinner_stop

    if [ "$OPT_COPY_TO_CLIPBOARD" = "on" ]; then
      copy_to_clipboard "$otp"
      clear_clipboard "$OPT_CLIPBOARD_CLEAR_SECONDS"
    else
      tmux send-keys -t "$ACTIVE_PANE" -- "$otp"
    fi
    ;;

  ctrl-e)
    pass edit "$text" || true
    main "$@"
    ;;

  ctrl-d)
    pass rm "$text"
    main "$@"
    ;;

  esac
}

# Tests source this file to call its functions without opening the picker.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  # How plugin.tmux opened the picker: split, modal (a floating pane) or popup
  # (display-popup, which is not a pane).
  PICKER_MODE="${2:-split}"
  # pinentry-curses prompts on GPG_TTY, so point it at the picker.
  GPG_TTY="$(tty)"
  export GPG_TTY
  # The picker pane closes when done, even if the user keeps exited panes.
  if [ "$PICKER_MODE" != "popup" ]; then
    tmux set-option -p -t "$TMUX_PANE" remain-on-exit off
  fi
  main "$@"
fi
