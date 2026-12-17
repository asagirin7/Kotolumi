# dmgbuild の設定(配布用の dmg)。開くと上の段に Kotolumi と「アプリケーション」が並び、背景の矢印と案内でドラッグを促す。
# 下の段の「Kotolumi を開く」は、入れた後に起動する入り口(背景は make-dmg-background.swift で作る)。
# 使い方: dmgbuild -s scripts/release/dmg-settings.py -D bg=<背景 png> -D app=<Kotolumi.app> "Kotolumi" out.dmg
import os

app = defines["app"]  # noqa: F821 (dmgbuild が渡す)
name = os.path.basename(app)

format = "UDZO"
files = [app]
# 「開く」ボタン代わり: アプリへの相対のシンボリックリンク
open_name = "Kotolumi を開く"
symlinks = {"Applications": "/Applications", open_name: name}
background = defines["bg"]  # noqa: F821 (同じ場所の @2x があれば dmgbuild が重ねる)
window_rect = ((200, 120), (600, 540))  # 下に 110pt の余白(パスバー・下のバーが出ても案内が見える)
icon_size = 128
text_size = 13
icon_locations = {name: (150, 112), "Applications": (450, 112), open_name: (300, 334)}
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
