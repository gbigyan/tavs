#!/usr/bin/env bash
# Builds the web app and deploys it with the server to Fly.io.
#
#   ./deploy.sh
#
# --ha=false keeps a single machine: rooms live in memory, so a second
# machine would not see the first one's rooms.
set -euo pipefail
cd "$(dirname "$0")"

(cd app && flutter build web --release)
fly deploy --ha=false "$@"
