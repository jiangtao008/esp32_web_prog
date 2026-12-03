#!/usr/bin/env bash
# Start ESP Studio.
#
#   ./run.sh           dev server (Vite, hot reload)
#   ./run.sh preview   production build + preview server
#
# Stop with Ctrl+C. The trap below makes sure the Vite process (and its
# children, e.g. esbuild) is terminated with the script instead of being
# left running in the background.

set -euo pipefail

cd "$(dirname "$0")"

MODE="${1:-dev}"
VITE="node_modules/.bin/vite"
SERVER_PID=""
CLEANED=0

cleanup() {
  [ "$CLEANED" -eq 1 ] && return
  CLEANED=1

  if [ -n "$SERVER_PID" ] && kill -0 "$SERVER_PID" 2>/dev/null; then
    echo
    echo "==> Stopping server (pid $SERVER_PID)..."
    # Children first (esbuild, etc.), then the server itself.
    pkill -TERM -P "$SERVER_PID" 2>/dev/null || true
    kill -TERM "$SERVER_PID" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "$SERVER_PID" 2>/dev/null || break
      sleep 0.2
    done
    kill -KILL "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
    echo "==> Stopped."
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

if [ ! -x "$VITE" ]; then
  echo "==> Installing dependencies..."
  npm install
fi

case "$MODE" in
  dev)
    echo "==> Starting development server..."
    "$VITE" &
    SERVER_PID=$!
    ;;
  preview)
    echo "==> Building production bundle..."
    npm run build
    echo "==> Starting preview server..."
    "$VITE" preview &
    SERVER_PID=$!
    ;;
  *)
    echo "Usage: $0 [dev|preview]" >&2
    exit 2
    ;;
esac

wait "$SERVER_PID"
