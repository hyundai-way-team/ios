#!/usr/bin/env python3
"""TMAP REST 흉내 서버. 실제 키 없이 앱의 TMAP 코드를 시험할 때 씁니다.

    python3 tools/tmap/stub_server.py [--port 8790] [--host 127.0.0.1] [--fixtures DIR]

- POST /tmap/routes, POST /tmap/routes/pedestrian: 출발지와 도착지 사이에 직각으로 꺾이는 길을 만들어 줍니다.
  꺾는 곳은 turnType 12(좌)·13(우), 중간 직진은 11, 도착은 201 입니다. totalValue=2 면 합계만 줍니다.
- GET /tmap/pois: 검색어에 '신촌'이 있으면 본보기(pois-sinchon.json)를, 아니면 만든 장소를 줍니다.
  searchtypCd=R 이면 centerLat/centerLon 둘레 radius km 안의 장소만 가까운 순으로 주고, 중심이나 반경이 없으면 400 입니다.
  searchtypCd=A(기본)는 중심을 보지 않고 서울 시청 둘레에 만든 장소를 줍니다. 검색어에 '없는'이 있으면 204 입니다.
- GET /tmap/geo/reversegeocoding: 본보기와 같은 모양의 주소를 줍니다. 한국 밖이면 204 입니다.
  네 칸 중 한 칸은 점에 도로명 주소가 없어 TMAP 이 1km 안에서 찾아 준 것처럼 mappingDistance 가 150m 넘는 도로명 주소를 줍니다.
- appKey 머리글이 없으면 TMAP 과 같은 401 을 줍니다. 값은 무엇이든 받고 로그에 적지 않습니다.
  오류를 시험하려면 키를 stub-invalid(403), stub-quota(429 QUOTA_EXCEEDED), stub-throttled(429 THROTTLED),
  stub-slow(5초 뒤 답)로 줍니다.

표준 라이브러리만 씁니다. 기본 주소는 127.0.0.1 이라 Android 에뮬레이터는 10.0.2.2, iOS 시뮬레이터는 localhost 로 닿습니다.
"""

import argparse
import hashlib
import json
import math
import sys
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

KOREA_LAT = (33.0, 39.0)
KOREA_LON = (124.0, 132.0)
EARTH_RADIUS = 6_371_000.0
CAR_METERS_PER_SECOND = 8.0
WALK_METERS_PER_SECOND = 1.1
ROAD_NAMES = ["신촌로", "연세로", "명물길", "와우산로", "독막로"]
SINCHON = (37.5551, 126.9368)
SEOUL = (37.5665, 126.9780)

SCRIPT_DIR = Path(__file__).resolve().parent
FIXTURE_DIRS = [
    SCRIPT_DIR / "../../WayKit/Tests/WayTmapTests/Fixtures/tmap",
    SCRIPT_DIR / "../../data/tmap/src/test/resources/tmap",
]


def error_body(status, category, code, message):
    return {"error": {"id": str(status), "category": category, "code": code, "message": message}}


def in_korea(lat, lon):
    return KOREA_LAT[0] <= lat <= KOREA_LAT[1] and KOREA_LON[0] <= lon <= KOREA_LON[1]


def meters_between(a, b):
    lat1, lon1 = map(math.radians, a)
    lat2, lon2 = map(math.radians, b)
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2
    return 2 * EARTH_RADIUS * math.asin(math.sqrt(h))


def number(value):
    try:
        return float(str(value).strip())
    except (TypeError, ValueError):
        return None


def turn_type(before, corner, after):
    """좌회전이면 12, 우회전이면 13. 경도는 위도에 맞춰 줄여서 평면으로 봅니다."""
    scale = math.cos(math.radians(corner[0]))
    ax, ay = (corner[1] - before[1]) * scale, corner[0] - before[0]
    bx, by = (after[1] - corner[1]) * scale, after[0] - corner[0]
    cross = ax * by - ay * bx
    if abs(cross) < 1e-12:
        return 11
    return 12 if cross > 0 else 13


def corners(start, end):
    """출발 → 경도 쪽으로 40% → 위도 쪽으로 끝까지 → 남은 경도. 길이가 없는 다리는 뺍니다."""
    mid_lon = start[1] + (end[1] - start[1]) * 0.4
    points = [start, (start[0], mid_lon), (end[0], mid_lon), end]
    kept = [points[0]]
    for point in points[1:]:
        if meters_between(kept[-1], point) >= 1.0:
            kept.append(point)
    if len(kept) == 1:
        kept.append(end)
    return kept


