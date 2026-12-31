#!/usr/bin/env bash
# Runs a test command with the card model on the Mac's own chips; see scripts/card-model-server/main.swift.
# Usage: with-card-model.sh <command> [arguments]
set -euo pipefail
repository="$(cd "$(dirname "$0")/.." && pwd)"
detector="$repository/apps/ios/MTGScannerKit/Sources/MTGScannerKit/Features/CardDetection/Detection/YOLOCardDetector.swift"
source="$repository/scripts/card-model-server/main.swift"
model="$repository/apps/ios/MTGScanner/Support/MTGCardDetector.mlpackage"
server="$repository/tmp/card-model-server"

mkdir -p "$repository/tmp"
if [[ ! -x $server || $detector -nt $server || $source -nt $server ]]; then
  xcrun --sdk macosx swiftc -O -swift-version 5 "$detector" "$source" -o "$server"
fi

# A socket path can't be longer than 103 characters, so it can't be in the repository.
folder="$(mktemp -d /tmp/card-model.XXXXXX)"
"$server" "$model" "$folder/socket" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$folder"' EXIT
until [[ -S $folder/socket ]]; do
  kill -0 "$pid" 2>/dev/null || { echo "The card model server did not start"; exit 1; }
  sleep 0.1
done

# xcodebuild passes variables with this prefix on to the tests, without the prefix.
TEST_RUNNER_CARD_MODEL_SOCKET="$folder/socket" "$@"
