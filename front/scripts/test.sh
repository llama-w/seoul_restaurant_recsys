#!/bin/bash
# 로컬 테스트 (CI 없음): Core import 검사 → xcodegen → Core swift test → 앱 xcodebuild test
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-27.1.0.app/Contents/Developer}"
cd "$(dirname "$0")/.."

echo "== Core import 검사 (Foundation, Observation, CryptoKit만 허용. CryptoKit 은 카카오 로그인 PKCE 의 SHA-256)"
bad=$(grep -rhE '^[[:space:]]*(@[A-Za-z]+[[:space:]]+)?import[[:space:]]' Packages/TastileCore/Sources \
  | sed -E 's/^[[:space:]]*(@[A-Za-z]+[[:space:]]+)?import[[:space:]]+//' | awk '{print $1}' \
  | grep -vxE 'Foundation|Observation|CryptoKit' || true)
if [ -n "$bad" ]; then echo "허용되지 않은 import: $bad"; exit 1; fi

echo "== xcodegen generate"
xcodegen generate

echo "== Core swift test"
(cd Packages/TastileCore && swift test)

echo "== 시뮬레이터 부팅 (부팅 직후 앱 실행이 Busy로 거절되는 것을 피한다)"
xcrun simctl boot "${SIM_NAME:-iPhone 17 Pro}" 2>/dev/null || true
xcrun simctl bootstatus "${SIM_NAME:-iPhone 17 Pro}" >/dev/null 2>&1 || true

xcode=(-project Tastile.xcodeproj -scheme Tastile
  -destination "platform=iOS Simulator,name=${SIM_NAME:-iPhone 17 Pro},OS=${SIM_OS:-26.4}")

echo "== 앱 빌드"
xcodebuild build-for-testing "${xcode[@]}"

echo "== 위치 권한을 '허용 안 함'으로 정한다 (첫 실행의 권한 창이 앱을 비활성으로 만들면 지도 이동이 멈춰 테스트가 실패한다)"
# 앱이 설치되어 있어야 simctl privacy 가 듣는다
app=$(xcodebuild "${xcode[@]}" -showBuildSettings -json 2>/dev/null \
  | plutil -extract 0.buildSettings.CODESIGNING_FOLDER_PATH raw -o - -)
xcrun simctl install "${SIM_NAME:-iPhone 17 Pro}" "$app"
xcrun simctl privacy "${SIM_NAME:-iPhone 17 Pro}" revoke location com.llamaw.tastile

echo "== 앱 xcodebuild test"
xcodebuild test-without-building "${xcode[@]}"
