"""서울 25개 구 경계 TopoJSON(통계청 2013, southkorea/seoul-maps, Apache 2.0)을 앱용 JSON으로 바꾼다.

출력: [{"name": "강동구", "rings": [[[lng, lat], ...], ...]}, ...] (좌표 소수 5자리, 이름순)
실행: python3 front/scripts/seoul-boundaries.py
"""
import json
import pathlib
import urllib.request

SRC = "https://cdn.jsdelivr.net/gh/southkorea/seoul-maps@master/kostat/2013/json/seoul_municipalities_topo_simple.json"
OUT = pathlib.Path(__file__).resolve().parents[1] / "Packages/TastileCore/Sources/TastileCore/Resources/seoul-districts.json"


def decode_arcs(topo):
    sx, sy = topo["transform"]["scale"]
    tx, ty = topo["transform"]["translate"]
    arcs = []
    for arc in topo["arcs"]:
        x = y = 0
        pts = []
        for dx, dy in arc:
            x += dx
            y += dy
            pts.append((x * sx + tx, y * sy + ty))
        arcs.append(pts)
    return arcs


def ring(arcs, idxs):
    pts = []
    for i in idxs:
        a = arcs[i] if i >= 0 else list(reversed(arcs[~i]))
        pts.extend(a if not pts else a[1:])
    return [[round(x, 5), round(y, 5)] for x, y in pts]


def main():
    topo = json.load(urllib.request.urlopen(SRC))
    arcs = decode_arcs(topo)
    out = []
    for g in topo["objects"]["seoul_municipalities_geo"]["geometries"]:
        polys = [g["arcs"]] if g["type"] == "Polygon" else g["arcs"]
        rings = [ring(arcs, r) for poly in polys for r in poly]
        out.append({"name": g["properties"]["name"], "rings": rings})
    out.sort(key=lambda d: d["name"])
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")))
    print(f"{len(out)} districts, {OUT.stat().st_size} bytes -> {OUT}")


if __name__ == "__main__":
    main()
