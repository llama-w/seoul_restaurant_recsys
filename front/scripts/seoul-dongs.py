"""서울 행정동 경계(vuski/admdongkor ver20261001, CC BY 4.0, 원자료 통계청 SGIS)를 앱용 JSON으로 바꾼다.

출력: [{"gu": "마포구", "name": "연남동", "rings": [[[lng, lat], ...], ...]}, ...] (구·동 이름순)
단순화: 고리마다 Douglas-Peucker(허용 오차 TOLERANCE 도). 점이 4개보다 적어지면 원래 고리. 좌표 소수 5자리.
실행: python3 front/scripts/seoul-dongs.py [원본 geojson 경로]   (경로가 없으면 내려받는다, 약 35MB)
"""
import json
import pathlib
import sys
import urllib.request

SRC = "https://raw.githubusercontent.com/vuski/admdongkor/master/ver20261001/HangJeongDong_ver20261001.geojson"
OUT = pathlib.Path(__file__).resolve().parents[1] / "Packages/TastileCore/Sources/TastileCore/Resources/seoul-dongs.json"
TOLERANCE = 0.0002
MAX_BYTES = 400_000


def perpendicular(p, a, b):
    (x, y), (x1, y1), (x2, y2) = p, a, b
    dx, dy = x2 - x1, y2 - y1
    if dx == 0 and dy == 0:
        return ((x - x1) ** 2 + (y - y1) ** 2) ** 0.5
    return abs(dy * x - dx * y + x2 * y1 - y2 * x1) / (dx * dx + dy * dy) ** 0.5


def simplify(pts, tol):
    if len(pts) < 3:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        s, e = stack.pop()
        best, idx = 0.0, -1
        for i in range(s + 1, e):
            d = perpendicular(pts[i], pts[s], pts[e])
            if d > best:
                best, idx = d, i
        if best > tol:
            keep[idx] = True
            stack += [(s, idx), (idx, e)]
    return [p for p, k in zip(pts, keep) if k]


def convert(features, tol):
    out = []
    for f in features:
        p = f["properties"]
        if p.get("sidonm") != "서울특별시":
            continue
        g = f["geometry"]
        polys = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
        rings = []
        for poly in polys:
            for r in poly:
                s = simplify(r, tol)
                s = s if len(s) >= 4 else r
                rings.append([[round(x, 5), round(y, 5)] for x, y in s])
        out.append({"gu": p["sggnm"], "name": p["adm_nm"].split()[-1], "rings": rings})
    out.sort(key=lambda d: (d["gu"], d["name"]))
    return out


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else None
    data = json.load(open(src, encoding="utf-8")) if src else json.load(urllib.request.urlopen(SRC))
    for tol in (TOLERANCE, 0.0003):
        text = json.dumps(convert(data["features"], tol), ensure_ascii=False, separators=(",", ":"))
        if len(text.encode()) <= MAX_BYTES:
            break
    OUT.write_text(text)
    n = len(json.loads(text))
    print(f"{n} dongs, tolerance {tol}, {OUT.stat().st_size} bytes -> {OUT}")


if __name__ == "__main__":
    main()
