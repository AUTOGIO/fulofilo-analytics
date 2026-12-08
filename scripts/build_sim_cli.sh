#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE}")/.." && pwd)"
cd "${REPO_ROOT}/macos/SimEngine"

echo "🔨 Building fulofilo-sim in Release mode..."
swift build -c release --arch arm64

BIN_SOURCE="${REPO_ROOT}/macos/SimEngine/.build/arm64-apple-macosx/release/fulofilo-sim"
if [ ! -f "${BIN_SOURCE}" ]; then
    # Fallback to default build dir if arch flag path differs
    BIN_SOURCE="${REPO_ROOT}/macos/SimEngine/.build/release/fulofilo-sim"
fi

cp "${BIN_SOURCE}" "${REPO_ROOT}/bin/fulofilo-sim"
chmod +x "${REPO_ROOT}/bin/fulofilo-sim"
echo "✅ Binary deployed to ${REPO_ROOT}/bin/fulofilo-sim"
