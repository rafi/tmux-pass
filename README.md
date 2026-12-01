# tmux-pass

> Quick password-store browser with preview using fzf in tmux.

[![tests](https://github.com/rafi/tmux-pass/actions/workflows/test.yml/badge.svg)](https://github.com/rafi/tmux-pass/actions/workflows/test.yml)
[![License: GNU](https://img.shields.io/badge/License-GNU-green.svg)](./COPYING)

![tmux-pass preview](https://raw.githubusercontent.com/rafi/assets/master/repo/tmux-pass/preview.gif)

## Features

- Browse your password-store using fzf
- Opens in a tmux split or popup, with a password preview (optional)
- Detects pbcopy (macOS), wl-copy (Wayland), xclip or xsel (X11)
- Copy password (<kbd>Enter</kbd>)
- Copy username (<kbd>Alt</kbd>-<kbd>Enter</kbd>)
- OTP support (<kbd>Alt</kbd>-<kbd>Space</kbd>)
- Edit (<kbd>Ctrl</kbd>-<kbd>e</kbd>) and Delete (<kbd>Ctrl</kbd>-<kbd>d</kbd>)
- Toggle password preview (<kbd>Tab</kbd>, configurable)

## Install

### Requirements

* [password-store](https://www.passwordstore.org)
* [tmux](https://github.com/tmux/tmux/wiki) 3.2+
* bash 4+
* [fzf](https://github.com/junegunn/fzf)

### Using [Tmux Plugin Manager](https://github.com/tmux-plugins/tpm)

Add the following to your list of TPM plugins in `~/.tmux.conf`:

```bash
set -g @plugin 'rafi/tmux-pass'
```

Hit prefix + I to fetch and source the plugin.
You should now be able to use the plugin!

### Manual

Clone the repo:

```bash
git clone https://github.com/rafi/tmux-pass ~/.tmux/plugins/tmux-pass
```

Source it in your `~/.tmux.conf`:

```bash
run-shell ~/.tmux/plugins/tmux-pass/plugin.tmux
```

Reload tmux config by running:

```bash
tmux source-file ~/.tmux.conf
```

## Configuration

NOTE: for changes to take effect,
you'll need to source again your `~/.tmux.conf` file.

* [@pass-key](#pass-key)
* [@pass-copy-to-clipboard](#pass-copy-to-clipboard)
* [@pass-clipboard-clear-seconds](#pass-clipboard-clear-seconds)
* [@pass-window-size](#pass-window-size)
* [@pass-popup](#pass-popup)
* [@pass-popup-size](#pass-popup-size)
* [@pass-hide-pw-from-preview](#pass-hide-pw-from-preview)
* [@pass-hide-preview](#pass-hide-preview)
* [@pass-key-preview-toggle](#pass-key-preview-toggle)
* [@pass-enable-spinner](#pass-enable-spinner)

### @pass-key

```
default: b
```

Customize how to display the pass browser.
Always preceded by prefix: prefix + @pass-key

For example:

```bash
set -g @pass-key b
```

### @pass-copy-to-clipboard

```
default: off
```

Copies selected password into clipboard.

For example:

```bash
set -g @pass-copy-to-clipboard on
```

### @pass-clipboard-clear-seconds

```
default: 30
```

Seconds until a password or OTP code copied with
[@pass-copy-to-clipboard](#pass-copy-to-clipboard) is cleared from the
clipboard.

For example:

```bash
set -g @pass-clipboard-clear-seconds 10
```

### @pass-window-size

```
default: 10
```

Height in lines of the tmux split that will be opened. Not used with
[@pass-popup](#pass-popup).

For example:

```bash
set -g @pass-window-size 15
```

### @pass-popup

```
default: off
```

Open the browser in a popup instead of a split.
With tmux 3.8 or later the popup is a modal floating pane. Older versions use
`display-popup`.

For example:

```bash
set -g @pass-popup on
```

### @pass-popup-size

```
default: 70%
```

Size of the [@pass-popup](#pass-popup), centered in the window. One size sets
both width and height, `WIDTH,HEIGHT` sets them apart. Each is a number of
cells or a percentage of the window.

For example:

```bash
set -g @pass-popup-size 80%,60%
```

### @pass-hide-pw-from-preview

```
default: off
```

Show only additional information in the preview pane (e.g. login, url, etc.),
but hide the password itself.
This can be desirable in situations when you don't want bystanders to get a
glimpse at your passwords.

For example:

```bash
set -g @pass-hide-pw-from-preview on
```

### @pass-hide-preview

```
default: off
```

Start with the preview pane hidden.

For example:

```bash
set -g @pass-hide-preview on
```

### @pass-key-preview-toggle

```
default: tab
```

fzf key that toggles the preview pane.

For example:

```bash
set -g @pass-key-preview-toggle ctrl-p
```

### @pass-enable-spinner

```
default: on
```

Show a spinner when fetching items and reading entry.

To disable spinner:

```bash
set -g @pass-enable-spinner off
```

## Development

Lint and run the tests:

```bash
./test/shellcheck.sh
bats test/
```

The tests need [bats](https://github.com/bats-core/bats-core) with
bats-support and bats-assert, plus shellcheck, gpg, pinentry-curses, pass,
pass-otp, oathtool, tmux 3.2+ and fzf. On Linux they also need xclip, Xvfb,
wl-clipboard and sway, and test xsel when it is installed.
They drive the plugin in a separate tmux server, X display and headless sway
with a throwaway gpg key and password store, so your own session, clipboard,
keys and passwords are left alone. macOS has no private clipboard, so the
clipboard tests there only run on CI.

## Acknowledgements

This plugin is inspired by [tmux-1password](https://github.com/yardnsm/tmux-1password).

## License

GNU General Public License v3.0
