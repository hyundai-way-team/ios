# WAY iPhone · CarPlay

**도착하면 바로 타고 출발하는 1분 픽업 서비스** WAY의 iPhone · CarPlay 앱과 동승자 App Clip입니다. 같은 픽업 흐름을 담은 Android 앱(Pleos 차량 앱, Android Auto)은 [hyundai-way-team/android](https://github.com/hyundai-way-team/android)에 있습니다.

이 저장소는 android 저장소의 `ios/` 폴더를 기록과 함께 옮긴 것입니다. 옮기기 전 커밋 메시지의 `#16` 같은 번호는 android 저장소의 이슈와 PR입니다(`#16`은 hyundai-way-team/android#16).

## 구조

픽업 규칙과 서버 연결은 Swift 패키지 `WayKit`에 있고, 앱 프로젝트 `Way.xcodeproj`는 화면과 기기 연동만 맡습니다.

| 위치 | 하는 일 |
|---|---|
| `WayKit` `WayDomain` | Android `:domain`을 Swift로 옮긴 것. 픽업 규칙(`PickupRules`)과 진행(`PickupCoordinator`), 안내 문구, 정차 금지 판단 |
| `WayKit` `WayData` | URLSession 서버 API, 동승자 상태 WebSocket, 지난 픽업 파일과 TMAP 장소를 24시간 뒤 빼는 규칙(`TmapRetention`), 휴대폰 위치로 남은 시간을 어림하는 `PhoneNavigator`, 데모용 가짜 서버와 모의 주행 |
| `WayKit` `WayCarScreens` | 차 화면 흐름(첫 화면 → 확인 → 출발 → 픽업 화면)과 다시 그리기 규칙. CarPlay 없이 테스트합니다 |
| `WayKit` `WayTmap` | TMAP REST 클라이언트(장소 검색, 주소 찾기, 차·도보 경로), 기기 하루 몫, 메모리 기억, TMAP 장소 검색(`TmapPlaceRepository`)과 남은 시간·길 어림(`TmapRouteEstimator`). 앱만 링크하고 App Clip은 링크하지 않습니다 |
| `WayKit` `WayTmapMap` | 픽업 준비 화면의 TMAP 지도(`TmapPickupMap`)와 언제 Apple 지도로 돌아갈지 기억하는 `TmapMapSession`. TMAP 지도 SDK를 넣었을 때만 SDK를 링크하고, 없으면 비어 있습니다. 앱만 링크합니다([TMAP 지도 SDK](#tmap-지도-sdk)) |
| `WayKit` `WayPassenger` · `WayPassengerUI` | 동승자 링크 읽기, 동승자 화면 상태와 실시간 연결, 곧 도착·도착 알림, APNs 등록, SwiftUI 동승자 화면. App Clip과 앱이 함께 씁니다 |
| `WayClip` | 동승자 App Clip([동승자 App Clip](#동승자-app-clip)) |
| `Way/CarPlay` | 위 화면 내용을 CarPlay 템플릿(목록·정보·알림)으로 보여 줍니다 |
| `Way/Phone` · `Way/Platform` | 연락처 고르기, 장소 검색(TMAP, 없으면 Apple 지도), 픽업 준비(TMAP 지도 SDK가 있으면 TMAP 지도, 없으면 Apple 지도에 TMAP 길 선), 위치·알림 권한, 문자 작성 화면, 한국어 음성 안내 |

## 실행 방법

Xcode 26.2 이상이 필요합니다. 휴대폰에서 동승자와 픽업 장소(목적지는 고르지 않아도 됩니다)를 골라 "준비한 픽업"으로 저장하면 CarPlay 첫 화면에 나옵니다(진행 중인 픽업이 있으면 그 아래). 출발 문자에 차 설명과 번호가 들어가므로, 데모 모드가 아니면 "내 차" 정보를 먼저 저장해야 픽업을 준비할 수 있습니다. 차에서는 고르고 출발만 누릅니다. 출발하면 서버에 픽업을 만든 뒤 고른 길 안내 앱(처음에는 Apple 지도, TMAP도 고를 수 있음)에 길안내를 넘깁니다. iOS는 앱이 문자를 대신 보낼 수 없어서, 출발 문자는 휴대폰 화면이 앞에 있으면 작성 화면을 띄우고 아니면(차 화면에서 출발했을 때) 알림을 띄워 운전자가 보내게 합니다. 도착 시간 변경과 곧 도착 소식은 동승자 화면이 실시간으로 받으므로 문자를 보내지 않습니다. 진행 중인 픽업은 휴대폰에서도 취소하거나 끝낼 수 있어서, CarPlay가 끊겨도 위치 추적을 멈출 수 있습니다.

```bash
open Way.xcodeproj
```

시뮬레이터에서 `Way` 스킴을 iPhone 17로 실행한 뒤, Simulator 메뉴 I/O > External Displays > CarPlay로 CarPlay 창을 엽니다.

- **CarPlay 권한(entitlement):** `com.apple.developer.carplay-driving-task`는 Apple 승인을 받아야 실제 기기 서명에 넣을 수 있습니다. 승인 전에 기기 빌드가 서명에서 막히지 않도록 `Config/Way.entitlements`는 시뮬레이터 빌드에만 붙습니다(`CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]`). 시뮬레이터 빌드에 이 권한이 들어가는 것까지는 확인했습니다. 다만 Apple 안내서는 시뮬레이터에서도 CarPlay를 지원하는 프로비저닝 프로파일이 필요하다고 해서, 승인 전에 CarPlay 창에 WAY가 나오는지는 아직 확인하지 못했습니다. 승인을 받으면 조건을 빼고 CarPlay 권한이 든 프로파일로 서명합니다.
- **서버 주소:** 기본값은 `Config/Way.xcconfig`의 임시 서버 `https://way.posktop.duckdns.org`입니다. 바꾸려면 git에 올라가지 않는 `Config/Local.xcconfig`에 `WAY_SERVER_URL = http:/$()/localhost:8080`처럼 적습니다(`//`는 xcconfig에서 주석이라 `/$()/`로 씁니다). 실행 인자 `-WAYServerURL <주소>`가 이보다 먼저입니다.
- **데모 모드:** 실행 인자 `-WAYDemoMode YES`(스킴의 Arguments에 꺼진 채로 들어 있습니다)나 `Local.xcconfig`의 `WAY_DEMO_MODE = YES`로 켭니다. 서버와 GPS 대신 앱 안 가짜 서버와 신촌 모의 주행을 쓰고, CarPlay 첫 화면에 데모 픽업과 지난 픽업 두 건이 나옵니다. 데모 모드에서는 지도 앱을 열지 않습니다.

## TMAP

키가 있으면 장소 검색, 픽업 위치 주소, 차 경로와 남은 시간을 TMAP에 먼저 묻습니다. 키가 없거나 TMAP이 답하지 못하면 전과 같이 Apple 지도, WAY 서버, 직선 어림을 씁니다. 픽업 준비 화면의 지도는 TMAP 지도 SDK를 넣고 빌드했을 때만 TMAP 지도이고([TMAP 지도 SDK](#tmap-지도-sdk)), 그 밖에는 전과 같이 Apple 지도(MapKit) 위에 TMAP 자료를 그립니다.

- **장소 검색과 주소:** 검색은 두 글자부터 합니다. 현재 위치를 알면 20km 안에서 가까운 순으로 8곳을 보여 줍니다(`searchtypCd=R`). 위치를 모르면 전국에서 정확도 순으로 찾습니다. 입력이 멈추고 0.3초 뒤에 묻습니다. 목록에는 도로명 주소를, 없으면 번지까지 적은 지번 주소를 보여 줍니다. 픽업 위치 이름은 건물 이름이 있으면 "<건물> 앞", 없으면 도로명과 건물 번호, 그것도 없으면 지번으로 씁니다. 그 점에 도로명 주소가 없어 TMAP이 30m 넘게 떨어진 도로명 주소를 찾아 주면(`mappingDistance`) 건물과 도로 이름은 쓰지 않고 지번으로 씁니다. TMAP이 답하지 못하면 Apple 지도(MKLocalSearch, CLGeocoder)로 찾습니다. 픽업 위치 이름은 지난 픽업 기록에 남길 이름을 얻으려고 Apple 지도에도 같이 묻습니다(아래 약관).
- **남은 시간과 길:** 픽업 준비 화면의 "지금 출발하면 약 N분", CarPlay 확인 화면의 도착 예정, 운전 중 남은 시간, 탑승 뒤 목적지 도착 예정이 모두 `TmapRouteEstimator`를 거칩니다. TMAP 자동차 경로를 3.5초까지 기다리고, 답이 없으면 서버 `GET /api/routes/car`를 8초까지 기다립니다. 그것도 안 되면 직선 어림(직선 거리의 1.3배, 초속 7m)을 씁니다. 운전 중에는 TMAP이 답하는 동안 2분마다 다시 묻고, 그 사이에는 다가간 만큼 줄여서 씁니다. TMAP이 답하지 못해 서버가 답하는 동안은 키가 없을 때처럼 60초마다 묻습니다.
- **픽업 지도의 선:** TMAP 자동차 경로를 받았을 때만 현재 위치에서 픽업 위치까지 파란 선을 그립니다. 서버 답과 직선 어림은 두 점뿐이라 선을 긋지 않고, 데모 모드의 모의 주행 길도 긋지 않습니다. 그래서 키가 없거나 데모 모드이면 지도는 전과 같습니다. TMAP 지도로 그릴 때도 같은 조건으로 같은 선을 긋습니다.
- **출처 표시:** 픽업 지도와 그 아래 줄에 TMAP 자료가 있을 때만 지도 오른쪽 아래에 적습니다. TMAP 길과 TMAP 장소나 픽업 위치 이름이 함께 있으면 "경로·장소 TMAP", 길만 있으면 "경로 TMAP", 장소나 이름만 있으면 "장소 TMAP"입니다. 키가 있어도 TMAP이 답하지 못해 Apple 지도와 서버 답을 쓰면 적지 않습니다. Apple 지도 표시는 왼쪽 아래에 그대로 있고, TMAP 지도로 그릴 때는 그 자리에 SDK가 그리는 TMAP 로고가 있습니다. 검색 목록에 TMAP 장소가 있으면 목록 아래에 "장소 TMAP"을 적습니다.
- **TMAP을 부르지 않는 곳:** 데모 모드와 동승자 App Clip입니다. App Clip은 `WayTmap`과 TMAP 지도 SDK를 링크하지 않고 키도 받지 않습니다. CarPlay는 지도 없이 글자 화면 그대로이고, 남은 시간만 위 순서로 받습니다.
- **TMAP이 답하지 못할 때:** 결과가 없을 때(204), 경로가 없을 때(400), 연결이 안 되거나 3.5초 넘게 걸릴 때, 서버 오류(5xx)일 때는 바로 다음 방법으로 넘어갑니다. 경로 합계가 무한대이거나 5,000km, 10일을 넘는 답도 읽지 못한 것으로 보고 넘어갑니다. 경로의 400은 오류 코드를 로그에 남깁니다. 그중 요청 형식 오류(1100, 1101, 1006, 1007, 9401)는 길 없음으로 기억하지 않습니다. 401이나 403을 받으면 앱을 다시 켤 때까지 TMAP을 부르지 않습니다. 429 `QUOTA_EXCEEDED`를 받으면 그 기능만 한국 시간 자정까지 쉬고, 429 `THROTTLED`면 2초 쉽니다. 쉬는 동안에도 다음 방법으로 답합니다.
- **아껴 쓰기:** 기기 한 대가 한국 날짜로 하루에 경로 300번(한꺼번에 30번), 장소 검색 2,000번, 주소 찾기 2,000번까지만 부릅니다. 같은 물음의 답은 메모리에만 잠깐 둡니다(경로 60초, 장소와 주소 10분, 200개까지). 경로는 차 위치를 약 50m, 픽업 위치를 약 5m 칸으로 묶어 같은 물음으로 봅니다. 그래서 핀을 옮기면 새로 묻습니다. 픽업 준비 화면, CarPlay 확인 화면, 탑승 뒤 목적지의 미리 보기는 경로 몫 30번 가운데 10번을 남겨 두고 씁니다. 핀을 여러 번 옮겨도 운전 중에 다시 묻는 몫은 남습니다. 로그에는 키와 좌표를 적지 않습니다.
- **약관:** TMAP 약관은 받은 데이터를 저장한 뒤 24시간 넘게 쓰지 못하게 합니다. TMAP 응답은 메모리에만 잠깐 기억합니다(경로 60초, 장소와 주소 10분). 기기와 서버에 남는 TMAP 자료는 아래와 같습니다.
  - 지난 픽업 기록(`pickup_history.json`): 픽업 위치 이름은 TMAP 이름 대신 Apple 지도 이름만 남깁니다. 키가 있으면 핀 이름을 TMAP과 Apple 지도(CLGeocoder)에 함께 묻고, 화면에는 TMAP 이름을, 기록에는 Apple 지도 이름을 씁니다. Apple 지도가 아직 답하지 않았거나 이름을 주지 못했으면 "지도에서 고른 위치"로 남깁니다. TMAP 검색으로 고른 장소(이름, 주소, 좌표)와 그 장소까지의 거리는 픽업을 마친 지 24시간이 지나면 기록을 읽을 때 빼고 파일도 고쳐 씁니다. 운전자가 고른 핀 좌표와 동승자, TMAP이 아닌 장소는 남습니다. 이 규칙 전에 쓴 파일도 그대로 읽고 같은 방법으로 뺍니다.
  - 준비한 픽업(UserDefaults): 저장한 때를 같이 둡니다. 같은 TMAP 장소를 그대로 둔 채 다시 저장하면 처음 저장한 때를 그대로 씁니다. 24시간이 지나면 TMAP 장소인 픽업 장소와 목적지를 쓰지 않고, 앱을 켤 때 지웁니다. 동승자, 핀 좌표, TMAP이 아닌 장소는 남아서 CarPlay 첫 화면에는 "휴대폰에서 고른 위치"로 나옵니다. 저장한 때가 없는 예전 값은 24시간이 지난 것으로 봅니다.
  - Way 서버: 픽업을 만들 때 장소 이름(`placeName`)과 픽업 위치 이름(`pickupTitle`, `pickupDetail`)을 보냅니다. 동승자 화면에 운전자와 같은 글자를 보여 주려고 TMAP 이름과 주소를 그대로 보냅니다. 서버가 24시간 안에 지우는지 확인해야 합니다.

  핀은 장소를 고르면 그 장소 좌표에 놓이고, 운전자가 지도를 눌러 옮깁니다. 핀을 옮기지 않았으면 기록과 준비한 픽업에 남는 핀 좌표가 TMAP 장소 좌표와 같습니다. TMAP 자료를 Apple 지도 위에 그려도 되는지도 약관에 적혀 있지 않아서, 지도에 출처를 적어 둡니다. 영리 목적으로 쓰려면 SK의 동의가 필요하고, 한 서비스에 프로젝트를 여러 개 만들면 안 됩니다. 스토어에 내기 전에 남겨 두는 핀 좌표, 서버로 보내는 TMAP 이름과 주소, Apple 지도 위 표시, 영리 목적 사용을 SK open API 1:1 문의로 확인해야 합니다.
- **키:** `Config/Secrets.example.xcconfig`를 같은 폴더에 `Secrets.xcconfig`로 복사하고 `TMAP_APP_KEY`를 채웁니다. 키는 커밋하지 않습니다. 장소, 주소, 경로, TMAP 링크가 모두 이 키 하나를 씁니다. 키는 Info.plist의 `TMAPAppKey`로 앱에 들어가서 앱 파일에서 꺼낼 수 있습니다.
- **길 안내 앱 고르기:** 휴대폰 화면의 "길 안내"에서 TMAP과 지도(Apple 지도)를 고릅니다. 처음에는 지도입니다. TMAP을 골랐고 TMAP이 깔려 있으면 CarPlay에서 출발할 때 TMAP 스킴을 차 화면에 엽니다. 없으면 Apple 지도로 엽니다.
- **링크 두 가지:** 공식 링크 `https://apis.openapi.sk.com/tmap/app/routes`는 앱 키가 필요하고 브라우저를 거쳐 열려서 휴대폰 화면에서만 씁니다. 키가 없거나 CarPlay에서는 `tmap://?rGoName=…&rGoX=<경도>&rGoY=<위도>`를 씁니다. 이 스킴은 공식 문서에 없고 블로그와 커뮤니티에 나오는 방식입니다. 주소는 WayKit의 `TmapLinks`가 만들고, Android 앱과 같은 글자를 만들도록 같은 예시로 시험합니다.
- **응답 본보기:** `WayKit/Tests/WayTmapTests/Fixtures/tmap`에 있습니다. 실제로 받은 것은 403 하나이고 나머지는 문서를 보고 만들었습니다. 파일마다 출처를 그 폴더의 README에 적었습니다.

iPhone과 CarPlay에서 `tmap://` 스킴이 TMAP 길안내를 여는지는 TMAP 앱이 있는 실제 기기가 있어야 해서 아직 확인하지 못했습니다. 실제 키로 TMAP REST를 불러 보지도 않았습니다. 특히 경로 요청 본문은 지금 문서대로 JSON으로 보내는데, 예전 예시는 form이었습니다. 실제 키로 확인한 뒤 바꿔야 하면 `TmapClient.routeBodyEncoding` 한 곳만 바꿉니다. 형식이 틀리면 TMAP이 400 1101 같은 코드를 주고, 그 코드가 로그(`tmap` 분류)에 남습니다. 장소 검색이 `searchtypCd=R`과 반경 20km로 내 둘레를 가까운 순으로 주는지, 주소 찾기의 `mappingDistance`가 m 단위인지도 실제 키로 확인해야 합니다. TMAP 경로의 회전 지점은 읽어 두지만 iPhone과 CarPlay 화면에는 아직 보여 주지 않습니다.

### TMAP 지도 SDK

픽업 준비 화면의 지도는 TMAP 지도 SDK(iOS VSM, 3.9에서 확인)를 넣고 빌드하면 TMAP 지도로 그립니다. SDK는 git에 올리지 않습니다. 받은 zip 안에 다시 배포해도 된다는 조건이 없고(`doc/readme.txt`는 온라인 안내서 링크뿐입니다), 그래서 개발자마다 직접 받아 넣습니다. SDK를 넣지 않은 빌드(GitHub Actions, SDK가 없는 개발자)는 전과 똑같이 빌드되고 Apple 지도를 씁니다.

1. TMAP API 사이트(tmapapi.tmapmobility.com)의 iOS SDK(VSM) 안내에서 `[iOS_VSM]TmapSDK_3.9.zip`을 내려받습니다.
2. 저장소 맨 위에서 설치 스크립트를 돌립니다.
   ```bash
   tools/tmap/install_map_sdk.sh ~/Downloads/'[iOS_VSM]TmapSDK_3.9.zip'
   ```
   zip에서 `배포(디바이스)/TMapSDK.framework`와 `개발(시뮬레이터)/TMapSDK.framework`를 묶어 `TMapSDK.xcframework`를 만들고, `VSMSDK.xcframework`를 복사해 git에 올라가지 않는 `WayKit/Vendor/TmapSDK`에 둡니다. 샘플과 문서는 꺼내지 않고 zip 안의 것은 아무것도 실행하지 않습니다. zip의 한글 폴더 이름은 UTF-8과 CP949를 모두 읽습니다.
3. Xcode를 열어 둔 채였다면 File > Packages > Reset Package Caches를 한 번 누릅니다. `WayKit/Package.swift`는 이 폴더가 있을 때만 SDK를 바이너리 타깃으로 붙이는데, SwiftPM이 Package.swift를 읽은 결과를 파일 내용만 보고 `~/Library/Caches/org.swift.swiftpm/manifests`에 기억하기 때문입니다. 새 DerivedData로 빌드해도 이 기억은 남습니다. 스크립트가 이 저장소의 `WayKit/Package.swift`로 기억한 결과는 지워 두므로 `xcodebuild`와 `swift`는 바로 새 상태를 봅니다. SDK가 있으면 `WAY_TMAP_MAP_SDK`를 정의해서, 같은 DerivedData에서도 `WayTmapMap`을 다시 컴파일합니다.
4. 빼려면 `tools/tmap/install_map_sdk.sh --remove`를 돌리고 3과 같이 합니다.

- **어디에 들어가나:** `Way` 앱만 `WayTmapMap`을 링크하고, 빌드하면 `Way.app/Frameworks`에 `TMapSDK.framework`와 `VSMSDK.framework`가 들어가 서명됩니다. 동승자 App Clip(`WayClip`)은 `WayPassenger`만 링크해서 SDK가 들어가지 않습니다. CarPlay 화면도 그대로입니다.
- **TMAP 지도를 쓰는 때:** SDK가 들어 있고, `TMAP_APP_KEY`가 비어 있지 않고, 데모 모드가 아닐 때만입니다. 지도에는 Apple 지도 때와 같이 "픽업 위치" 핀, TMAP 경로일 때만 파란 선, 누른 곳으로 핀 옮기기, 장소를 고르면 핀을 가운데 두고 남북·동서 400m를 보여 주는 카메라, 오른쪽 아래 출처 표시가 있습니다. TMAP 로고는 왼쪽 아래에 둡니다.
- **Apple 지도로 돌아가는 때:** SDK가 키 인증에 실패했다고 알리거나(`SKTMapApikeyFailed`), 키를 넣은 뒤 5초 안에 지도가 다 뜨지 않으면(`mapViewDidFinishLoadingMap`) 바로 Apple 지도로 바꿉니다. 한 번 실패하면 앱을 다시 켤 때까지 TMAP 지도를 다시 띄우지 않고, 로그(`tmap` 분류)에 까닭을 한 줄 남깁니다. 키는 로그에 적지 않습니다. 지도가 뜨기 전에 화면을 떠나면 실패로 보지 않습니다.
- **하루 몫:** TMAP 지도 표시는 하루 100,000건까지 무료입니다. 픽업 준비 화면에서 핀이 보일 때마다 지도를 새로 띄웁니다. 앱은 이 몫을 기기에서 세지 않고, 몫을 넘겨 인증이 실패하면 위와 같이 Apple 지도로 돌아갑니다.
- **Swift 버전:** SDK 3.9는 Xcode 27.1(Swift 6.4)로 만들어져 swiftinterface에 모듈 선택자(`TMapSDK::TMapShape`)를 씁니다. 이 저장소가 쓰는 Xcode 26.2(Swift 6.2)는 이 문법을 읽지 못해서, 설치 스크립트가 예전 컴파일러가 쓰던 점 표기(`TMapSDK.TMapShape`)로 바꿔 둡니다. 바이너리는 그대로입니다.
- **CI와 Intel 맥:** GitHub Actions(`macos-26-intel`)는 SDK 없이 빌드합니다. 시뮬레이터용 SDK에는 x86_64도 들어 있어 Intel 맥에서도 SDK를 넣고 시뮬레이터 빌드를 할 수 있습니다.

SDK를 넣은 빌드를 iPhone 17 시뮬레이터(iOS 26.2)에서 가짜 키(`test-key`)로 띄워, SDK가 SK 인증 서버(`apis.openapi.sk.com/tmap/auth/vector/ios`)에서 실패를 받고 픽업 준비 지도가 Apple 지도로 바뀌며, 다시 들어가도 인증을 다시 묻지 않는 것까지 확인했습니다. 실제 키가 없어 TMAP 지도가 다 뜬 모습(핀, 선, 카메라, 누르기)과 실제 기기 실행은 아직 보지 못했습니다.

### 키 없이 화면 확인

흉내 서버(`tools/tmap/stub_server.py`)로 실제 키 없이 TMAP 화면을 볼 수 있습니다. 흉내 서버는 표준 라이브러리만 쓰고, 요청한 두 좌표 사이에 직각으로 꺾이는 가짜 길을 만들어 줍니다.

1. 흉내 서버를 띄웁니다. `http://127.0.0.1:8790`에서 듣고, 요청마다 경로, 상태, 답 요약을 한 줄씩 적습니다. 키, 좌표, 검색어는 적지 않습니다.
   ```bash
   python3 tools/tmap/stub_server.py
   ```
2. git에 올라가지 않는 `Config/Local.xcconfig`에 아래 두 줄을 적습니다. `TMAP_BASE_URL`은 Debug 빌드만 읽고, Release 빌드는 늘 `https://apis.openapi.sk.com`을 씁니다. `Secrets.xcconfig`가 나중에 읽혀서, 거기 키가 있으면 그 키가 흉내 서버로 갑니다. Info.plist의 `NSAllowsLocalNetworking`이 로컬 http를 이미 허용해서 따로 바꿀 것은 없습니다.
   ```
   TMAP_APP_KEY = test-key
   TMAP_BASE_URL = http:/$()/localhost:8790
   ```
3. 데모 모드를 끈 채 `Way` 스킴을 iPhone 17 시뮬레이터에서 실행하고 위치를 허용합니다. Simulator 메뉴 Features > Location > Custom Location에 신촌 근처(위도 37.5572, 경도 126.9587)를 넣습니다.
4. 픽업 준비 > 장소에서 "신촌"을 찾습니다. 본보기 장소 세 곳과 목록 아래 "장소 TMAP"이 나옵니다. 다른 검색어는 현재 위치 둘레에 만든 장소가 가까운 순으로 나옵니다. 흉내 서버는 정확도 순(`searchtypCd=A`)으로 물으면 중심을 보지 않고 서울 시청 둘레의 장소를 줍니다.
5. 장소를 고르면 픽업 지도에 파란 선과 "경로·장소 TMAP"이 나오고, 아래 줄의 도착 시간도 흉내 서버 답으로 바뀝니다. 정차 금지 구역은 WAY 서버(`WAY_SERVER_URL`)에서 받습니다. 서버에 닿지 않으면 확인이 실패해서 선과 시간이 나오지 않습니다. 지도를 눌러 핀을 옮기면 흉내 서버가 네 번에 한 번꼴로 30m 넘게 떨어진 도로명 주소를 주고, 그때 아래 줄 이름은 "<동> <번지> 앞"이 됩니다.
6. 동승자와 내 차 정보를 넣고 준비한 픽업으로 저장한 뒤 CarPlay 창에서 고르면, 확인 화면의 도착 예정도 흉내 서버 답입니다.
7. TMAP이 실패할 때 모습은 `TMAP_APP_KEY`를 바꿔 다시 빌드하면 봅니다. `stub-invalid`는 403, `stub-quota`는 429 `QUOTA_EXCEEDED`, `stub-throttled`는 429 `THROTTLED`, `stub-slow`는 5초 늦은 답을 흉내 냅니다. 장소는 Apple 지도로, 시간은 WAY 서버나 직선 어림으로 넘어갑니다. 검색어에 "없는"이 들어가면 흉내 서버가 결과 없음(204)을 줍니다.
8. 흉내 서버는 지도 SDK의 인증과 지도를 흉내 내지 않습니다. SDK를 넣은 빌드에 가짜 키를 쓰면 SDK가 SK 인증 서버에 물어 실패를 받고, 픽업 준비 지도는 바로 Apple 지도로 바뀝니다.

## 동승자 App Clip

동승자는 아무것도 깔지 않습니다. 문자로 받은 링크를 iPhone에서 누르면 App Clip(`WayClip`)이 뜹니다.

- **화면:** 설치 없이 동승자 화면(지도, 남은 거리와 시간, 차량, 픽업 위치, 대기 타이머)이 뜹니다. 화면이 앞에 있을 때만 실시간 연결을 열고, 곧 도착이나 도착으로 바뀌는 순간 지역 알림을 띄웁니다. Info.plist의 `NSAppClipRequestEphemeralUserNotification` 덕분에 8시간 동안은 묻지 않고 알림을 받습니다. 열면 운전자 화면에 "링크 확인"이 뜨고(`POST /api/p/{token}/open`), 알림이나 앱 전환기로 다시 열면 주소 없이 뜨므로 마지막 링크를 12시간 기억합니다. 앱을 깔면 링크가 App Clip 대신 앱으로 오기 때문에 WAY 앱도 같은 화면을 시트로 엽니다(App Review 2.5.16). 화면과 서버 연결은 WayKit `WayPassenger`·`WayPassengerUI`에 있고 App Clip과 앱이 함께 씁니다.
- **백그라운드 알림(APNs):** App Clip은 열릴 때마다 APNs 기기 토큰을 받아 `POST /api/p/{token}/apns`로 서버에 등록합니다. 네트워크 문제로 실패하면 2초, 5초, 10초, 30초 간격으로 다시 보냅니다. 서버가 APNs로 보낸 알림은 App Clip이 뒤에 있거나 꺼져 있어도 뜨고, 누르면 기억해 둔 링크를 엽니다. 화면이 앞에 있을 때는 같은 소식의 지역 알림과 원격 알림(본문의 `kind`) 중 먼저 온 것 하나만 보여 줍니다. 개발 서명한 빌드와 시뮬레이터는 sandbox로, TestFlight, App Store, Ad Hoc 빌드는 운영 APNs로 등록합니다. App Clip이 서명 프로파일의 `aps-environment`를 읽어 알려 줍니다. WAY 앱은 아직 토큰을 등록하지 않습니다.
- **도메인:** App Clip과 앱이 여는 도메인은 `Config/Way.xcconfig`의 `WAY_LINK_DOMAIN`입니다. 이 도메인이 리다이렉트 없이 https로 연결 파일(`/.well-known/apple-app-site-association`)을 줘야 합니다. 도메인은 App Clip 권한과 App Store Connect에도 들어가서 바꾸면 새 빌드와 심사가 필요합니다.
- **동승자 화면 JSON 본보기:** `WayKit/Tests/WayPassengerTests/Fixtures`의 파일은 서버가 보내는 동승자 화면 상태와 같아야 합니다. 서버의 `PassengerViewFixtureTest`가 만든 파일이라, 서버 응답 모양이 바뀌면 그쪽에서 다시 만들어 이 폴더에 복사합니다.

시뮬레이터에서 해 보기:

1. `WayClip` 스킴의 Run > Arguments > Environment Variables에 꺼 둔 `_XCAppClipURL`을 켜고 값을 동승자 링크(`https://way.posktop.duckdns.org/p/<토큰>`)로 바꿔 iPhone 17에서 실행합니다. Xcode 없이 띄우려면:
   ```bash
   xcodebuild -project Way.xcodeproj -scheme WayClip -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath /tmp/way-clip build
   xcrun simctl install booted /tmp/way-clip/Build/Products/Debug-iphonesimulator/WayClip.app
   SIMCTL_CHILD__XCAppClipURL=https://way.posktop.duckdns.org/p/<토큰> xcrun simctl launch booted com.kscho.way.ios.Clip
   ```
   `simctl`은 이 값을 링크로 넘기지 않고 환경 변수로만 넘겨서, 디버그 빌드의 App Clip이 직접 읽습니다. 이렇게 설치한 App Clip은 8시간 알림을 받지 못해 알림 허용을 묻습니다.
2. Apple 실리콘 맥의 시뮬레이터도 실제 APNs 기기 토큰을 받아 서버에 등록합니다. 알림이 뜨는 모습은 서버가 보내는 것과 같은 본문을 `simctl push`로 넣어 봅니다. App Clip을 홈으로 내리거나 종료한 뒤에도 뜹니다:
   ```bash
   printf '%s' '{"aps":{"alert":{"title":"차량이 픽업 위치에 도착했어요","body":"1분 30초 안에 탑승해 주세요."},"sound":"default","thread-id":"way-pickup"},"kind":"ARRIVED"}' > /tmp/way-arrived.json
   xcrun simctl push booted com.kscho.way.ios.Clip /tmp/way-arrived.json
   ```

사람이 해야 하는 일:

1. **Apple Developer Program(유료) 팀:** 팀 ID와 `com.kscho.way.ios`, `com.kscho.way.ios.Clip` App ID, Associated Domains와 On Demand Install Capable 기능. App Clip App ID에는 Push Notifications도 켭니다. 무료 계정은 App Clip을 기기용으로 서명할 수 없습니다.
2. **팀이 생긴 뒤 Xcode에서:** 두 타깃에 팀을 고르고, `CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]` 조건을 기기 빌드에도 적용합니다(`Way`는 CarPlay 승인 전이면 CarPlay 키를 뺀 파일로). 그리고 `Way` 타깃 Build Phases에 "Embed App Clips"(WayClip.app)를 더합니다. `WayClip.entitlements`의 `aps-environment`는 `development`이고, TestFlight나 App Store로 내보낼 때 Xcode가 `production`으로 바꿉니다. 지금은 무료 계정으로도 `Way`를 기기에 빌드할 수 있게 App Clip을 앱에 넣지 않았고, 권한(entitlement)도 시뮬레이터 빌드에만 붙습니다.
3. **APNs 키:** Certificates, Identifiers & Profiles > Keys에서 Apple Push Notifications service(APNs)를 켠 키를 만들고 `.p8`을 내려받습니다(한 번만 받을 수 있습니다). 환경을 고르게 되어 있으면 Sandbox & Production을 고릅니다. 팀 ID, 키 ID와 함께 서버에 넣습니다.
4. **실제 기기:** iPhone(iOS 17 이상, 개발자 모드)에 개발 서명한 App Clip을 한 번 실행해 두고, 설정 > 개발자 > Local Experiences에 `https://way.posktop.duckdns.org/p/`를 등록한 뒤 실제 픽업 링크의 QR 코드로 엽니다. 메시지 앱의 App Clip 카드와 Safari 배너는 App Store에 낸 뒤에야 뜹니다.
5. **App Store Connect:** 앱 레코드(App Store 번호), TestFlight 업로드, App Clip 경험 등록.

## 테스트

```bash
(cd WayKit && swift test)
```

```bash
xcodebuild -project Way.xcodeproj -scheme Way -destination 'platform=iOS Simulator,name=iPhone 17' test
```

```bash
xcodebuild -project Way.xcodeproj -scheme WayClip -destination 'platform=iOS Simulator,name=iPhone 17' build
```

처음 것은 맥에서 WayKit만, 두 번째 것은 시뮬레이터에서 앱 테스트와 WayKit 테스트를 함께 돌리고, 세 번째 것은 App Clip을 빌드합니다. GitHub Actions(`.github/workflows/ios.yml`)는 `develop`·`main`으로 가는 PR과 두 브랜치에 push할 때 셋 다 돌립니다.

TMAP 시험(`WayTmapTests`, `WayTmapMapTests`)은 네트워크를 쓰지 않습니다. `WayTmapMapTests`는 어느 지도를 쓸지와 인증 실패, 5초 넘김, 제때 뜬 경우의 기억을 SDK 없이 시험합니다. 흉내 서버를 띄웠을 때만 도는 시험도 있습니다:

```bash
python3 tools/tmap/stub_server.py &
(cd WayKit && TMAP_STUB_URL=http://127.0.0.1:8790 swift test --filter TmapStubServerTests)
```

## 데이터

- 지도: TMAP 지도 SDK를 넣고 키가 있으면 픽업 준비 지도는 TMAP 지도, 그 밖에는 Apple 지도(MapKit). 어느 쪽이든 TMAP 차 경로를 받으면 선으로 그립니다
- 장소 검색과 주소: TMAP 키가 있으면 TMAP, 없거나 TMAP이 답하지 않으면 Apple 지도(MKLocalSearch, CLGeocoder)
- 남은 시간: TMAP 키가 있으면 TMAP, 다음은 서버 `GET /api/routes/car`, 마지막은 직선 어림
- 데모 모드의 시연 경로와 장소(`WayKit/Sources/WayData/Demo/FakeWorld.swift`)는 Android 앱의 시연 데이터와 같습니다.
