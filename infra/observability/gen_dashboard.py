"""Tastile Grafana 대시보드(JSON) 생성기.

볼트의 Grafana·Loki 템플릿(gen_dashboard.py)을 복사해 Tastile 로그 형식에 맞췄다.
    python3 infra/observability/gen_dashboard.py infra/observability/grafana/dashboards/tastile.json

전제 (로그 형식, spec/features/infra-json-logging.md):
  - 모든 서비스가 JSON 한 줄 로그. 요청 완료 로그 message="request completed",
    필드 method / path / status / durationMs / userId / requestId (place 는 cache, strategy 도)
  - 도메인 로그: place "recommend rank failed"(reason), worker "review event applied"(lagMs)
  - Loki 라벨: env, app (Alloy 가 compose 서비스명을 app 으로 붙인다)
  - k6 → Prometheus remote write (k6_http_reqs_total{expected_response}, k6_http_req_duration_p95/p99, k6_vus)

템플릿과 다른 점: 필드 이름을 FIELDS 설정으로 뺐다(템플릿은 pino 이름을 쿼리에 박아 둠).
pino 전제 패널(힙·RSS, 앱 기동 횟수, 큰 요청/응답, IP·사용자 Top, 끝나지 않은 요청)은 뺐고
k6(Prometheus)·도메인(캐시 적중률, 추천 전략, 폴백, worker) 줄을 더했다.
화면에서 고친 내용은 여기 반영해 다시 만든다 (Grafana 의 allowUiUpdates 변경은 파일에 남지 않는다).
"""

import json
import sys

# ───────── 프로젝트 설정 ─────────
TITLE = "Tastile 로그 · 지표"
UID = "tastile"
TAGS = ["tastile"]
ENVS = ["local"]  # 첫 번째가 기본 선택
# 앱(compose 서비스명) → 고정 색 (필터해도 색이 안 바뀐다)
APPS = {
    "gateway": "#3987e5",
    "auth": "#d95926",
    "place": "#199e70",
    "recommend": "#8e5bd6",
    "recommend-worker": "#c2499b",
}
GATEWAY = "gateway"  # 요청 추적에 같이 볼 게이트웨이 로그 app 라벨
STREAM_PATHS: list[str] = []  # 원래 안 끝나는 요청(SSE·웹소켓). 지금은 없다
# 템플릿의 pino 필드 → 이 프로젝트 필드 (spec/convention/api.md 로그 절)
FIELDS = {
    "msg": "message",
    "reqId": "requestId",
    "url": "path",
    "method": "method",
    "status": "status",
    "duration": "durationMs",
    "user": "userId",
}
DONE_MSG = "request completed"
LEVELS = {"error": "ERROR", "warn": "WARN"}
# ────────────────────────────────

F = FIELDS
LOKI = {"type": "loki", "uid": "loki"}
PROM = {"type": "prometheus", "uid": "prometheus"}
SEL = '{env="$env", app=~"$app"}'


def done(selector: str = SEL) -> str:
    """요청 완료 로그만 (문자열 필터로 먼저 줄이고 json 으로 정확히 거른다)."""
    return f'{selector} |= "{DONE_MSG}" | json | {F["msg"]}="{DONE_MSG}"'


def app_sel(app: str) -> str:
    return '{env="$env", app="' + app + '"}'


def domain(app: str, message: str) -> str:
    return f'{app_sel(app)} |= "{message}" | json | {F["msg"]}="{message}"'


DONE = done()
PLACE_DONE = done(app_sel("place"))
# 숫자 id 를 :id 로 묶는다 (타일 경로 /tiles/16/55883/25378 → /tiles/:id/:id/:id). 경로에 쿼리는 원래 없다
PATH = 'label_format path=`{{ regexReplaceAll "/[0-9]+" .' + F["url"] + ' "/:id" }}`'
STATUS = F["status"]
DURATION = F["duration"]

STATUS_COLORS = {"2xx": "#0ca30c", "3xx": "#8e8d87", "4xx": "#fab219", "5xx": "#d03b3b"}
STRATEGY_COLORS = {"als": "#199e70", "popularity": "#8e8d87"}


def color_overrides(m):
    return [
        {
            "matcher": {"id": "byName", "options": k},
            "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": v}}],
        }
        for k, v in m.items()
    ]


