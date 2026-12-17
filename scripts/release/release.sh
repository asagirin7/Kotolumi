#!/bin/zsh
# 配布用の Kotolumi を作る。
#   Developer ID で署名(hardened runtime・時刻印。中の Sparkle も)→ 公証 → 札(staple)→ 背景つきの dmg → dmg も署名・公証・札
#   → 更新の一覧(appcast.xml)。
# 出来上がり: build/release/Kotolumi-<バージョン>.dmg・.zip・appcast.xml(バージョンは Resources/Info.plist)。
# ~/Applications・/Applications の Kotolumi には触らない。途中の .app は登録を外して消す。
#
# 公証の資格情報は App Store Connect の API キー。NOTARY_ENV=<ファイル> の ASC_KEY_ID / ASC_ISSUER / ASC_KEY_PATH の行だけを読む
#   (ファイルは source しない)。NOTARIZE=0 なら公証を飛ばして署名と dmg と appcast だけ作る(確かめ用。配らない)。
# 更新(Sparkle): 公証済みの dmg を EdDSA で署名した項目を、いま公開中の appcast に足す。置き場所は GitHub Releases の
#   KL_RELEASE_REPO(既定 asagirin7/Kotolumi)。RELEASE_NOTES=<.md> でリリースノート(無ければ scripts/release/notes/<バージョン>.md)。
#   APPCAST_BASE=<パスか URL> で元にする appcast を替える(既定は公開中のもの。まだ無ければ新しく作る)。none で何も元にしない。
# ssh から走らせると Keychain が開かず署名に失敗する。Mac の画面のターミナルから走らせる。
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH
set -e
setopt pipefail
cd "$(dirname "$0")/../.."

REPO=${KL_RELEASE_REPO:-asagirin7/Kotolumi}
[[ $REPO =~ '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' ]] || { echo "KL_RELEASE_REPO は owner/repo の形で: $REPO" >&2; exit 1; }
# 更新の署名の鍵のキーチェーンのアカウント(前の名前で作った鍵を使うときは SPARKLE_ACCOUNT で渡す)
SPARKLE_ACCOUNT=${SPARKLE_ACCOUNT:-dev.nao.Kotolumi}
IDENTITY=${KL_SIGN_IDENTITY:-Developer ID Application}
out=${RELEASE_OUT:-build/release}
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
purge_app() { for a in "$@"; do [[ -e "$a" ]] && { "$lsregister" -u "$a" >/dev/null 2>&1 || true; rm -rf "$a"; }; done; return 0; }

