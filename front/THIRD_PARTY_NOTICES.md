# 오픈소스 고지

앱 안의 `오픈소스 고지` 화면(프로필)과 같은 내용이다.

## 서울 구 경계 데이터
- 원본: 통계청(KOSTAT) 2013 행정구역 경계
- 가공: [southkorea/seoul-maps](https://github.com/southkorea/seoul-maps) `kostat/2013/json/seoul_municipalities_topo_simple.json` (Lucy Park 외)
- 라이선스: Apache License 2.0 (https://www.apache.org/licenses/LICENSE-2.0)
- 이 앱은 `front/scripts/seoul-boundaries.py`로 TopoJSON을 풀어 `TastileCore/Resources/seoul-districts.json`으로 바꿔 쓴다.

## 서울 행정동 경계 데이터
- 원본: 통계청 SGIS 행정동 경계 (공공누리 제1유형, 출처표시)
- 가공: [vuski/admdongkor](https://github.com/vuski/admdongkor) `ver20261001/HangJeongDong_ver20261001.geojson`
- 라이선스: Creative Commons Attribution 4.0 (https://creativecommons.org/licenses/by/4.0/)
- 이 앱은 `front/scripts/seoul-dongs.py`로 서울만 남기고 경계를 단순화해(Douglas–Peucker 0.0002도) `TastileCore/Resources/seoul-dongs.json`으로 바꿔 쓴다.

## NAVER Maps iOS SDK
- [navermaps/SPM-NMapsMap](https://github.com/navermaps/SPM-NMapsMap) 3.24.1
- NAVER Cloud Platform Maps 이용약관을 따른다.
