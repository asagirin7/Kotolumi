#!/bin/sh
# Sparkle の道具(generate_keys・generate_appcast・sign_update)を公式リリースから取ってきて、
# ~/Library/Caches/dev.nao.Kotolumi.release/sparkle-<版>/bin に置く。
# アプリに入る Sparkle.framework は Package.swift の SwiftPM(同じ版)。版と sha256 はここで固定し、上げるときは Package.swift と一緒に。
# 置いた先のパスを標準出力に 1 行で出す。既にあれば何もしない。
set -eu
VERSION=2.10.1
SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
DEST="$HOME/Library/Caches/dev.nao.Kotolumi.release/sparkle-$VERSION"

if [ ! -x "$DEST/bin/generate_appcast" ]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  curl -fsSL -o "$work/s.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz"
  actual=$(shasum -a 256 "$work/s.tar.xz" | cut -d' ' -f1)
  if [ "$actual" != "$SHA256" ]; then
    echo "Sparkle の sha256 が合いません: $actual" >&2
    exit 1
  fi
  mkdir -p "$work/x" "$DEST"
  tar -xJf "$work/s.tar.xz" -C "$work/x"
  rm -rf "$DEST/bin"
  cp -R "$work/x/bin" "$DEST/bin"
  echo "Sparkle $VERSION の道具を $DEST/bin に置きました" >&2
fi
echo "$DEST/bin"
