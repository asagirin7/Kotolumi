#!/bin/bash
# build/Kotolumi.app を ~/Applications に入れ替えて起動し直す(窓は出さない。メニューバーにアイコンが出るだけ)。
set -uo pipefail
cd "$(dirname "$0")/.."
DEST="$HOME/Applications/Kotolumi.app"
mkdir -p "$HOME/Applications"
quit_app() {  # $1 = bundle id, $2 = プロセス名
  pgrep -x "$2" > /dev/null || return 0
  osascript -e "tell application id \"$1\" to quit" > /dev/null 2>&1
  for i in $(seq 1 20); do pgrep -x "$2" > /dev/null || break; sleep 0.25; done
  pkill -x "$2" 2>/dev/null
  return 0
}
quit_app dev.nao.Kotolumi Kotolumi
rm -rf "$DEST"
ditto build/Kotolumi.app "$DEST"
open -g "$DEST"
sleep 1
pgrep -x Kotolumi > /dev/null && echo "INSTALLED and running: $DEST" || echo "INSTALLED (not running): $DEST"