read_asc_env() {
  local f="$1" k v
  [[ -f "$f" ]] || return 1
  for k in ASC_KEY_ID ASC_ISSUER ASC_KEY_PATH; do
    v=$(grep -oE "(^|[[:space:]])${k}=[^[:space:]]+" "$f" | tail -1 | sed -E "s/^[[:space:]]*${k}=//; s/^[\"']//; s/[\"']\$//")
    v="${v//\$\{HOME\}/$HOME}"; v="${v//\$HOME/$HOME}"
    if [[ -z "$v" || "$v" == *[\$\`\;\&\|\(\)\<\>]* ]]; then
      echo "$f から $k を読めません" >&2
      return 1
    fi
    typeset -g "$k=$v"
    export "$k"
  done
}

notarize() {   # $1 = 出すもの(zip か dmg)。Accepted でなければ止める
  local res
  res=$(xcrun notarytool submit "$1" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER" --wait 2>&1) || true
  echo "$res" | tail -6
  if ! echo "$res" | grep -qE "^[[:space:]]*status: Accepted"; then
    local id=$(echo "$res" | grep -oE "^[[:space:]]*id: [0-9a-f-]+" | head -1 | awk '{print $2}')
    [[ -n "$id" ]] && xcrun notarytool log "$id" --key "$ASC_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER" 2>&1 | tail -40
    echo "公証が Accepted になりませんでした: $1" >&2
    exit 1
  fi
}

do_notarize=${NOTARIZE:-1}
if [[ $do_notarize != 0 ]]; then
  [[ -n ${NOTARY_ENV:-} ]] || { echo "公証の資格情報のファイルを NOTARY_ENV で渡してください(確かめだけなら NOTARIZE=0)" >&2; exit 1; }
  read_asc_env "$NOTARY_ENV" || { echo "公証の資格情報を読めません: $NOTARY_ENV" >&2; exit 1; }
fi
sparkle_bin=$(sh scripts/sparkle-tools.sh)
# 更新の署名の秘密鍵がキーチェーンにあるか(公開鍵が Info.plist の SUPublicEDKey と合うか)を先に見る
pub=$("$sparkle_bin/generate_keys" --account $SPARKLE_ACCOUNT -p 2>/dev/null) && [[ -n $pub ]] || { echo "更新の署名の鍵がキーチェーンにありません(アカウント $SPARKLE_ACCOUNT)" >&2; exit 1; }
[[ $(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" Resources/Info.plist) == $pub ]] || { echo "キーチェーンの鍵($pub)が Info.plist の SUPublicEDKey と違います" >&2; exit 1; }
feed=$(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" Resources/Info.plist)
[[ $feed == "https://github.com/$REPO/releases/latest/download/appcast.xml" ]] || { echo "Info.plist の SUFeedURL が $REPO を指していません: $feed" >&2; exit 1; }

purge_app "$out"/*.app(N)
rm -rf "$out"; mkdir -p "$out"

echo "== ビルドと署名(Developer ID・hardened runtime・時刻印)"
KL_TIMESTAMP=1 KL_SIGN_IDENTITY="$IDENTITY" ./scripts/build-app.sh
ditto build/Kotolumi.app "$out/Kotolumi.app"
purge_app build/Kotolumi.app
app="$out/Kotolumi.app"
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$app/Contents/Info.plist")
echo "バージョン $version ($build)"

echo "== 署名の検査"
codesign --verify --deep --strict --verbose=2 "$app"
# アプリと Sparkle の中の更新係が、どれも同じ Developer ID・hardened runtime・時刻印つきか
team=$(codesign -dvv "$app" 2>&1 | sed -nE 's/^TeamIdentifier=(.+)$/\1/p')
[[ -n $team && $team != "not set" ]] || { echo "Team ID を読めません" >&2; exit 1; }
sp="$app/Contents/Frameworks/Sparkle.framework"
[[ -d $sp ]] || { echo "Sparkle.framework が入っていません" >&2; exit 1; }
for bin in "$app" "$sp" "$sp"/Versions/B/Autoupdate "$sp"/Versions/B/Updater.app "$sp"/Versions/B/XPCServices/*.xpc(N); do
  info=$(codesign -dvv "$bin" 2>&1)
  echo "$info" | grep -q "Authority=Developer ID Application: .*($team)" || { echo "Developer ID で署名されていません: $bin" >&2; exit 1; }
  echo "$info" | grep -qE "flags=.*runtime" || { echo "hardened runtime が付いていません: $bin" >&2; exit 1; }
  echo "$info" | grep -q "^Timestamp=" || { echo "時刻印がありません: $bin" >&2; exit 1; }
  echo "  ok: ${bin#$out/}"
done

zip="$out/Kotolumi-$version.zip"
ditto -c -k --keepParent "$app" "$zip"
if [[ $do_notarize != 0 ]]; then
  echo "== アプリの公証"
  notarize "$zip"
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  rm -f "$zip"; ditto -c -k --keepParent "$app" "$zip"   # 札を付けたアプリで作り直す(これを配る)
  spctl -a -vv "$app" 2>&1 | tail -3
fi

echo "== dmg"
# dmgbuild は Finder を動かさずに並びと背景を書くので、使っている Mac の画面に何も出ない
venv="$HOME/Library/Caches/dev.nao.Kotolumi.release/venv-dmg"
if [[ ! -x "$venv/bin/dmgbuild" ]]; then
  mkdir -p "${venv:h}"
  /usr/bin/python3 -m venv "$venv"
  "$venv/bin/pip" install -q dmgbuild==1.6.5
fi
bg=scripts/release/dmg-background.png
[[ -f $bg ]] || swift scripts/release/make-dmg-background.swift
dmg="$out/Kotolumi-$version.dmg"
"$venv/bin/dmgbuild" -s scripts/release/dmg-settings.py -D bg="${bg:A}" -D app="${app:A}" "Kotolumi" "$dmg" | tail -1
codesign --force --sign "$IDENTITY" --timestamp "$dmg"
if [[ $do_notarize != 0 ]]; then
  echo "== dmg の公証"
  notarize "$dmg"
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
  spctl -a -t open --context context:primary-signature -vv "$dmg" 2>&1 | tail -3
fi

echo "== 更新の一覧(appcast)"
# GitHub Releases の v<バージョン> に dmg と appcast.xml を上げる(scripts/release/publish.sh)。appcast は「最新のリリース」から
# 読まれるので、いま公開中の appcast を元にして、このバージョンの項目を足す(前のバージョンの項目はそのまま残る)
upd="$out/updates"
mkdir -p "$upd"
cp "$dmg" "$upd/"
base=${APPCAST_BASE:-$feed}
case $base in
  none) ;;
  http*)
    # 無い(404)ときだけ新しく作る。ほかの失敗(オフライン・GitHub の不調)で作ると前のバージョンの項目が消えるので止める
    code=$(curl -sSL -o "$upd/appcast.xml" -w '%{http_code}' "$base" 2>/dev/null) || code=000
    case $code in
      200) echo "元にした appcast: $base" ;;
      404) rm -f "$upd/appcast.xml"; echo "公開中の appcast がまだ無いので新しく作ります" ;;
      *) echo "公開中の appcast を読めません(HTTP $code): $base。最初のバージョンなら APPCAST_BASE=none" >&2; exit 1 ;;
    esac ;;
  *) cp "$base" "$upd/appcast.xml"; echo "元にした appcast: $base" ;;
esac
prefix=${DOWNLOAD_URL_PREFIX:-https://github.com/$REPO/releases/download/v$version/}
notes=${RELEASE_NOTES:-scripts/release/notes/$version.md}
if [[ -f $notes ]]; then cp "$notes" "$upd/Kotolumi-$version.${notes:e}"; echo "リリースノート: $notes"; else echo "リリースノートなし($notes が無い)"; fi
# 秘密鍵は、鍵を作った generate_keys に一時ファイルへ書き出させて渡す(generate_appcast・sign_update が直に
# キーチェーンを読むと、使っている Mac の画面にキーチェーンの許可の問い合わせが出て止まるため)。使い終えたら消す
keydir=$(mktemp -d); chmod 700 "$keydir"; keyfile="$keydir/ed25519"
trap 'rm -rf "$keydir"' EXIT
"$sparkle_bin/generate_keys" --account $SPARKLE_ACCOUNT -x "$keyfile" >/dev/null || { echo "更新の署名の鍵を書き出せません" >&2; exit 1; }
chmod 600 "$keyfile"
"$sparkle_bin/generate_appcast" --ed-key-file "$keyfile" \
  --download-url-prefix "$prefix" \
  --embed-release-notes --maximum-deltas 0 --maximum-versions 0 \
  --link "https://github.com/$REPO/releases" "$upd"
cp "$upd/appcast.xml" "$out/appcast.xml"
# できた項目を検める: このバージョンの項目があり、URL が GitHub の v<バージョン> を指し、署名が dmg と合う
item=$(/usr/bin/python3 scripts/release/appcast_item.py "$out/appcast.xml" "$build")
url=${item%% *}; sig=${item#* }
[[ $url == "${prefix}Kotolumi-$version.dmg" ]] || { echo "appcast の URL が違います: $url" >&2; exit 1; }
"$sparkle_bin/sign_update" --ed-key-file "$keyfile" --verify "$dmg" "$sig" || { echo "appcast の署名が dmg と合いません" >&2; exit 1; }
echo "appcast: $out/appcast.xml($(grep -c "<item>" "$out/appcast.xml") 件)"

purge_app "$app"
echo "KOTOLUMI_RELEASE_VERSION=$version ($build)"
echo "KOTOLUMI_RELEASE_DMG=$dmg"
echo "KOTOLUMI_RELEASE_ZIP=$zip"
echo "KOTOLUMI_RELEASE_APPCAST=$out/appcast.xml"
echo "KOTOLUMI_RELEASE_SHA256=$(shasum -a 256 "$dmg" | cut -d' ' -f1)"
