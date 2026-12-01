# Shared setup for the bats suites. Every test runs against real gpg, pass,
# tmux and fzf, isolated in bats' temporary directories.

bats_load_library bats-support
bats_load_library bats-assert

REPO_DIR="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

# Point tmux, gpg and pass at the bats run directory as soon as a test file
# loads. A failing setup must never leave a test talking to the user's own
# tmux server, keyring, password store or clipboard.
unset TMUX DISPLAY WAYLAND_DISPLAY
export TMUX_TMPDIR="${BATS_RUN_TMPDIR:?}"
export GNUPGHOME="$BATS_RUN_TMPDIR/gnupg"
export PASSWORD_STORE_DIR="$BATS_RUN_TMPDIR/store"
export SHELL=/bin/sh
unset FZF_DEFAULT_OPTS FZF_DEFAULT_OPTS_FILE FZF_DEFAULT_COMMAND

# setup_gpg [PASSPHRASE] creates one key per test file, because key generation
# is the slowest part of the setup. A key with a passphrase is unlocked through
# pinentry-curses, like a terminal-only setup does it.
setup_gpg() {
  export GNUPGHOME="$BATS_FILE_TMPDIR/gnupg"
  mkdir -m 700 "$GNUPGHOME"
  echo "pinentry-program $(command -v pinentry-curses)" >"$GNUPGHOME/gpg-agent.conf"
  gpg --batch --quiet --pinentry-mode loopback --passphrase "${1:-}" \
    --quick-gen-key 'tmux-pass test <test@example.invalid>' default default never
  GPG_KEY="$(gpg --list-keys --with-colons | awk -F: '$1 == "fpr" { print $10; exit }')"
  export GPG_KEY
}

teardown_gpg() {
  gpgconf --kill gpg-agent
}

# Gives each test its own tmux socket directory.
setup_sandbox() {
  export TMUX_TMPDIR="$BATS_TEST_TMPDIR"
}

# Gives each test an empty password store. Needs setup_gpg in setup_file.
setup_store() {
  export GNUPGHOME="$BATS_FILE_TMPDIR/gnupg"
  export PASSWORD_STORE_DIR="$BATS_TEST_TMPDIR/store"
  pass init "${GPG_KEY:?setup_gpg must run in setup_file}" >/dev/null
}

# Names the sockets explicitly, so this can only ever stop the test's servers.
teardown_sandbox() {
  tmux -S "$TMUX_TMPDIR/tmux-$(id -u)/default" kill-server 2>/dev/null || true
  outer kill-server 2>/dev/null || true
  if [[ -n "${XVFB_PID:-}" ]]; then
    kill "$XVFB_PID"
  fi
  if [[ -n "${SWAY_PID:-}" ]]; then
    kill "$SWAY_PID"
  fi
}

# Skips the test unless it runs on Linux, where it can start private X and
# Wayland servers.
require_linux() {
  if [[ "$(uname)" != "Linux" ]]; then
    skip "needs a private X or Wayland server, Linux only"
  fi
}

# Starts a private X server for clipboard tests. Xvfb picks a free display
# number and writes it to fd 4. Call it before start_tmux, because tmux
# run-shell jobs only see the environment the server started with.
start_xvfb() {
  require_linux
  local display_file="$BATS_TEST_TMPDIR/display"
  Xvfb -displayfd 4 -nolisten tcp 4>"$display_file" >/dev/null 2>&1 3>&- &
  XVFB_PID=$!
  wait_for_output "cat '$display_file'" '^[0-9]+$' >/dev/null
  DISPLAY=":$(cat "$display_file")"
  export DISPLAY
}

# Starts a headless sway as a private Wayland server for clipboard tests. Its
# socket goes into a runtime directory of the test's own. Sway offers the
# data-control protocol that wl-copy needs without a window. The noop seat
# lets it run without a login session, as on CI runners. Call it before
# start_tmux, like start_xvfb.
start_wayland() {
  require_linux
  export XDG_RUNTIME_DIR="$BATS_TEST_TMPDIR/runtime"
  mkdir -m 700 "$XDG_RUNTIME_DIR"
  echo 'xwayland disable' >"$BATS_TEST_TMPDIR/sway.conf"
  LIBSEAT_BACKEND=noop WLR_BACKENDS=headless WLR_RENDERER=pixman \
    WLR_LIBINPUT_NO_DEVICES=1 sway --config "$BATS_TEST_TMPDIR/sway.conf" \
    >"$BATS_TEST_TMPDIR/sway.log" 2>&1 3>&- &
  SWAY_PID=$!
  WAYLAND_DISPLAY="$(wait_for_output "ls '$XDG_RUNTIME_DIR'" '^wayland-[0-9]+$' |
    grep -E '^wayland-[0-9]+$')"
  export WAYLAND_DISPLAY
}

# Prepares the clipboard the plugin uses without Wayland: a private X server on
# Linux, the system pasteboard on macOS. macOS has no private pasteboard, so
# those tests only run on CI, never on a developer's own clipboard.
use_system_clipboard() {
  if [[ "$(uname)" == "Darwin" ]]; then
    if [[ "${CI:-}" != "true" ]]; then
      skip "would overwrite your macOS clipboard, runs on CI only"
    fi
  else
    start_xvfb
  fi
}