def target(expr, legend=None, instant=False, ref="A", ds=LOKI):
    t = {"refId": ref, "datasource": ds, "expr": expr}
    if ds is LOKI:
        t["queryType"] = "instant" if instant else "range"
    else:
        t["instant"] = instant
        t["range"] = not instant
    if legend:
        t["legendFormat"] = legend
    return t


_id = [0]


def panel(kind, title, pos, targets, desc=None, unit=None, overrides=None, opts=None, custom=None,
          defaults=None, ds=LOKI):
    _id[0] += 1
    fd = (
        {"custom": {"lineWidth": 2, "fillOpacity": 0, "showPoints": "never", "spanNulls": True, **(custom or {})}}
        if kind == "timeseries"
        else {}
    )
    if unit:
        fd["unit"] = unit
    fd.update(defaults or {})
    p = {
        "id": _id[0],
        "type": kind,
        "title": title,
        "gridPos": dict(zip("xywh", pos)),
        "datasource": ds,
        "targets": targets,
        "fieldConfig": {"defaults": fd, "overrides": overrides or []},
    }
    if desc:
        p["description"] = desc
    if kind == "timeseries":
        p["options"] = {
            "legend": {"displayMode": "list", "placement": "bottom"},
            "tooltip": {"mode": "multi", "sort": "desc"},
        }
    if opts:
        p.setdefault("options", {}).update(opts)
    return p


def stat(title, pos, expr, unit=None, desc=None, thresholds=None, decimals=None, ds=LOKI):
    d = {
        "color": {"mode": "thresholds"},
        "thresholds": {"mode": "absolute", "steps": thresholds or [{"color": "text", "value": None}]},
    }
    if decimals is not None:
        d["decimals"] = decimals
    return panel(
        "stat", title, pos, [target(expr, instant=True, ds=ds)], desc=desc, unit=unit, defaults=d, ds=ds,
        opts={"reduceOptions": {"calcs": ["lastNotNull"]}, "colorMode": "value", "graphMode": "none",
              "textMode": "value"},
    )


def row(title, y, collapsed=False, panels=None):
    _id[0] += 1
    return {"id": _id[0], "type": "row", "title": title, "collapsed": collapsed,
            "gridPos": {"x": 0, "y": y, "w": 24, "h": 1}, "panels": panels or []}


def table(title, pos, labels, cols, desc=None):
    """cols: [(expr, 열 이름, unit, decimals)]. 같은 라벨로 합쳐 한 표로 보여준다"""
    targets, overrides = [], []
    for i, (expr, name, unit, dec) in enumerate(cols):
        ref = chr(65 + i)
        targets.append(target(expr, instant=True, ref=ref))
        overrides.append({"matcher": {"id": "byName", "options": f"Value #{ref}"},
                          "properties": [{"id": "displayName", "value": name}, {"id": "unit", "value": unit},
                                         {"id": "decimals", "value": dec}]})
    p = panel("table", title, pos, targets, desc=desc, overrides=overrides,
              opts={"sortBy": [{"displayName": cols[0][1], "desc": True}], "cellHeight": "sm"})
    p["transformations"] = [
        {"id": "merge", "options": {}},
        {"id": "organize", "options": {
            "excludeByName": {"Time": True},
            "indexByName": {**{lb: i for i, lb in enumerate(labels)},
                            **{f"Value #{chr(65 + i)}": len(labels) + i for i in range(len(cols))}}}},
        {"id": "filterByValue", "options": {
            "filters": [{"fieldName": "Value #A", "config": {"id": "isNull", "options": {}}}],
            "type": "exclude", "match": "any"}},
    ]
    return p


SUMMARY = (
    "{{.app}}  {{.level}}  {{with ." + STATUS + "}}{{.}} {{end}}{{." + F["method"] + "}} {{." + F["url"] + "}}"
    "  {{with ." + DURATION + "}}{{.}}ms {{end}} {{." + F["msg"] + "}}"
    "{{with ." + F["user"] + "}} user={{.}}{{end}}  requestId={{." + F["reqId"] + "}}"
)
LOG_OPTS = {"showTime": True, "wrapLogMessage": True, "sortOrder": "Descending", "enableLogDetails": True,
            "dedupStrategy": "none"}

