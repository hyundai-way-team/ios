# TMAP 응답 본보기

`WayTmapTests`가 읽는 TMAP REST 응답입니다. 실제 키로 받은 것은 하나뿐이고 나머지는 문서를 보고 만들었습니다. 실제 키가 생기면 다시 받아 바꿉니다. 키는 파일에 넣지 않습니다.

| 파일 | 출처 |
|---|---|
| `car-route-full.json` | 문서 예시를 줄인 것(doc-derived). 서버 저장소 `server/src/test/resources/tmap/route-full.json`을 그대로 옮겼습니다 |
| `car-route-total-only.json` | `totalValue=2` 응답 모양(doc-derived). 서버의 `route-total-only.json`을 옮겼습니다 |
| `error-400-2902.json` | 문서 오류 표의 2902 코드를 오류 모양에 넣은 것(doc-derived). 서버에서 옮겼습니다 |
| `error-403-invalid-key.json` | 2026-12-18에 잘못된 키로 받은 실제 본문(recorded 2026-12-18). 서버에서 옮겼습니다 |
| `error-401-unauthorized.json` | 문서 오류 표의 401 UNAUTHORIZED(doc-derived) |
| `error-429-quota-exceeded.json` | 문서 오류 표의 429 QUOTA_EXCEEDED(doc-derived) |
| `error-429-throttled.json` | 문서 오류 표의 429 THROTTLED(doc-derived) |
| `pedestrian-route.json` | 보행자 경로 문서의 속성 이름으로 만든 신촌 길(doc-derived). 좌표와 거리는 지어낸 값입니다 |
| `pois-sinchon.json` | 장소 통합 검색 문서의 `searchPoiInfo` 모양(doc-derived). 좌표는 글자로 옵니다. 둘째 장소는 `frontLat`이 `0.0`이라 중심 좌표를 씁니다 |
| `reverse-sinchon.json` | Reverse Geocoding 문서의 `addressInfo` 모양, `addressType=A10`(doc-derived). 건물 이름은 지어낸 값입니다 |
| `reverse-extended.json` | 같은 모양에서 점에 도로명 주소가 없어 TMAP이 1km 안의 도로명 주소를 찾아 준 경우(`newAddressExtend` 기본값 Y, doc-derived). `mappingDistance`가 412m이고 이름과 번지는 지어낸 값입니다 |

204(결과 없음)는 본문이 없어서 파일을 두지 않고 시험 안에서 만듭니다.
