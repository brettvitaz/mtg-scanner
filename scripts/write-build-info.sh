#!/bin/bash
# Xcode runs this at the start of each app build. It writes BuildInfo.plist into the app, and Settings shows it.
# Usage: write-build-info.sh <plist to write>
set -eu
output="$1"
app="$(cd "$(dirname "$0")/../apps/ios" && pwd)"

# Without git the app still builds, and Settings leaves the commit out.
commit="$(git -C "$app" rev-parse --short=7 HEAD 2>/dev/null || true)"
changes=false
# The optional lock could make a git command that runs during the build fail.
if [ -n "$(git --no-optional-locks -C "$app" status --porcelain -- . 2>/dev/null || true)" ]; then changes=true; fi

mkdir -p "$(dirname "$output")"
cat > "$output" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>commit</key>
	<string>$commit</string>
	<key>date</key>
	<date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
	<key>hasUncommittedChanges</key>
	<$changes/>
</dict>
</plist>
PLIST