warn5 = [{"color": "text", "value": None}, {"color": "#d03b3b", "value": 1}]
warn4 = [{"color": "text", "value": None}, {"color": "#fab219", "value": 1}]
K6 = '{testid=~"$testid"}'
K6_FAILED = '{testid=~"$testid", expected_response="false"}'

CACHE_ALL = f'{PLACE_DONE} | cache=~"HIT|MISS|BYPASS"'
CACHE_HIT = f'{PLACE_DONE} | cache="HIT"'
STRATEGY = f'{PLACE_DONE} | strategy=~"als|popularity"'
FALLBACK = domain("place", "recommend rank failed")
APPLIED = domain("recommend-worker", "review event applied")
LEVEL_RE = "|".join(LEVELS.values())


def build() -> dict:
    _id[0] = 0
    panels = [
        row("k6 부하 (Prometheus, testid 로 실행 선택)", 0),
        panel("timeseries", "k6 처리량 (요청/초)", (0, 1, 6, 8),
              [target(f"sum by (testid) (rate(k6_http_reqs_total{K6}[1m]))", "{{testid}}", ds=PROM)],
              unit="reqps", defaults={"min": 0}, ds=PROM),
        panel("timeseries", "k6 p95 / p99", (6, 1, 6, 8),
              [target(f"max by (testid) (k6_http_req_duration_p95{K6})", "{{testid}} p95", ds=PROM),
               target(f"max by (testid) (k6_http_req_duration_p99{K6})", "{{testid}} p99", ref="B", ds=PROM)],
              unit="s", defaults={"min": 0}, ds=PROM,
              desc="k6 클라이언트 기준 응답시간. 시나리오(warmup/measure)·상태별 시리즈 중 최댓값 (K6_PROMETHEUS_RW_TREND_STATS)"),
        panel("timeseries", "k6 에러율", (12, 1, 6, 8),
              [target(f"(sum by (testid) (rate(k6_http_reqs_total{K6_FAILED}[1m])) "
                     f"or 0 * sum by (testid) (rate(k6_http_reqs_total{K6}[1m]))) "
                     f"/ sum by (testid) (rate(k6_http_reqs_total{K6}[1m]))", "{{testid}}", ds=PROM)],
              unit="percentunit", defaults={"min": 0, "max": 1}, ds=PROM,
              desc="실패 요청 수 / 전체 요청 수 (expected_response=false). 실패가 없으면 빈 선이 아니라 0"),
        panel("timeseries", "k6 VU 수", (18, 1, 6, 8),
              [target(f"max by (testid) (k6_vus{K6})", "{{testid}}", ds=PROM)], unit="short", defaults={"min": 0}, ds=PROM),
        panel("timeseries", "k6 p95 (엔드포인트별)", (0, 9, 24, 8),
              [target(f"max by (testid, endpoint) (k6_http_req_duration_p95{K6})", "{{testid}} {{endpoint}}", ds=PROM)],
              unit="s", defaults={"min": 0}, ds=PROM, desc="k6 스크립트가 요청에 붙인 endpoint 태그"),

        row("한눈에 (선택한 기간, 로그)", 17),
        stat("요청 수", (0, 18, 6, 4), f"sum(count_over_time({DONE} [$__range]))", unit="short",
             desc="gateway 와 뒤쪽 서비스가 각각 남기므로 앱 필터로 나눠 본다"),
        stat("5xx", (6, 18, 6, 4), f"sum(count_over_time({DONE} | {STATUS} >= 500 [$__range])) or vector(0)",
             thresholds=warn5, desc="서버 에러 응답 수"),
        stat("4xx", (12, 18, 6, 4),
             f"sum(count_over_time({DONE} | {STATUS} >= 400 | {STATUS} < 500 [$__range])) or vector(0)",
             thresholds=warn4),
        stat("응답시간 p95", (18, 18, 6, 4),
             f"quantile_over_time(0.95, {DONE} | unwrap {DURATION} [$__range]) by ()", unit="ms", decimals=0),

        row("도메인 (로그)", 22),
        panel("timeseries", "타일 캐시 적중률", (0, 23, 6, 8),
              [target(f"sum(count_over_time({CACHE_HIT} [1m])) / sum(count_over_time({CACHE_ALL} [1m]))", "HIT 비율")],
              unit="percentunit", defaults={"min": 0, "max": 1},
              desc="place 요청 완료 로그의 cache 필드 (X-Cache). HIT / (HIT+MISS+BYPASS)"),
        stat("타일 캐시 적중률 (기간)", (6, 23, 3, 4),
             f"sum(count_over_time({CACHE_HIT} [$__range])) / sum(count_over_time({CACHE_ALL} [$__range]))",
             unit="percentunit", decimals=1),
        stat("타일 BYPASS (기간)", (9, 23, 3, 4),
             f'sum(count_over_time({PLACE_DONE} | cache="BYPASS" [$__range])) or vector(0)',
             thresholds=warn4, desc="Redis 장애로 DB 로 우회한 타일 요청"),
        panel("timeseries", "추천 전략 비율 (als / popularity, 분당)", (12, 23, 6, 8),
              [target(f"sum by (strategy) (count_over_time({STRATEGY} [1m]))", "{{strategy}}")],
              unit="short", overrides=color_overrides(STRATEGY_COLORS), defaults={"min": 0},
              custom={"drawStyle": "bars", "fillOpacity": 80, "lineWidth": 1, "stacking": {"mode": "percent"}},
              desc="place 추천 요청 완료 로그의 strategy. 비로그인·신규 유저·recommend 장애는 popularity"),
        stat("als 비율 (기간)", (18, 23, 6, 4),
             f'sum(count_over_time({STRATEGY} | strategy="als" [$__range])) / sum(count_over_time({STRATEGY} [$__range]))',
             unit="percentunit", decimals=1),
        stat("추천 폴백 (기간)", (6, 27, 6, 4),
             f"sum(count_over_time({FALLBACK} [$__range])) or vector(0)", thresholds=warn4,
             desc="place 가 recommend 호출에 실패해 인기순으로 응답한 횟수"),
        stat("worker 처리 지연 p95 (기간)", (18, 27, 6, 4),
             f"quantile_over_time(0.95, {APPLIED} | unwrap lagMs [$__range]) by ()", unit="ms", decimals=0,
             desc="리뷰 등록(occurredAt)부터 유저 벡터 갱신 완료까지"),
        panel("timeseries", "추천 폴백 / 분 (사유별)", (0, 31, 8, 8),
              [target(f"sum by (reason) (count_over_time({FALLBACK} [1m]))", "{{reason}}")],
              unit="short", defaults={"min": 0},
              desc="place 'recommend rank failed'. connect / timeout / status=<n> / invalid-body"),
        panel("timeseries", "worker 처리 / 분", (8, 31, 8, 8),
              [target(f"sum(count_over_time({APPLIED} [1m]))", "applied"),
               target(f'sum(count_over_time({app_sel("recommend-worker")} |= "review event skipped" [1m]))',
                      "skipped", ref="B")],
              unit="short", defaults={"min": 0}, desc="recommend-worker 'review event applied' / 'skipped'"),
        panel("timeseries", "worker 처리 지연 p95 (lagMs)", (16, 31, 8, 8),
              [target(f"quantile_over_time(0.95, {APPLIED} | unwrap lagMs [1m]) by ()", "lag p95"),
               target(f"quantile_over_time(0.95, {APPLIED} | unwrap durationMs [1m]) by ()", "처리 p95", ref="B")],
              unit="ms", defaults={"min": 0}),

        row("요청 (로그)", 39),
        panel("timeseries", "요청 수 / 분", (0, 40, 8, 8),
              [target(f"sum by (app) (count_over_time({DONE} [1m]))", "{{app}}")],
              unit="short", overrides=color_overrides(APPS), defaults={"min": 0}),
        panel("timeseries", "상태 코드 / 분", (8, 40, 8, 8),
              [target(f'sum by (status_class) (count_over_time({DONE} | label_format status_class=`{{{{ substr 0 1 .{STATUS} }}}}xx` [1m]))',
                      "{{status_class}}")],
              unit="short", overrides=color_overrides(STATUS_COLORS), defaults={"min": 0},
              custom={"drawStyle": "bars", "fillOpacity": 80, "lineWidth": 1, "stacking": {"mode": "normal"}}),
        panel("timeseries", "응답시간 p95", (16, 40, 8, 8),
              [target(f"quantile_over_time(0.95, {DONE} | unwrap {DURATION} [1m]) by (app)", "{{app}}")],
              unit="ms", overrides=color_overrides(APPS), defaults={"min": 0}),

        row("경로별 (로그)", 48),
        table("느린 경로 Top 15 (p95)", (0, 49, 12, 10), ["app", "path"],
              [(f"topk(15, quantile_over_time(0.95, {DONE} | {PATH} | unwrap {DURATION} [$__range]) by (app, path))", "p95", "ms", 0),
               (f"max_over_time({DONE} | {PATH} | unwrap {DURATION} [$__range]) by (app, path)", "최대", "ms", 0)],
              desc="숫자 id 는 :id 로 묶는다 (타일 경로는 /api/v1/places/tiles/:id/:id/:id 한 줄)"),
        table("에러 많은 경로 Top 15", (12, 49, 12, 10), ["app", "path"],
              [(f"topk(15, sum by (app, path) (count_over_time({DONE} | {STATUS} >= 400 | {PATH} [$__range])))", "에러 수", "short", 0),
               (f"sum by (app, path) (count_over_time({DONE} | {STATUS} >= 400 | {PATH} [$__range])) / sum by (app, path) (count_over_time({DONE} | {PATH} [$__range]))", "에러율", "percentunit", 1)],
              desc="4xx + 5xx. 에러율 = 에러 수 / 그 경로 전체 요청"),

        row("에러 · 느린 요청 로그", 59),
        panel("logs", "에러 · 경고", (0, 60, 12, 12),
              [target(SEL + f' | json | level=~"{LEVEL_RE}" | line_format `' + SUMMARY + "`")],
              opts=LOG_OPTS, desc="5xx 는 error 필드에 스택이 같이 남는다. 줄을 펼쳐 확인"),
        panel("logs", "1초 넘게 걸린 요청", (12, 60, 12, 12),
              [target(DONE + f" | {DURATION} > 1000 | line_format `" + SUMMARY + "`")],
              opts=LOG_OPTS, desc="requestId 를 복사해 위쪽 '요청 id' 에 넣으면 그 요청의 전체 로그를 본다"),

        row("로그 · 요청 추적", 72),
        panel("logs", f"로그 (요청 id 를 넣으면 {GATEWAY}·place·recommend·worker 로그를 같이 본다)", (0, 73, 24, 18),
              [target('{env="$env", app=~"$app|' + GATEWAY + '"} |= "$requestId" |~ "$search"')],
              opts={"showTime": True, "wrapLogMessage": True, "sortOrder": "Descending", "enableLogDetails": True,
                    "prettifyLogMessage": False}),
    ]
    return {
        "uid": UID, "title": TITLE, "tags": TAGS, "timezone": "browser",
        "schemaVersion": 39, "refresh": "30s", "time": {"from": "now-1h", "to": "now"}, "graphTooltip": 1,
        "templating": {"list": [
            {"name": "env", "label": "환경", "type": "custom", "query": ",".join(ENVS),
             "current": {"text": ENVS[0], "value": ENVS[0]}, "options": []},
            {"name": "app", "label": "앱", "type": "custom", "query": ",".join(APPS), "multi": True,
             "includeAll": True, "allValue": "|".join(APPS), "current": {"text": "All", "value": "$__all"},
             "options": []},
            {"name": "testid", "label": "k6 실행", "type": "query", "datasource": PROM,
             "query": {"query": "label_values(k6_http_reqs_total, testid)", "refId": "testid"},
             "definition": "label_values(k6_http_reqs_total, testid)", "refresh": 2, "multi": True,
             "includeAll": True, "allValue": ".*", "current": {"text": "All", "value": "$__all"}, "options": []},
            {"name": "requestId", "label": "요청 id", "type": "textbox", "query": "",
             "current": {"text": "", "value": ""}},
            {"name": "search", "label": "검색(정규식)", "type": "textbox", "query": "",
             "current": {"text": "", "value": ""}},
        ]},
        "panels": panels,
    }


if __name__ == "__main__":
    dash = build()
    with open(sys.argv[1], "w", encoding="utf-8") as f:
        json.dump(dash, f, ensure_ascii=False, indent=2)
        f.write("\n")
    print("ok", len(dash["panels"]))
