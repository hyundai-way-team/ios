#!/bin/bash
# TMAP 지도 SDK(iOS VSM) zip 에서 앱이 쓰는 두 framework 를 꺼내 WayKit/Vendor/TmapSDK 에 놓습니다.
#
#     tools/tmap/install_map_sdk.sh <내려받은 [iOS_VSM]TmapSDK_3.9.zip 경로>
#     tools/tmap/install_map_sdk.sh --remove
#
# - 배포(디바이스)/TMapSDK.framework 와 개발(시뮬레이터)/TMapSDK.framework 를 묶어 TMapSDK.xcframework 를 만듭니다.
# - 배포(디바이스)/VSMSDK.xcframework 는 그대로 복사합니다.
# - 샘플, 문서, 그 밖의 파일은 꺼내지 않고 zip 안의 것은 아무것도 실행하지 않습니다.
# - WayKit/Vendor 는 git 에 올라가지 않습니다. SDK 는 다시 배포하지 않으므로 커밋하지 않습니다.
#
# --remove 는 WayKit/Vendor/TmapSDK 를 지워 SDK 없는 빌드로 돌아갑니다.
#
# WayKit/Package.swift 는 이 폴더가 있는지 보고 SDK 를 붙이는데, SwiftPM 은 Package.swift 를 읽은 결과를
# 파일 내용만 보고 ~/Library/Caches/org.swift.swiftpm/manifests 에 기억합니다. 그래서 설치하거나 지울 때
# 이 저장소의 WayKit/Package.swift 로 기억한 결과만 지웁니다. Xcode 를 열어 둔 채였다면
# File > Packages > Reset Package Caches 를 한 번 누릅니다.
set -euo pipefail

usage() {
  echo "사용법: $0 <[iOS_VSM]TmapSDK_3.9.zip 경로>" >&2
  echo "       $0 --remove" >&2
  exit 64
}

repo=$(cd "$(dirname "$0")/../.." && pwd)
dest="$repo/WayKit/Vendor/TmapSDK"

forget_manifest() {
  local db="$HOME/Library/Caches/org.swift.swiftpm/manifests/manifest.db"
  if [ ! -f "$db" ] || ! command -v sqlite3 >/dev/null; then
    return 0
  fi
  # Xcode 는 /private/tmp 같은 경로를 /tmp 로 적으므로 /private 를 뗀 경로도 봅니다
  local real where="0" path
  real="$(cd "$repo/WayKit" && pwd -P)/Package.swift"
  for path in "$repo/WayKit/Package.swift" "$real" "${real#/private}"; do
    path=$(printf '%s' "\"$path\"" | sed "s/'/''/g")
    where="$where OR instr(CAST(value AS TEXT), '$path') > 0"
  done
  if ! sqlite3 "$db" "DELETE FROM MANIFEST_CACHE WHERE $where;" 2>/dev/null; then
    echo "SwiftPM 이 기억한 WayKit/Package.swift 결과를 지우지 못했습니다. Xcode 에서 File > Packages > Reset Package Caches 를 눌러 주세요." >&2
  fi
}

