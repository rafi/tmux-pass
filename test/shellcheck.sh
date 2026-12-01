#!/usr/bin/env bash

cd "$(dirname "${BASH_SOURCE[0]}")/.." \
  || exit 1

# ------------------------------------------------------------------------------

shellcheck -x \
  -e SC2181 \
  scripts/*.sh ./*.tmux test/*.sh test/*.bats test/*.bash
