#!/usr/bin/env bash
# Regenerates every app icon from the SVGs in assets/icon/ (macOS only).
#
#   tool/make_icons.sh
set -euo pipefail
cd "$(dirname "$0")/.."

bin="$(mktemp -d)/render_svg"
swiftc -O tool/render_svg.swift -o "$bin"

"$bin" assets/icon/tavs_icon.svg assets/icon/tavs_icon.png 1024
"$bin" assets/icon/tavs_icon_foreground.svg assets/icon/tavs_icon_foreground.png 1024
dart run flutter_launcher_icons
# flutter_launcher_icons writes a 16px favicon, which is blurry in browser tabs.
"$bin" assets/icon/tavs_favicon.svg web/favicon.png 64
