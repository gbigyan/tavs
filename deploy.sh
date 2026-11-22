#!/usr/bin/env bash
# Builds the web app and deploys it with the server to Fly.io.
#
#   ./deploy.sh
#
# --ha=false keeps a single machine: rooms live in memory, so a second
# machine would not see the first one's rooms.
set -euo pipefail
cd "$(dirname "$0")"

# --wasm: the WebAssembly renderer, drawing on a background thread (the
# server sends the cross-origin isolation headers that allows). Browsers
# without WebAssembly GC get the JavaScript build, which is built alongside.
(cd app && flutter build web --wasm --release)
fly deploy --ha=false "$@"
