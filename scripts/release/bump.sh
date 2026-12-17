#!/bin/zsh
# 配るバージョンの番号を上げる。scripts/release/bump.sh <表示するバージョン> [ビルド番号]
#   Resources/Info.plist の CFBundleShortVersionString と CFBundleVersion を書き換える。
#   Sparkle はビルド番号で新しいかを比べるので、ビルド番号は前より大きい整数にする(省けば前の +1)。
#   リリースノートの雛形 scripts/release/notes/<バージョン>.md が無ければ作る。
set -e
cd "$(dirname "$0")/../.."
plist=Resources/Info.plist
new=$1
[[ -n $new && $new =~ '^[0-9]+(\.[0-9]+){1,2}$' ]] || { echo "使い方: scripts/release/bump.sh <0.2.0 のようなバージョン> [ビルド番号]" >&2; exit 1; }
old=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $plist)
oldbuild=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" $plist)
build=${2:-$((oldbuild + 1))}
[[ $build =~ '^[0-9]+$' ]] && (( build > oldbuild )) || { echo "ビルド番号は前($oldbuild)より大きい整数に: $build" >&2; exit 1; }
if [[ $(printf '%s\n%s\n' "$old" "$new" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1) != "$new" ]]; then
  echo "表示するバージョンが前($old)より小さい: $new" >&2; exit 1
fi
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $new" -c "Set :CFBundleVersion $build" $plist
notes=scripts/release/notes/$new.md
if [[ ! -f $notes ]]; then
  mkdir -p ${notes:h}
  printf '# Kotolumi %s\n\n- \n\n---\n\n- \n' "$new" > $notes
  echo "リリースノートの雛形: $notes(書いてから release.sh)"
fi
echo "バージョン $old ($oldbuild) → $new ($build)"
