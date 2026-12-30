#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

out="$PWD/build"
mkdir -p "$out/logs" "$out/test-results"
mode=${1:-all}
case "$mode" in all|build|test) ;; *) echo "Usage: bash Scripts/ci.sh [build|test|all]" >&2; exit 2 ;; esac

xcodebuild -version
xcodegen version
xcodegen generate --spec project.yml
project=(-project Daymark.xcodeproj -scheme Daymark -derivedDataPath "$out/DerivedData")

if [[ "$mode" != test ]]; then
    xcodebuild "${project[@]}" -configuration Release -destination 'generic/platform=iOS' \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build

    app="$out/DerivedData/Build/Products/Release-iphoneos/Daymark.app"
    test -f "$app/Daymark"
    test -f "$app/PlugIns/DaymarkWidgetExtension.appex/DaymarkWidgetExtension"
    test "$(plutil -extract UILaunchStoryboardName raw "$app/Info.plist")" = "LaunchScreen"
    stage=$(mktemp -d "$out/package.XXXXXX")
    mkdir "$stage/Payload"
    ditto "$app" "$stage/Payload/Daymark.app"
    ditto -c -k --norsrc --keepParent "$stage/Payload" "$out/Daymark-unsigned.ipa"
    unzip -tq "$out/Daymark-unsigned.ipa"
    echo "Packaged $out/Daymark-unsigned.ipa"
fi
if [[ "$mode" == build ]]; then exit 0; fi

results=$(mktemp -d "$out/test-results/run.XXXXXX")
# Select real installed destinations compatible with the active Xcode. The
# simulator inventory can include runtimes belonging to a newer Xcode.
xcrun simctl list devices available --json > "$out/logs/simulators.json"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
python3 - "$sdk" "$out/logs/simulators.json" > "$out/logs/selected.tsv" <<'PY'
import json, re, sys

sdk = tuple(map(int, sys.argv[1].split(".")[:2]))
with open(sys.argv[2]) as stream:
    devices = json.load(stream)["devices"]

for family, preferred in [("iPhone", "iPhone 17 Pro Max"), ("iPad", "iPad mini")]:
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
            if name.startswith(family) and model.get("isAvailable", True):
                choices.append((version, name.startswith(preferred), name, model["udid"]))
    if not choices:
        sys.exit(f"No available {family} simulator for iOS 17 through {sys.argv[1]}")
    (major, minor), _, name, udid = max(choices)
    print(family, udid, f"{name} (iOS {major}.{minor})", sep="\t")
PY

# Run the full scheme for both families, even if the first test run fails.
failed=0
while IFS=$'\t' read -r family udid description; do
    echo "Testing $description"
    bundle="$results/$family.xcresult"
    if ! xcodebuild "${project[@]}" -configuration Debug \
        -destination "platform=iOS Simulator,id=$udid" -destination-timeout 180 \
        -parallel-testing-enabled NO -resultBundlePath "$bundle" test </dev/null; then
        failed=1
    fi
    if [[ -d "$bundle" ]]; then
        xcrun xcresulttool export attachments --path "$bundle" --output-path "$results/$family-attachments" \
            || echo "Open $family.xcresult in Xcode to view attachments."
    fi
done < "$out/logs/selected.tsv"
if [[ "$failed" != 0 ]]; then exit 1; fi