def route(start, end, walking, total_only, start_name="", end_name=""):
    speed = WALK_METERS_PER_SECOND if walking else CAR_METERS_PER_SECOND
    points = corners(start, end)
    legs = []
    for i, (a, b) in enumerate(zip(points, points[1:])):
        meters = meters_between(a, b)
        if i == 0 and meters >= 200:
            middle = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
            legs.append((a, middle, 11))
            legs.append((middle, b, None))
        else:
            legs.append((a, b, None))
    total_meters = round(sum(meters_between(a, b) for a, b, _ in legs))
    total_seconds = round(total_meters / speed)
    totals = {"totalDistance": total_meters, "totalTime": total_seconds}
    if not walking:
        totals.update({"totalFare": 0, "taxiFare": 4_800 + 100 * (total_meters // 131)})
    if total_only:
        return {"type": "FeatureCollection", "features": [{"type": "Feature", "properties": totals}]}, total_meters, total_seconds, 0

    start_type, guide_type, end_type = ("SP", "GP", "EP") if walking else ("S", "N", "E")
    features = []
    index = 0
    point_index = 0

    def add_point(at, kind, point_type, description, road, extra=None):
        nonlocal index, point_index
        properties = {
            "index": index,
            "pointIndex": point_index,
            "name": end_name if kind == 201 and walking else "",
            "description": description,
            "nextRoadName": road,
            "turnType": kind,
            "pointType": point_type,
            "facilityType": "11",
        }
        properties.update(extra or {})
        features.append({"type": "Feature", "geometry": {"type": "Point", "coordinates": [at[1], at[0]]}, "properties": properties})
        index += 1
        point_index += 1

    first_road = ROAD_NAMES[0]
    add_point(start, 200, start_type, f"{first_road} 을 따라 이동", first_road, totals)
    turns = 0
    for line_index, (a, b, next_turn) in enumerate(legs):
        road = ROAD_NAMES[line_index % len(ROAD_NAMES)]
        meters = round(meters_between(a, b))
        features.append({
            "type": "Feature",
            "geometry": {"type": "LineString", "coordinates": [[a[1], a[0]], [(a[1] + b[1]) / 2, (a[0] + b[0]) / 2], [b[1], b[0]]]},
            "properties": {
                "index": index,
                "lineIndex": line_index,
                "name": road,
                "description": f"{road}, {meters}m",
                "distance": meters,
                "time": round(meters / speed),
                "roadType": 21 if walking else 3,
                "facilityType": "11" if walking else "0",
            },
        })
        index += 1
        if line_index == len(legs) - 1:
            add_point(b, 201, end_type, "도착", "")
            continue
        following = legs[line_index + 1]
        kind = next_turn or turn_type(a, b, following[1])
        next_road = ROAD_NAMES[(line_index + 1) % len(ROAD_NAMES)]
        label = {11: "직진", 12: "좌회전", 13: "우회전"}[kind]
        add_point(b, kind, guide_type, f"{next_road} 방면으로 {label}", next_road)
        turns += 1
    return {"type": "FeatureCollection", "features": features}, total_meters, total_seconds, turns


def load_fixture(fixtures, name):
    for directory in ([Path(fixtures)] if fixtures else []) + FIXTURE_DIRS:
        path = (directory / name).resolve()
        if path.is_file():
            return json.loads(path.read_text(encoding="utf-8"))
    return None


def made_up_pois(keyword, center, count):
    seed = int(hashlib.sha256(keyword.encode("utf-8")).hexdigest(), 16)
    pois = []
    for i in range(count):
        angle = (seed % 360 + i * 137.5) * math.pi / 180
        distance = 150 + 180 * i
        north, east = distance * math.cos(angle), distance * math.sin(angle)
        lat = center[0] + math.degrees(north / EARTH_RADIUS)
        lon = center[1] + math.degrees(east / (EARTH_RADIUS * math.cos(math.radians(center[0]))))
        number_ = i + 1
        pois.append({
            "id": str(9_000_000 + (seed % 10_000) * 100 + number_),
            "pkey": str(900_000_000 + number_),
            "navSeq": "1",
            "collectionType": "poi",
            "name": f"{keyword} {number_}",
            "telNo": "",
            "frontLat": f"{lat + 0.00003:.8f}",
            "frontLon": f"{lon + 0.00003:.8f}",
            "noorLat": f"{lat:.8f}",
            "noorLon": f"{lon:.8f}",
            "upperAddrName": "서울",
            "middleAddrName": "스텁구",
            "lowerAddrName": "스텁동",
            "detailAddrName": "",
            "firstNo": str(number_),
            "secondNo": "",
            "roadName": "스텁로",
            "firstBuildNo": str(10 * number_),
            "secondBuildNo": "",
            "radius": f"{distance / 1000:.3f}",
            "rpFlag": "16",
            "parkFlag": "0",
            "newAddressList": {"newAddress": [{
                "centerLat": f"{lat:.8f}",
                "centerLon": f"{lon:.8f}",
                "frontLat": f"{lat + 0.00003:.8f}",
                "frontLon": f"{lon + 0.00003:.8f}",
                "roadName": "스텁로",
                "bldNo1": str(10 * number_),
                "bldNo2": "",
                "fullAddressRoad": f"서울특별시 스텁구 스텁로 {10 * number_}",
            }]},
        })
    return pois


def poi_location(poi):
    lat, lon = number(poi.get("frontLat")), number(poi.get("frontLon"))
    if not lat or not lon:
        lat, lon = number(poi.get("noorLat")), number(poi.get("noorLon"))
    return lat or 0.0, lon or 0.0


def address(lat, lon):
    cell = int(hashlib.sha256(f"{round(lat, 4)},{round(lon, 4)}".encode()).hexdigest(), 16)
    building_number = cell % 200 + 1
    bunji = f"{cell % 90 + 1}-{cell % 7 + 1}"
    building = f"스텁빌딩 {building_number}" if building_number % 3 else ""
    far = cell % 4 == 0
    mapping_distance = 150 + cell % 600 if far else cell % 20
    return {"addressInfo": {
        "fullAddress": f"서울특별시 스텁구 스텁동,서울특별시 스텁구 스텁동 {bunji},서울특별시 스텁구 스텁로 {building_number}",
        "addressKey": "",
        "roadAddressKey": "",
        "addressType": "A10",
        "city_do": "서울특별시",
        "gu_gun": "스텁구",
        "eup_myun": "",
        "adminDong": "스텁동",
        "adminDongCode": "",
        "legalDong": "스텁동",
        "legalDongCode": "",
        "ri": "",
        "bunji": bunji,
        "roadName": "스텁로",
        "buildingIndex": str(building_number),
        "buildingName": building,
        "mappingDistance": f"{mapping_distance:.1f}",
        "roadCode": "",
    }}


class Handler(BaseHTTPRequestHandler):
    server_version = "TmapStub/1.0"
    fixtures = None

    def log_message(self, format, *args):
        pass

    def do_GET(self):
        self.handle_request()

    def do_POST(self):
        self.handle_request()

    def handle_request(self):
        started = time.monotonic()
        parsed = urllib.parse.urlsplit(self.path)
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length > 0 else b""
        status, body, summary = self.answer(parsed.path, urllib.parse.parse_qs(parsed.query), raw)
        data = b"" if body is None else json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        if body is not None:
            self.send_header("Content-Type", "application/json;charset=UTF-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
        elapsed = (time.monotonic() - started) * 1000
        print(f"{time.strftime('%H:%M:%S')} {self.command} {parsed.path} {status} {summary} ({elapsed:.0f}ms)", flush=True)

    def answer(self, path, query, raw):
        key = (self.headers.get("appKey") or "").strip()
        if not key:
            return 401, error_body(401, "gw", "UNAUTHORIZED", "Unauthorized"), "appKey 없음"
        if key == "stub-invalid":
            return 403, error_body(403, "gw", "INVALID_API_KEY", "Forbidden"), "잘못된 키 흉내"
        if key == "stub-quota":
            return 429, error_body(429, "gw", "QUOTA_EXCEEDED", "Limit Exceeded - SLA 초과"), "하루 무료량 흉내"
        if key == "stub-throttled":
            return 429, error_body(429, "gw", "THROTTLED", "Too Many Requests"), "초당 제한 흉내"
        if key == "stub-slow":
            time.sleep(5)

        if self.command == "POST" and path in ("/tmap/routes", "/tmap/routes/pedestrian"):
            return self.route(path.endswith("pedestrian"), self.form(raw))
        if self.command == "GET" and path == "/tmap/pois":
            return self.pois(query)
        if self.command == "GET" and path == "/tmap/geo/reversegeocoding":
            return self.reverse(query)
        return 403, error_body(403, "gw", "MISSING_AUTHENTICATION_TOKEN", "Missing Authentication Token"), "없는 API"

    def form(self, raw):
        text = raw.decode("utf-8", errors="replace")
        if "json" in (self.headers.get("Content-Type") or ""):
            try:
                value = json.loads(text or "{}")
                return {k: str(v) for k, v in value.items()} if isinstance(value, dict) else {}
            except json.JSONDecodeError:
                return None
        return {k: v[0] for k, v in urllib.parse.parse_qs(text).items()}

    def route(self, walking, fields):
        if fields is None:
            return 400, error_body(400, "tmap", "1101", "JSON 형식 오류"), "본문 오류"
        start = (number(fields.get("startY")), number(fields.get("startX")))
        end = (number(fields.get("endY")), number(fields.get("endX")))
        if None in start or None in end:
            return 400, error_body(400, "tmap", "9401", "필수 파라미터 누락"), "좌표 없음"
        if walking and not (fields.get("startName") and fields.get("endName")):
            return 400, error_body(400, "tmap", "9401", "필수 파라미터 누락"), "이름 없음"
        if not in_korea(*start) or not in_korea(*end):
            return 400, error_body(400, "tmap", "1009", "좌표 범위 오류"), "한국 밖"
        if meters_between(start, end) < 1.0:
            return 204, None, "같은 곳"
        total_only = str(fields.get("totalValue", "1")).strip() == "2"
        body, meters, seconds, turns = route(
            start, end, walking, total_only,
            urllib.parse.unquote(fields.get("startName", "")), urllib.parse.unquote(fields.get("endName", "")),
        )
        kind = "도보" if walking else "차"
        return 200, body, f"{kind} {meters}m {seconds}s 꺾임 {turns}" + (" 합계만" if total_only else "")

    def pois(self, query):
        keyword = (query.get("searchKeyword") or [""])[0].strip()
        if not keyword:
            return 400, error_body(400, "tmap", "9401", "필수 파라미터 누락"), "검색어 없음"
        if "없는" in keyword:
            return 204, None, "결과 없음"
        count = max(1, min(150, int(number((query.get("count") or ["20"])[0]) or 20)))
        by_distance = (query.get("searchtypCd") or ["A"])[0].strip().upper() == "R"
        lat = number((query.get("centerLat") or [""])[0])
        lon = number((query.get("centerLon") or [""])[0])
        radius = number((query.get("radius") or [""])[0])
        if by_distance and (lat is None or lon is None or radius is None):
            return 400, error_body(400, "tmap", "9401", "필수 파라미터 누락"), "거리 순에 중심·반경 없음"
        center = (lat, lon) if by_distance else SEOUL
        if "신촌" in keyword:
            fixture = load_fixture(self.fixtures, "pois-sinchon.json")
            found = fixture["searchPoiInfo"]["pois"]["poi"] if fixture else made_up_pois(keyword, SINCHON, count)
        else:
            found = made_up_pois(keyword, center, count)
        if by_distance:
            placed = [(meters_between(center, poi_location(poi)), poi) for poi in found]
            found = [poi for meters, poi in sorted(placed, key=lambda pair: pair[0]) if radius <= 0 or meters <= radius * 1000]
        found = found[:count]
        if not found:
            return 204, None, "반경 안에 없음"
        body = {"searchPoiInfo": {"totalCount": str(len(found)), "count": str(len(found)), "page": "1", "pois": {"poi": found}}}
        return 200, body, f"장소 {len(found)}곳" + (f" 거리 순 {radius:g}km" if by_distance else " 정확도 순")

    def reverse(self, query):
        lat = number((query.get("lat") or [""])[0])
        lon = number((query.get("lon") or [""])[0])
        if lat is None or lon is None:
            return 400, error_body(400, "tmap", "9401", "필수 파라미터 누락"), "좌표 없음"
        if not in_korea(lat, lon):
            return 204, None, "한국 밖"
        return 200, address(lat, lon), "주소"


def main():
    parser = argparse.ArgumentParser(description="TMAP REST 흉내 서버")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8790)
    parser.add_argument("--fixtures", help="pois-sinchon.json 이 있는 폴더(없으면 저장소 안의 본보기를 찾습니다)")
    args = parser.parse_args()
    Handler.fixtures = args.fixtures
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"TMAP 흉내 서버: http://{args.host}:{args.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