# Prints the clipboard of whichever display server the test started.
clipboard() {
  if [[ "$(uname)" == "Darwin" ]]; then
    pbpaste
  elif [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    wl-paste --no-newline 2>/dev/null
  else
    xclip -out -selection clipboard 2>/dev/null
  fi
}

# set_clipboard TEXT puts TEXT on the clipboard that clipboard() reads.
set_clipboard() {
  if [[ "$(uname)" == "Darwin" ]]; then
    printf '%s' "$1" | pbcopy
  elif [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    printf '%s' "$1" | wl-copy 3>&-
  else
    printf '%s' "$1" | xclip -in -selection clipboard 3>&-
  fi
}

# x_clipboard_owner TOOL succeeds when a TOOL process serves the clipboard of
# the test's X display, not one of the user's own displays.
x_clipboard_owner() {
  local pid
  for pid in $(pgrep -x "$1"); do
    if tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null | grep -qx "DISPLAY=$DISPLAY"; then
      return 0
    fi
  done
  return 1
}

# Secret of the TOTP entries the OTP tests store.
OTP_SECRET=JBSWY3DPEHPK3PXP
# shellcheck disable=SC2034 # Read by the test files.
OTP_URI="otpauth://totp/test?secret=$OTP_SECRET"

# Prints the TOTP code for OTP_SECRET at the current time.
otp_code() {
  oathtool --totp --base32 "$OTP_SECRET"
}

# add_entry NAME LINE... stores LINEs as the entry NAME.
add_entry() {
  local name="$1"
  shift
  printf '%s\n' "$@" | pass insert --multiline "$name" >/dev/null
}

# Starts a tmux server without user config. Its first pane runs cat, so text
# the plugin types into it shows up in capture-pane. Without a status line the
# screen holds only the panes, and a short escape-time passes Escape to fzf
# quickly. tmux 3.2 ignores -x and -y of a detached session, hence the resize.
start_tmux() {
  tmux -f /dev/null new-session -d -s test -c "$BATS_TEST_TMPDIR" cat
  tmux set-option -g window-size manual
  tmux resize-window -t test -x 240 -y 48
  tmux set-option -g status off
  tmux set-option -g escape-time 10
  # shellcheck disable=SC2034 # Read by the test files.
  TARGET_PANE="$(tmux display-message -p -t test '#{pane_id}')"
}

load_plugin() {
  tmux run-shell "$REPO_DIR/plugin.tmux"
}

# Runs tmux against a second server, which hosts the client of the test's
# server. That client is what a user looks at, popups included.
outer() {
  tmux -S "$BATS_TEST_TMPDIR/outer.sock" "$@"
}

# Attaches a client to the test's server from inside a pane of the outer
# server. Keys sent to that pane reach the client as typed input, so they go
# through the plugin's real key binding on every tmux version.
attach_client() {
  outer -f /dev/null new-session -d -s outer \
    'env -u TMUX tmux attach-session -t test' \; set-option -g status off \; \
    set-option -g window-size manual \; resize-window -t outer -x 240 -y 48
  wait_for_output 'tmux list-clients' . >/dev/null
}

# press KEY... types keys into the attached client.
press() {
  outer send-keys -t outer "$@"
}

# Prints what the attached client shows, popups included.
screen_text() {
  outer capture-pane -p -t outer
}

# wait_for_screen PATTERN waits until the client's screen matches.
wait_for_screen() {
  wait_for_output screen_text "$1" >/dev/null
}

# Presses prefix + KEY to open the picker.
launch_picker() {
  press C-b "${1:-b}"
}

# Opens the picker with prefix + KEY and waits until fzf shows its header.
open_picker() {
  launch_picker "$@"
  wait_for_screen 'enter=paste'
}

# Succeeds when tmux has modal floating panes, which @pass-popup then uses.
has_modal_panes() {
  tmux list-commands new-pane 2>/dev/null | grep -q '^new-pane ([a-z]*) \[-[A-Za-z]*O'
}

# wait_for_output CMD PATTERN polls CMD until its output matches PATTERN and
# prints that output.
wait_for_output() {
  local cmd="$1" pattern="$2" out
  for _ in $(seq 100); do
    out="$(eval "$cmd" 2>/dev/null)" || true
    if grep -qE -- "$pattern" <<<"$out"; then
      printf '%s\n' "$out"
      return 0
    fi
    sleep 0.1
  done
  echo "timed out waiting for /$pattern/ in output of: $cmd" >&2
  printf '%s\n' "$out" >&2
  return 1
}

# wait_for_pane PANE PATTERN waits until the visible text of PANE matches.
wait_for_pane() {
  wait_for_output "tmux capture-pane -p -t '$1'" "$2" >/dev/null
}

# Waits until the picker is gone from the screen and no pane but the target
# is left, so a picker pane kept open by remain-on-exit counts as open.
wait_for_picker_close() {
  wait_for_output 'screen_text | grep -c enter=paste' '^0$' >/dev/null
  wait_for_output 'tmux list-panes -t test | wc -l' '^ *1$' >/dev/null
}

pane_text() {
  tmux capture-pane -p -t "$1"
}

# Prints "WIDTHxHEIGHT LEFT TOP" of the popup box on the client's screen,
# border included, with LEFT and TOP counted from 0. The top-left corner ┌
# marks the popup, fzf draws its own boxes with rounded corners.
popup_box() {
  local line before inner row=0 top="" left="" width=""
  while IFS= read -r line; do
    if [[ -z "$top" && "$line" == *┌* ]]; then
      before="${line%%┌*}"
      inner="${line#*┌}"
      inner="${inner%%┐*}"
      inner="${inner//─/-}"
      top=$row left=${#before} width=$((${#inner} + 2))
    elif [[ -n "$top" && "$line" == *└* ]]; then
      echo "${width}x$((row - top + 1)) $left $top"
      return
    fi
    row=$((row + 1))
  done < <(screen_text)
  return 1
}
