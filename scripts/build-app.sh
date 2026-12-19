#!/bin/bash
# リリースビルドして build/Kotolumi.app を作り、Developer ID で署名する(hardened runtime)。
# 手元に入れる版も配る版と同じ証明書で署名する。アクセシビリティ・画面収録の許可は bundle id と署名の証明書で
# 覚えられるので、こうしておけば配った版に入れ替えても許可を取り直さずに済む。
# 署名に login keychain を使うので、ssh ではなく Mac の画面のセッション(ターミナルなど)から走らせる。
# KL_TIMESTAMP=1 なら署名に時刻印を付ける(配るとき。scripts/release.sh が付ける)。
set -uo pipefail
export PATH="$HOME/.local/share/mise/shims:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cd "$(dirname "$0")/.."
IDENTITY="${KL_SIGN_IDENTITY:-Developer ID Application}"
TIMESTAMP=--timestamp=none
[ "${KL_TIMESTAMP:-0}" = 1 ] && TIMESTAMP=--timestamp

swift build -c release --product Kotolumi > /tmp/qt-release.log 2>&1
status=$?
grep -E "error:|warning:" /tmp/qt-release.log | sort | uniq -c | head -30
if [ $status -ne 0 ]; then echo "BUILD FAILED"; tail -30 /tmp/qt-release.log; exit 1; fi
BIN="$(swift build -c release --show-bin-path)"

APP=build/Kotolumi.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Kotolumi" "$APP/Contents/MacOS/Kotolumi"
# swift build は実行ファイルの SDK を 15.0 と書くため、AppKit が古い見た目(小さい信号機など)で動く。
# 使った SDK の版に書き換えて、今の mac の見た目で動かす。
SDKVER="$(xcrun --sdk macosx --show-sdk-version)"
xcrun vtool -set-build-version macos 15.0 "$SDKVER" -replace -output "$APP/Contents/MacOS/Kotolumi" "$APP/Contents/MacOS/Kotolumi" 2>&1 | grep -v "^$" || true
cp Resources/Info.plist "$APP/Contents/Info.plist"
# 画面の文の訳: Resources/*.xcstrings(鍵は日本語の元の文)を各言語の .lproj
# (Localizable.strings・Localizable.stringsdict・InfoPlist.strings)にして入れる。
# 対応する言語は Info.plist の CFBundleLocalizations。ほかの言語の mac では CFBundleDevelopmentRegion の英語になる
for cat in Resources/Localizable.xcstrings Resources/InfoPlist.xcstrings; do
  xcrun xcstringstool compile "$cat" --output-directory "$APP/Contents/Resources" > /dev/null \
    || { echo "訳のコンパイルに失敗しました: $cat"; exit 1; }
done
ls -d "$APP"/Contents/Resources/*.lproj | sed 's#.*/##' | tr '\n' ' '; echo

# アイコン: assets/icon/AppIcon.icon(Icon Composer の形。作り方は assets/icon/make_icon.py)を actool で
# Assets.car にする(古い mac 向けの AppIcon.icns も一緒にできる)。Info.plist の CFBundleIconName が AppIcon を指す。
# 見本の PNG(build/icon-1024.png・build/menubar-preview.png)は app-icon.svg から描く。
# メニューバーの形(menubar.svg)はテンプレート画像としてアプリに入れる
ICONDIR=build/AppIcon.iconset
rm -rf "$ICONDIR" build/icon-car; mkdir -p "$ICONDIR" build/icon-car
"$BIN/Kotolumi" --render-icon assets/icon/app-icon.svg "$ICONDIR" build/icon-1024.png assets/icon/menubar.svg build/menubar-preview.png > /dev/null
if xcrun actool assets/icon/AppIcon.icon --compile build/icon-car --app-icon AppIcon --platform macosx \
     --minimum-deployment-target 15.0 --output-partial-info-plist build/icon-car/partial.plist > build/icon-car/actool.log 2>&1 \
   && [ -f build/icon-car/Assets.car ]; then
  cp build/icon-car/Assets.car build/icon-car/AppIcon.icns "$APP/Contents/Resources/"
else
  echo "actool に失敗したので SVG から描いた icns を使う"; grep -A1 description build/icon-car/actool.log | head -6
  [ -f "$ICONDIR/icon_512x512@2x.png" ] && iconutil -c icns "$ICONDIR" -o "$APP/Contents/Resources/AppIcon.icns"
fi
cp assets/icon/menubar.svg "$APP/Contents/Resources/MenuBarIcon.svg"
# ライセンスの表示(MIT の著作権表示と、同梱する Sparkle などの第三者のライセンス)をアプリの中にも入れる
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/THIRD_PARTY_NOTICES.md"

# 更新の仕組み(Sparkle.framework)を入れ、中の更新係(XPC サービス・Autoupdate・Updater.app)から順に署名する
# (Sparkle の手で署名するときの手順どおり。Downloader は entitlements を残す)
mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework" || { echo "Sparkle.framework がありません"; exit 1; }
SP="$APP/Contents/Frameworks/Sparkle.framework"
sign() { codesign --force --sign "$IDENTITY" $TIMESTAMP --options runtime "$@" || { echo "SIGN FAILED: ${*: -1}"; exit 1; }; }
sign "$SP/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SP/Versions/B/XPCServices/Downloader.xpc"
sign "$SP/Versions/B/Autoupdate"
sign "$SP/Versions/B/Updater.app"
sign "$SP"

codesign --force --sign "$IDENTITY" $TIMESTAMP --options runtime --identifier dev.nao.Kotolumi "$APP" || { echo "SIGN FAILED"; exit 1; }
codesign --verify --deep --strict "$APP" || { echo "VERIFY FAILED"; exit 1; }
codesign -dv "$APP" 2>&1 | grep -E "^Identifier|TeamIdentifier|flags="
echo "BUILT $APP"