[ $# -eq 1 ] || usage
if [ "$1" = "--remove" ]; then
  rm -rf "$dest"
  rmdir "$repo/WayKit/Vendor" 2>/dev/null || true
  forget_manifest
  echo "TMAP 지도 SDK 를 지웠습니다. 픽업 준비 지도는 Apple 지도로 그립니다."
  echo "Xcode 를 열어 두었다면 File > Packages > Reset Package Caches 를 한 번 눌러 주세요."
  exit 0
fi
zip_path=$1
if [ ! -f "$zip_path" ]; then
  echo "zip 파일이 없습니다: $zip_path" >&2
  exit 66
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/way-tmap-sdk.XXXXXX")
trap 'rm -rf "$work"' EXIT

# zip 안 한글 폴더 이름은 UTF-8 이나 CP949 로 들어 있고 UTF-8 표시(0x800)가 없는 일이 많습니다.
# 둘 다 읽고 NFC 로 맞춰 비교합니다. 필요한 세 폴더 밖의 항목, 절대 경로, '..', 링크는 받지 않습니다.
python3 -I - "$zip_path" "$work/x" <<'PY'
import os
import re
import stat
import sys
import unicodedata
import zipfile

zip_path, out = sys.argv[1], sys.argv[2]
DEVICE = unicodedata.normalize("NFC", "배포(디바이스)")
SIMULATOR = unicodedata.normalize("NFC", "개발(시뮬레이터)")
WANTED = {
    (DEVICE, "TMapSDK.framework"): "device",
    (DEVICE, "VSMSDK.xcframework"): "device",
    (SIMULATOR, "TMapSDK.framework"): "simulator",
}
LIMIT = 512 * 1024 * 1024


def decoded(info):
    if info.flag_bits & 0x800:
        name = info.filename
    else:
        raw = info.filename.encode("cp437")
        try:
            name = raw.decode("utf-8")
        except UnicodeDecodeError:
            name = raw.decode("cp949")
    return unicodedata.normalize("NFC", name.replace("\\", "/"))


def fail(message):
    print(message, file=sys.stderr)
    sys.exit(65)


picked = []
roots = set()
total = 0
with zipfile.ZipFile(zip_path) as archive:
    for info in archive.infolist():
        parts = [part for part in decoded(info).split("/") if part]
        if not parts or "__MACOSX" in parts or any(part.startswith("._") for part in parts):
            continue
        for index in range(len(parts) - 1):
            folder = WANTED.get((parts[index], parts[index + 1]))
            if folder is None:
                continue
            rest = parts[index + 1:]
            if any(part in (".", "..") for part in rest):
                fail(f"zip 안 경로가 이상합니다: {'/'.join(parts)}")
            if stat.S_ISLNK(info.external_attr >> 16):
                fail(f"zip 안에 링크가 있어 멈춥니다: {'/'.join(parts)}")
            roots.add(tuple(parts[:index]))
            picked.append((info, os.path.join(out, folder, *rest)))
            total += info.file_size
            break
    if len(roots) != 1:
        fail("zip 에서 배포(디바이스)·개발(시뮬레이터) 폴더를 한 벌만 찾지 못했습니다. TMAP 에서 받은 iOS VSM SDK zip 인지 확인해 주세요.")
    if total > LIMIT:
        fail("꺼낼 파일이 512MB 를 넘어 멈춥니다.")
    for info, target in picked:
        if info.is_dir():
            os.makedirs(target, exist_ok=True)
            continue
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with archive.open(info) as source, open(target, "wb") as sink:
            while chunk := source.read(1 << 20):
                sink.write(chunk)
        mode = (info.external_attr >> 16) & 0o777
        os.chmod(target, 0o755 if mode & 0o111 else 0o644)

for path in ("device/TMapSDK.framework/TMapSDK", "simulator/TMapSDK.framework/TMapSDK", "device/VSMSDK.xcframework/Info.plist"):
    if not os.path.isfile(os.path.join(out, path)):
        fail(f"zip 에 {path} 가 없습니다.")

# SDK 3.9 는 Swift 6.4(Xcode 27.1)로 만들어져 swiftinterface 에 모듈 선택자(TMapSDK::TMapShape)가 있습니다.
# Swift 6.2(Xcode 26.2)는 이 문법을 읽지 못하므로 예전 컴파일러가 쓰던 점 표기(TMapSDK.TMapShape)로 바꿉니다.
# 중첩 형식 앞의 선택자(HttpRequest.TMapSDK::HttpRequestType)는 지웁니다. 바이너리와 ABI 는 그대로입니다.

for folder in ("device", "simulator"):
    modules = os.path.join(out, folder, "TMapSDK.framework", "Modules", "TMapSDK.swiftmodule")
    for name in sorted(os.listdir(modules)):
        if not name.endswith(".swiftinterface"):
            continue
        path = os.path.join(modules, name)
        with open(path, encoding="utf-8") as source:
            text = source.read()
        text = re.sub(r"\.[A-Za-z_][A-Za-z0-9_]*::", ".", text)
        text = re.sub(r"\b([A-Za-z_][A-Za-z0-9_]*)::", r"\1.", text)
        with open(path, "w", encoding="utf-8") as sink:
            sink.write(text)
PY

mkdir -p "$work/out"
xcodebuild -create-xcframework \
  -framework "$work/x/device/TMapSDK.framework" \
  -framework "$work/x/simulator/TMapSDK.framework" \
  -output "$work/out/TMapSDK.xcframework" >/dev/null
cp -R "$work/x/device/VSMSDK.xcframework" "$work/out/VSMSDK.xcframework"

rm -rf "$dest"
mkdir -p "$(dirname "$dest")"
mv "$work/out" "$dest"
forget_manifest

echo "TMAP 지도 SDK 를 $dest 에 놓았습니다."
for framework in "$dest"/*.xcframework; do
  echo "  $(basename "$framework"): $(/usr/libexec/PlistBuddy -c 'Print :AvailableLibraries' "$framework/Info.plist" | awk '/LibraryIdentifier/ {print $3}' | tr '\n' ' ')"
done
echo "Xcode 를 열어 두었다면 File > Packages > Reset Package Caches 를 한 번 눌러 주세요."
