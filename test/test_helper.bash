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
  echo 'pinentry-program /usr/bin/pinentry-curses' >"$GNUPGHOME/gpg-agent.conf"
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

# Names the socket explicitly, so this can only ever stop the test's server.
teardown_sandbox() {
  tmux -S "$TMUX_TMPDIR/tmux-$(id -u)/default" kill-server 2>/dev/null || true
  if [[ -n "${XVFB_PID:-}" ]]; then
    kill "$XVFB_PID"
  fi
  if [[ -n "${SWAY_PID:-}" ]]; then
    kill "$SWAY_PID"
  fi
}

# Starts a private X server for clipboard tests. Xvfb picks a free display
# number and writes it to fd 4. Call it before start_tmux, because tmux
# run-shell jobs only see the environment the server started with.
start_xvfb() {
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

# Prints the clipboard of whichever display server the test started.
clipboard() {
  if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    wl-paste --no-newline 2>/dev/null
  else
    xclip -out -selection clipboard 2>/dev/null
  fi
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
# the plugin types into it shows up in capture-pane.
start_tmux() {
  tmux -f /dev/null new-session -d -s test -x 240 -y 48 -c "$BATS_TEST_TMPDIR" cat
  tmux set-option -g window-size manual
  TARGET_PANE="$(tmux display-message -p -t test '#{pane_id}')"
}

load_plugin() {
  tmux run-shell "$REPO_DIR/plugin.tmux"
}

# Attaches a client inside a pseudo-terminal, so key presses go through the
# plugin's real key binding. The fifo keeps the client's input open. tmux
# refuses to attach from a terminal like the dumb one CI runners set.
attach_client() {
  local fifo="$BATS_TEST_TMPDIR/client-input"
  mkfifo "$fifo"
  TERM=xterm-256color script -qfc 'tmux attach-session -t test' /dev/null \
    <>"$fifo" >/dev/null 2>&1 3>&- &
  CLIENT="$(wait_for_output 'tmux list-clients -F "#{client_name}"' .)"
}

# press KEY... sends keys through the attached client's key bindings.
press() {
  tmux send-keys -K -c "$CLIENT" "$@"
}

# Presses prefix + KEY and sets PICKER_PANE once the picker's split exists.
launch_picker() {
  press C-b "${1:-b}"
  PICKER_PANE="$(wait_for_output \
    "tmux list-panes -t test -F '#{pane_id}' | grep -vx -- '$TARGET_PANE'" .)"
}

# Opens the picker with prefix + KEY and waits until fzf shows its header.
open_picker() {
  launch_picker "$@"
  wait_for_pane "$PICKER_PANE" 'enter=paste'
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

# Waits until the picker pane is gone and only the target pane is left.
wait_for_picker_close() {
  wait_for_output "tmux list-panes -t test | wc -l" '^1$' >/dev/null
}

pane_text() {
  tmux capture-pane -p -t "$1"
}
