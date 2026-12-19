#!/bin/sh
# Starts this app: opens its window (window/window.py), which starts the rest.
# The same file is in every app (a copy). For an entry in the desktop's menu:
#   python3 tools/make_shortcut.py
cd "$(dirname "$(readlink -f "$0")")" || exit 1
exec /usr/bin/python3 window/window.py
