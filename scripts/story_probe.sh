#!/bin/bash
# Temporary (branch claude/year-story-look2, never merged): the year's story on several devices.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p look
udid() { xcrun simctl list devices available -j | python3 -c '
import json, re, sys
f = [(tuple(map(int, re.search(r"iOS-(\d+)-(\d+)", r).groups())), d["udid"]) for r, ds in json.load(sys.stdin)["devices"].items() if "iOS-" in r for d in ds if re.match(sys.argv[1], d["name"])]
print(max(f)[1] if f else "")' "$1"; }
BIG=$(udid '^iPhone \d+ Pro Max$'); PAD=$(udid '^iPad Pro 13')
SMALL=""
for runtime in $(xcrun simctl list runtimes -j | python3 -c 'import json,sys; print(*[r["identifier"] for r in json.load(sys.stdin)["runtimes"] if "iOS" in r["identifier"] and r["isAvailable"]][::-1])'); do
  for kind in "iPhone SE (3rd generation)" "iPhone 13 mini" "iPhone 17e" "iPhone 16e"; do
    [ -z "$SMALL" ] && SMALL=$(xcrun simctl create "Small" "$kind" "$runtime" 2>/dev/null) && echo "small: $kind $runtime" | tee look/small.txt
  done
done
boot() { xcrun simctl boot "$1" 2>/dev/null; xcrun simctl bootstatus "$1" -b >/dev/null; xcrun simctl status_bar "$1" override --time 9:41 --batteryState charged --batteryLevel 100; }
(cd ios && xcodebuild build-for-testing -project Platina.xcodeproj -scheme Platina -destination "platform=iOS Simulator,id=$SMALL" -derivedDataPath build CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|warning: .*Story|TEST BUILD" | sort -u | tee ../look/build.txt)
grep -q "BUILD SUCCEEDED" look/build.txt || exit 1
# name, device, language, locale, screens
shoot() {
  local out="look/$1"; mkdir -p "$out"; rm -rf /tmp/r.xcresult /tmp/x
  TEST_RUNNER_SCREENSHOT_LANGUAGE="$3" TEST_RUNNER_SCREENSHOT_LOCALE="$4" TEST_RUNNER_SCREENSHOT_SCREENS="$5" \
  xcodebuild test-without-building -project ios/Platina.xcodeproj -scheme Platina -destination "platform=iOS Simulator,id=$2" -derivedDataPath ios/build -only-testing:PlatinaUITests/ScreenshotCaptureTests -parallel-testing-enabled NO -resultBundlePath /tmp/r.xcresult CODE_SIGNING_ALLOWED=NO 2>&1 | grep -aE "Test [Cc]ase .* (passed|failed)|error:" | tee -a look/log.txt
  xcrun xcresulttool export attachments --path /tmp/r.xcresult --output-path /tmp/x >/dev/null
  python3 - "$out" <<'PY'
import json, os, re, shutil, sys
def walk(n):
    if isinstance(n, dict):
        for a in n.get("attachments") or []:
            m = re.match(r"^\d\d-([A-Za-z]+-\d)", a.get("suggestedHumanReadableName") or "")
            if m: shutil.copy(f"/tmp/x/{a['exportedFileName']}", f"{sys.argv[1]}/{m[1]}.png")
        for v in n.values(): walk(v)
    elif isinstance(n, list):
        for v in n: walk(v)
walk(json.load(open("/tmp/x/manifest.json")))
PY
  for f in "$out"/*.png; do sips -s format jpeg --resampleHeight 1100 "$f" --out "${f%.png}.jpg" >/dev/null; rm "$f"; done
}
hold() {
  (while true; do xcrun simctl io "$BIG" screenshot --type=jpeg "look/hold/$(python3 -c 'import time; print(int(time.time()*10))').jpg" >/dev/null 2>&1; sleep 0.4; done) & local s=$!
  xcodebuild test-without-building -project ios/Platina.xcodeproj -scheme Platina -destination "platform=iOS Simulator,id=$BIG" -derivedDataPath ios/build -only-testing:PlatinaUITests/StoryHoldTests -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO 2>&1 | grep -aE "PROBE|Test [Cc]ase|error:|TEST" | tee -a look/log.txt
  kill $s
  for f in look/hold/*.jpg; do sips --resampleHeight 600 "$f" >/dev/null; done
}
mkdir -p look/hold
case "$1" in
  1) shoot big-ru "$BIG" ru ru_RU yearLong,yearSmall; hold ;;
  2) boot "$SMALL"; shoot small-ru "$SMALL" ru ru_RU yearTwo,yearLong,yearMany
     xcrun simctl ui "$SMALL" content_size accessibility-extra-large
     shoot small-text-en "$SMALL" en en_US yearLong ;;
  3) boot "$PAD"; shoot pad-ru "$PAD" ru ru_RU yearTwo
     xcrun simctl ui "$BIG" content_size accessibility-extra-large
     shoot text-ru "$BIG" ru ru_RU yearTwo,yearLong ;;
esac
