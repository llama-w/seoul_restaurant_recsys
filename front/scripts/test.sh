#!/bin/bash
# 로컬 테스트 (CI 없음): Core import 검사 → xcodegen → Core swift test → 앱 xcodebuild test
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-27.1.0.app/Contents/Developer}"
cd "$(dirname "$0")/.."

echo "== Core import 검사 (Foundation, Observation만 허용)"
bad=$(grep -rhE '^[[:space:]]*(@[A-Za-z]+[[:space:]]+)?import[[:space:]]' Packages/TastileCore/Sources \
  | sed -E 's/^[[:space:]]*(@[A-Za-z]+[[:space:]]+)?import[[:space:]]+//' | awk '{print $1}' \
  | grep -vxE 'Foundation|Observation' || true)
if [ -n "$bad" ]; then echo "허용되지 않은 import: $bad"; exit 1; fi

echo "== xcodegen generate"
xcodegen generate

echo "== Core swift test"
(cd Packages/TastileCore && swift test)

echo "== 앱 xcodebuild test"
xcodebuild test -project Tastile.xcodeproj -scheme Tastile \
  -destination "platform=iOS Simulator,name=${SIM_NAME:-iPhone 17 Pro},OS=${SIM_OS:-26.4}"
