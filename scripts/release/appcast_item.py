#!/usr/bin/env python3
"""appcast.xml から、ビルド番号(sparkle:version)が合う項目の enclosure の URL と EdDSA の署名を 1 行で出す。
scripts/release/release.sh の検めで使う。見つからなければ終了コード 1。"""
import sys
import xml.etree.ElementTree as ET

SP = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def find(path, build):
    root = ET.parse(path).getroot()
    for item in root.iter("item"):
        enc = item.find("enclosure")
        version = item.findtext(SP + "version") or (enc.get(SP + "version") if enc is not None else None)
        if enc is not None and version == build:
            return enc.get("url"), enc.get(SP + "edSignature")
    return None


if __name__ == "__main__":
    hit = find(sys.argv[1], sys.argv[2])
    if not hit or not all(hit):
        print(f"{sys.argv[1]} にビルド {sys.argv[2]} の項目がありません", file=sys.stderr)
        sys.exit(1)
    print(*hit)
