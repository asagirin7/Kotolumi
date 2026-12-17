#!/usr/bin/env python3
"""アプリのアイコン(2 つの吹き出しが斜めに切れて重なる形)を SVG で書き出す。

- AppIcon.icon: アプリのアイコン本体(Icon Composer の形。層は 地・上の吹き出し・下の吹き出し)。
  下の吹き出しは白の半透明(BACK_OPACITY)で、上より薄く見せる。既定・ダーク・クリア・色付きの見え方は mac が描く
- app-icon.svg: 同じ絵を 1 枚にしたもの(見本を描くとき用。地は macOS のアイコンの格子どおり 824 の角丸)
- menubar.svg: メニューバー用の単色の形(地なし。アプリがテンプレート画像として描く。下の吹き出しは同じ割合で薄く)

アプリを作るときは scripts/build-app.sh が AppIcon.icon を actool で Assets.car(と古い mac 向けの icns)にする。
"""
import json
import pathlib

OUT = pathlib.Path(__file__).parent
BG = "#3B0A45"      # 濃い紫
CREAM = "#FFF6E5"
BACK_OPACITY = 0.55  # 下の吹き出し(白)の不透明度

W, H = 440, 330
# 尻尾まで含めた全体が地の真ん中に来る位置
B1 = (222, 232)              # 上の吹き出しの左上(尻尾は左下)
B2 = (1024 - 222 - W, 387)   # 下の吹き出しの左上(尻尾は右下)
CUT_Y = 482                  # 切れ目が通る、真ん中の縦の位置


def bubble(x, y, w, h, r, tail, color, extra="", length=80):
    """角丸の吹き出し。tail = 'bl'(左下) か 'br'(右下)。尻尾は下の辺から出る太めの三角で、先を丸める"""
    body = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{color}"/>'
    base = 130                       # 根元の幅
    if tail == "bl":
        x0 = x + r * 0.50
        tx, ty = x + r * 0.18, y + h + length
        t = (f'<path d="M{x0} {y+h-40} L{x0+base} {y+h-40} L{x0+base*0.55} {y+h} '
             f'Q{tx+30} {ty-8} {tx} {ty} Q{tx+14} {ty-40} {x0+10} {y+h-4} Z" fill="{color}"/>')
    else:
        x0 = x + w - r * 0.50
        tx, ty = x + w - r * 0.18, y + h + length
        t = (f'<path d="M{x0} {y+h-40} L{x0-base} {y+h-40} L{x0-base*0.55} {y+h} '
             f'Q{tx-30} {ty-8} {tx} {ty} Q{tx-14} {ty-40} {x0-10} {y+h-4} Z" fill="{color}"/>')
    return f'<g {extra}>{body}{t}</g>'


def clips(gap, id_, cy=500):
    """2 つの吹き出しの真ん中 (512, cy) を通る傾き -0.58 の直線で上下に切る(間を gap だけ空ける)"""
    a = -0.58
    b = cy - a * 512
    up = f'M0 0 L1024 0 L1024 {a*1024+b-gap/2} L0 {b-gap/2} Z'
    down = f'M0 {b+gap/2} L1024 {a*1024+b+gap/2} L1024 1024 L0 1024 Z'
    return (f'<defs><clipPath id="u{id_}"><path d="{up}"/></clipPath>'
            f'<clipPath id="d{id_}"><path d="{down}"/></clipPath></defs>')


def pair(c1, c2, id_, r=160, gap=40, back_opacity=1.0):
    return (clips(gap, id_, cy=CUT_Y)
            + bubble(*B1, W, H, r, "bl", c1, f'clip-path="url(#u{id_})"')
            + bubble(*B2, W, H, r, "br", c2, f'clip-path="url(#d{id_})" opacity="{back_opacity}"'))


def svg1024(inner):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{inner}</svg>'


def srgb(hex_):
    r, g, b = (int(hex_[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"


def icon_bundle(path):
    """Icon Composer の .icon。吹き出しは白い形の SVG にして、色と濃さは icon.json の側で付ける"""
    assets = path / "Assets"
    assets.mkdir(parents=True, exist_ok=True)
    c = clips(40, "a", cy=CUT_Y)
    (assets / "front.svg").write_text(svg1024(c + bubble(*B1, W, H, 160, "bl", "#FFFFFF", 'clip-path="url(#ua)"')))
    (assets / "back.svg").write_text(svg1024(c + bubble(*B2, W, H, 160, "br", "#FFFFFF", 'clip-path="url(#da)"')))
    doc = {
        "fill": {"solid": srgb(BG)},
        "groups": [
            {"layers": [{"image-name": "front.svg", "name": "front", "fill": {"solid": srgb(CREAM)}}],
             "shadow": {"kind": "neutral", "opacity": 0.5},
             "translucency": {"enabled": True, "value": 0.2}},
            {"layers": [{"image-name": "back.svg", "name": "back", "fill": {"solid": srgb("#FFFFFF")},
                         "opacity": BACK_OPACITY}],
             "shadow": {"kind": "neutral", "opacity": 0.5},
             "translucency": {"enabled": True, "value": 0.5}},
        ],
        "supported-platforms": {"squares": ["macOS"]},
    }
    (path / "icon.json").write_text(json.dumps(doc, indent=2) + "\n")


app = svg1024(f'<rect x="100" y="100" width="824" height="824" rx="186" fill="{BG}"/>'
              f'{pair(CREAM, "#FFFFFF", "a", back_opacity=BACK_OPACITY)}')
# メニューバーは吹き出しのまわりを切り出し、まわりに余白を足して 18pt の中で小さく(形の高さは 12pt ほど、Wi-Fi と同じくらい)見せる。
# 切れ目は細いと潰れるので少し広げる
menubar = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="88 90 848 848" width="18" height="18">'
           f'{pair("#000000", "#000000", "m", gap=64, back_opacity=BACK_OPACITY)}</svg>')

(OUT / "app-icon.svg").write_text(app)
(OUT / "menubar.svg").write_text(menubar)
icon_bundle(OUT / "AppIcon.icon")
print("AppIcon.icon, app-icon.svg, menubar.svg")
