#!/bin/zsh
# scripts/release/release.sh で作ったものを GitHub Releases に上げる。
#   gh release create v<バージョン> <dmg> <zip> appcast.xml --repo <KL_RELEASE_REPO> --title … --notes-file <リリースノート>
# 「最新のリリース」(releases/latest)の appcast がアプリから読まれるので、--prerelease・--draft は付けない。
# DRY_RUN=1 なら確かめて、打つコマンドを出すだけ(GitHub には何も送らない)。
set -e
setopt pipefail
cd "$(dirname "$0")/../.."
REPO=${KL_RELEASE_REPO:-asagirin7/Kotolumi}
out=build/release
dmg=( $out/Kotolumi-*.dmg(N) ); zip=( $out/Kotolumi-*.zip(N) )
(( ${#dmg} == 1 && ${#zip} == 1 )) && [[ -f $out/appcast.xml ]] || { echo "$out に dmg・zip・appcast.xml が 1 つずつありません。先に release.sh" >&2; exit 1; }
version=${${dmg[1]:t:r}#Kotolumi-}
current=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
[[ $version == $current ]] || { echo "$out のバージョン($version)が Info.plist のバージョン($current)と違います。release.sh をやり直す" >&2; exit 1; }
if ! xcrun stapler validate "$dmg[1]" >/dev/null 2>&1; then
  if [[ ${DRY_RUN:-0} == 1 ]]; then echo "注意: dmg に公証の札がありません(NOTARIZE=0 で作ったもの)。本番では止まります" >&2
  else echo "dmg に公証の札がありません(NOTARIZE=0 で作ったもの?)" >&2; exit 1; fi
fi
grep -q "https://github.com/$REPO/releases/download/v$version/Kotolumi-$version.dmg" $out/appcast.xml \
  || { echo "appcast.xml に $REPO の v$version の項目がありません(KL_RELEASE_REPO が release のときと違う?)" >&2; exit 1; }
# GitHub は空のリポジトリにリリース(タグ)を作れない。README などのコミットが 1 つ要る
[[ ${DRY_RUN:-0} == 1 ]] || gh api "repos/$REPO/commits?per_page=1" --silent 2>/dev/null \
  || { echo "$REPO が無いか空です。リポジトリを作り、ソースを push してから" >&2; exit 1; }
notes=${RELEASE_NOTES:-scripts/release/notes/$version.md}
args=(gh release create "v$version" "$dmg[1]" "$zip[1]" "$out/appcast.xml" --repo "$REPO" --title "Kotolumi $version" --latest)
if [[ -f $notes ]]; then args+=(--notes-file "$notes"); else args+=(--notes "Kotolumi $version"); fi
echo "${(q)args[@]}"
[[ ${DRY_RUN:-0} == 1 ]] && exit 0
"${args[@]}"
echo "上げた: https://github.com/$REPO/releases/tag/v$version"
