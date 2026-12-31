#!/usr/bin/env bash
# Runs every iOS test on both supported iOS versions: one build, then all parts at the same time.
set -euo pipefail
cd "$(dirname "$0")/.."

versions=(18.6 26.5)
# At most two simulators for each version, one for each interface test part below. Three are no faster, and with
# four the Mac is so busy that tests fail. With one, it runs both parts, which takes longer.
# Only simulators that already exist are used; none are created or erased.
per_version=${IOS_TEST_ALL_SIMULATORS:-2}
if [[ $per_version != 1 && $per_version != 2 ]]; then
  echo "IOS_TEST_ALL_SIMULATORS must be 1 or 2"
  exit 1
fi
ui=MTGScannerUITests
second=("$ui/CaptureControlsTests" "$ui/ConfidenceFilterTests" "$ui/PriceFilterNavigationTests")
# The first part is everything the second leaves out, so that a new test class always runs.
parts=("${second[*]/#/-skip-testing:}" "${second[*]/#/-only-testing:}")
# The package tests in groups of about the same length. The first is again everything the others leave out.
kit_tests=MTGScannerKitTests
photos=("$kit_tests/BinderPageCropTests" "$kit_tests/MixedLayoutCropTests $kit_tests/FaceDownCardCropTests"
  "$kit_tests/TablePhotoCropTests $kit_tests/SplitCardCropTests")

derived=tmp/ios-all-derived
out=tmp/ios-all-tests
rm -rf "$out"
mkdir -p "$out"
SECONDS=0

build() {
  xcodebuild build-for-testing -workspace apps/ios/MTGScanner.xcworkspace -scheme "$1" \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$derived" \
    ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO >"$out/build-$1.log" 2>&1 || {
    grep -E 'error:|BUILD' "$out/build-$1.log"
    exit 1
  }
}

run() { # <label> <xctestrun> <simulator> [test filters]
  local label=$1 products=$2 id=$3
  shift 3
  # Xcode's own parallel testing starts several copies of a simulator, which overloads the Mac here.
  xcodebuild test-without-building -xctestrun "$products" -destination "platform=iOS Simulator,id=$id" \
    -parallel-testing-enabled NO \
    -resultBundlePath "$out/$label.xcresult" "$@" >"$out/$label.log" 2>&1
}

booted=()
# Leave simulators that were already running alone.
trap 'for id in ${booted[@]+"${booted[@]}"}; do xcrun simctl shutdown "$id" || true; done' EXIT
ids=()      # every simulator used
first=()    # the first and the second one for each version; the second can be empty
other=()
for version in "${versions[@]}"; do
  found=$(python3 scripts/ios_test_simulators.py "$version" "$per_version")
  echo "iOS $version: $(cut -d' ' -f2- <<<"$found" | paste -sd, - | sed 's/,/, /')"
  first+=("$(sed -n '1s/ .*//p' <<<"$found")")
  other+=("$(sed -n '2s/ .*//p' <<<"$found")")
done
for id in "${first[@]}" "${other[@]}"; do
  [[ -n $id ]] || continue
  ids+=("$id")
  if xcrun simctl boot "$id" 2>/dev/null; then booted+=("$id"); fi
done

echo "Building..."
rm -f "$derived"/Build/Products/*.xctestrun
build MTGScannerKitTests
build MTGScanner
echo "Built at ${SECONDS}s"
kit=$(ls "$derived"/Build/Products/MTGScannerKitTests_*.xctestrun)
app=$(ls "$derived"/Build/Products/MTGScanner_*.xctestrun)
for id in "${ids[@]}"; do xcrun simctl bootstatus "$id" -b >/dev/null; done
echo "Simulators ready at ${SECONDS}s"

pids=()
labels=()
start() { # same arguments as run
  run "$@" &
  pids+=($!)
  labels+=("$1")
}
for v in "${!versions[@]}"; do
  version=${versions[v]}
  # shellcheck disable=SC2046,SC2086 # lists of arguments
  start "kit-$version" "$kit" "${first[v]}" $(printf -- '-skip-testing:%s ' ${photos[*]})
  for group in "${!photos[@]}"; do
    # shellcheck disable=SC2046,SC2086
    start "photos$((group + 1))-$version" "$kit" "${other[v]:-${first[v]}}" \
      $(printf -- '-only-testing:%s ' ${photos[group]})
  done
  if [[ -n ${other[v]} ]]; then
    # shellcheck disable=SC2086 # each part is a list of arguments
    start "app1-$version" "$app" "${first[v]}" ${parts[0]}
    # shellcheck disable=SC2086
    start "app2-$version" "$app" "${other[v]}" ${parts[1]}
  else
    start "app-$version" "$app" "${first[v]}"
  fi
done

failed=0
for i in "${!pids[@]}"; do
  wait "${pids[i]}" || { echo "FAILED: ${labels[i]} (see $out/${labels[i]}.log)"; failed=1; }
done
python3 scripts/ios_test_totals.py "$out" "${versions[@]}" || failed=1
echo "Finished in ${SECONDS}s"
exit "$failed"
