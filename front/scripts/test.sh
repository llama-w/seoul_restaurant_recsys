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

echo "== 앱 xcodebuild test"
xcodebuild test -project Tastile.xcodeproj -scheme Tastile \
  -destination "platform=iOS Simulator,name=${SIM_NAME:-iPhone 17 Pro},OS=${SIM_OS:-26.4}"
