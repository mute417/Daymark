#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

out="$PWD/build"
mkdir -p "$out/logs" "$out/test-results"
mode=${1:-all}
case "$mode" in all|build|test) ;; *) echo "Usage: bash Scripts/ci.sh [build|test|all]" >&2; exit 2 ;; esac

xcodebuild -version
xcodegen generate --spec project.yml
project=(-project Daymark.xcodeproj -scheme Daymark -derivedDataPath "$out/DerivedData")

if [[ -n "${DAYMARK_CUSTOM_BUNDLE:-}" ]]; then
    [[ "$DAYMARK_CUSTOM_BUNDLE" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || { echo "Invalid bundle ID"; exit 2; }
    project+=("DAYMARK_BUNDLE_ID=$DAYMARK_CUSTOM_BUNDLE")
fi
if [[ -n "${DAYMARK_CUSTOM_GROUP:-}" ]]; then
    [[ "$DAYMARK_CUSTOM_GROUP" =~ ^group\.[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*$ ]] || { echo "Invalid App Group"; exit 2; }
    project+=("DAYMARK_GROUP_ID=$DAYMARK_CUSTOM_GROUP")
fi

if [[ "$mode" != test ]]; then
    xcodebuild "${project[@]}" -configuration Release -destination 'generic/platform=iOS' \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

    app="$out/DerivedData/Build/Products/Release-iphoneos/Daymark.app"
    test -f "$app/Daymark"
    test -f "$app/PlugIns/DaymarkWidgetExtension.appex/DaymarkWidgetExtension"
    test -f "$app/PlugIns/DaymarkShareExtension.appex/DaymarkShareExtension"
    test "$(plutil -extract UILaunchStoryboardName raw "$app/Info.plist")" = "LaunchScreen"
    stage=$(mktemp -d "$out/package.XXXXXX")
    mkdir "$stage/Payload"
    ditto "$app" "$stage/Payload/Daymark.app"
    ditto -c -k --norsrc --keepParent "$stage/Payload" "$out/Daymark-unsigned.ipa"
    python3 Scripts/verify_ipa.py "$out/Daymark-unsigned.ipa" --app-only "$out/Daymark-app-only-unsigned.ipa" --signing-files "$out/signing" --sideloadly "$out/Daymark-Sideloadly.ipa"
    echo "Packaged $out/Daymark-unsigned.ipa"
fi
if [[ "$mode" == build ]]; then exit 0; fi

results=$(mktemp -d "$out/test-results/run.XXXXXX")
# Select real installed destinations compatible with the active Xcode. The
# simulator inventory can include runtimes belonging to a newer Xcode.
xcrun simctl list devices available --json > "$out/logs/simulators.json"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
python3 - "$sdk" "$out/logs/simulators.json" > "$out/logs/selected.tsv" <<'PY'
import json, os, re, sys

sdk = tuple(map(int, sys.argv[1].split(".")[:2]))
with open(sys.argv[2]) as stream:
    devices = json.load(stream)["devices"]

destinations = (
    [("iPhone", "iPhone Duo"), ("iPad", "iPad Pro 13-inch")]
    if sdk >= (27, 0) else
    [("iPhone", "iPhone 17 Pro Max"), ("iPad", "iPad mini"), ("iPhoneSE", "iPhone SE")]
)
requested = os.environ.get("DAYMARK_DESTINATION")
if requested:
    destinations = [pair for pair in destinations if pair[0] == requested]
    if not destinations:
        sys.exit(f"Unsupported destination {requested} on iOS SDK {sys.argv[1]}")
used = set()
for family, preferred in destinations:
    choices = []
    for runtime, models in devices.items():
        match = re.search(r"\.iOS-(\d+)-(\d+)", runtime)
        if not match:
            continue
        version = tuple(map(int, match.groups()))
        if not (17, 0) <= version <= sdk:
            continue
        for model in models:
            name = model["name"]
            if not model.get("isAvailable", True) or model["udid"] in used:
                continue
            if name.startswith(preferred) or name.startswith(family):
                choices.append((name.startswith(preferred), version, name, model["udid"]))
    if not choices:
        if family == "iPhoneSE" and not requested:
            print("iPhone SE is unavailable on this runner.", file=sys.stderr)
            continue
        sys.exit(f"No available {family} simulator for iOS 17 through {sys.argv[1]}")
    # Test a supported older runtime, when available, on the smallest phone.
    _, (major, minor), name, udid = (min if family == "iPhoneSE" else max)(choices)
    used.add(udid)
    print(family, udid, f"{name} (iOS {major}.{minor})", sep="\t")
PY

# Run the full scheme for both families, even if the first test run fails.
failed=0
while IFS=$'\t' read -r family udid description; do
    echo "Testing $description"
    bundle="$results/$family.xcresult"
    if ! xcodebuild "${project[@]}" -configuration Debug \
        -destination "platform=iOS Simulator,id=$udid" -destination-timeout 180 \
        -parallel-testing-enabled NO -collect-test-diagnostics never \
        -testLanguage en -testRegion US -resultBundlePath "$bundle" test </dev/null; then
        failed=1
    fi
    if [[ -d "$bundle" ]]; then
        attachments="$out/attachments/$(basename "$results")/$family"
        mkdir -p "$attachments"
        if xcrun xcresulttool export attachments --path "$bundle" --output-path "$attachments"; then
            python3 Scripts/screenshots.py "$attachments" "$out/screenshots"
        else
            echo "Open $family.xcresult in Xcode to view attachments."
        fi
    fi
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then xcrun simctl shutdown "$udid" || true; fi
done < "$out/logs/selected.tsv"
if [[ "$failed" != 0 ]]; then exit 1; fi
