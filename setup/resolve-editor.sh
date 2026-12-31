#!/usr/bin/env bash

# Single source of truth for the preferred editor with fallback (FR4.1, BR4.1).
# Prints only the resolved command name: nvim when available, vim otherwise.
if command -v nvim >/dev/null 2>&1; then
  printf 'nvim\n'
else
  printf 'vim\n'
fi
