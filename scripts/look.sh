#!/bin/bash
# Pictures and accessibility facts for the UX audit (2026-12-24): the audit's branch only.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/screenshots/raw"
RESULTS="$PWD/ios/build/look"
mkdir -p "$OUT" "$RESULTS"

pick() {
  xcrun simctl list devices available -j | python3 -c '
import json, re, sys
pattern = re.compile(sys.argv[1]); found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    m = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if not m: continue
    for d in devices:
        if pattern.match(d["name"]): found.append(((int(m.group(1)), int(m.group(2))), d["name"], d["udid"]))
if found:
    found.sort(reverse=True); print(found[0][2] + "|" + found[0][1])
' "$1"
}

xcrun simctl list devices available | grep -E "iPhone|iPad" | sort -u > "$OUT/devices.txt"
PHONE=$(pick '^iPhone \d+$'); SMALL=$(pick '^iPhone (SE.*|\d+e)$'); PAD=$(pick '^iPad Pro 13-inch'); 
echo "phone=$PHONE small=$SMALL pad=$PAD" > "$OUT/devices-pad.txt"

# The audit's launches outside the demo must not count as people.
plutil -replace PostHogAPIKey -string "" ios/Platina/Info.plist
DD=ios/build/screenshots
xcodebuild build-for-testing -project ios/Platina.xcodeproj -scheme Platina \
  -destination "platform=iOS Simulator,id=${PHONE%%|*}" -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO > "$RESULTS/build.log" 2>&1
code=$?
grep -E "error:|BUILD" "$RESULTS/build.log" | sort -u | head -30
[[ $code == 0 ]] || { grep -E "error:" "$RESULTS/build.log" | sort -u > "$OUT/build-errors.txt"; exit 1; }

# run <dest> <udid> <appearance> <language> <screens> <text size> <trees> <tests…>
run() {
  local dest="$1" udid="$2" appearance="$3" language="$4" screens="$5" size="$6" trees="$7"; shift 7
  [[ -z "${LOOK_ONLY:-}" || "$LOOK_ONLY" == "$dest" ]] || return 0
  local locale=ru_RU; [[ "$language" == en ]] && locale=en_US
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3 2>/dev/null || true
  xcrun simctl ui "$udid" appearance "$appearance" 2>/dev/null || true
  local result="$RESULTS/$dest.xcresult"; rm -rf "$result"; mkdir -p "$(dirname "$result")"
  local only=(); for t in "$@"; do only+=("-only-testing:PlatinaUITests/LookTests/$t"); done
  echo "▶ $dest $(date +%T)"
  TEST_RUNNER_SCREENSHOT_LANGUAGE="$language" TEST_RUNNER_SCREENSHOT_LOCALE="$locale" \
  TEST_RUNNER_SCREENSHOT_SCREENS="$screens" TEST_RUNNER_LOOK_TEXT_SIZE="$size" TEST_RUNNER_LOOK_TREES="$trees" \
  xcodebuild test-without-building -project ios/Platina.xcodeproj -scheme Platina \
    -destination "platform=iOS Simulator,id=$udid" "${only[@]}" -parallel-testing-enabled NO \
    -derivedDataPath "$DD" -resultBundlePath "$result" CODE_SIGNING_ALLOWED=NO 2>&1 \
    | grep -aE "Test [Cc]ase .* (passed|failed)|LOOK|error:" | head -60 | tee -a "$OUT/log-$dest.txt"
  mkdir -p "$OUT/$dest"
  local tmp; tmp=$(mktemp -d)
  xcrun xcresulttool export attachments --path "$result" --output-path "$tmp" >/dev/null 2>&1
  python3 - "$tmp" "$OUT/$dest" <<'PY'
import json, os, re, shutil, sys
src, dest = sys.argv[1:3]; n = 0
def walk(x):
    global n
    if isinstance(x, dict):
        for a in x.get("attachments") or []:
            f, h = a.get("exportedFileName"), a.get("suggestedHumanReadableName") or ""
            m = re.match(r"^([a-z]\d*-[A-Za-z0-9-]+?)_\d+_[0-9A-F-]{36}", h) or re.match(r"^([a-z]\d*-[A-Za-z0-9-]+)", h)
            if f and m and os.path.exists(os.path.join(src, f)):
                shutil.copy(os.path.join(src, f), os.path.join(dest, m.group(1) + os.path.splitext(f)[1])); n += 1
        for v in x.values(): walk(v)
    elif isinstance(x, list):
        for v in x: walk(v)
p = os.path.join(src, "manifest.json")
if os.path.exists(p): walk(json.load(open(p)))
print("  exported", n)
PY
}

P=${PHONE%%|*}
TOUR="testFirstLaunch testTourPath testTourGames testTourGame testTourTrophy testTourProfile testTourSession"
run phone-ru-light "$P" light ru "" "" 1 testScreens $TOUR
run phone-ru-dark "$P" dark ru "" "" 0 testScreens testTourPath testTourGame testTourProfile testFirstLaunch
run phone-en-light "$P" light en "" "" 0 testScreens testTourPath testTourGames testFirstLaunch
run phone-en-dark "$P" dark en "path,library,game,profile,pro,plati,session" "" 0 testScreens
run audit-light "$P" light ru "" "" 0 testAudit
run audit-dark "$P" dark ru "path,library,game,profile,pro,plati" "" 0 testAudit
run phone-ru-large "$P" light ru "path,library,game,chapter,plati,session,profile,pro" UICTContentSizeCategoryAccessibilityL 0 testScreens
run phone-ru-xxxl "$P" light ru "path,library,game,pro" UICTContentSizeCategoryXXXL 0 testScreens
xcrun simctl shutdown "$P" 2>/dev/null || true
if [[ -n "$SMALL" ]]; then run small-ru-light "${SMALL%%|*}" light ru "path,library,game,pro,profile" "" 0 testScreens; xcrun simctl shutdown "${SMALL%%|*}" || true; fi
if [[ -n "$PAD" ]]; then run pad-ru-light "${PAD%%|*}" light ru "path,library,game,plati,profile" "" 0 testScreens; fi
find "$OUT" -name '*.png' | wc -l
