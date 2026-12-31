"""Report whether an extracted, locally signed Daymark app can share data on iOS.

On a Mac run python3 Scripts/check_signing.py /path/to/Payload/Daymark.app
No profile, key, certificate, or signed build is sent anywhere.
"""
import argparse
from pathlib import Path
import plistlib
import subprocess

GROUP = "com.apple.security.application-groups"


def check_group(info, signed, profile):
    expected = info["DaymarkAppGroup"]
    bundle = info["CFBundleIdentifier"]
    team = signed.get("com.apple.developer.team-identifier")
    if not team or team not in profile.get("TeamIdentifier", []):
        raise ValueError(f"{bundle} has no matching signing team in the profile")
    if expected not in signed.get(GROUP, []):
        raise ValueError(f"{bundle} is missing {expected} in its signature")
    allowed = profile["Entitlements"].get(GROUP, [])
    if expected not in allowed:
        raise ValueError(f"The provisioning profile for {bundle} does not allow {expected}")
    return team, expected


def inspect(target):
    info = plistlib.loads((target / "Info.plist").read_bytes())
    subprocess.run(["codesign", "--verify", "--strict", str(target)], check=True)
    signed = plistlib.loads(subprocess.check_output(
        ["codesign", "--display", "--entitlements", "-", "--xml", str(target)]
    ))
    path = target / "embedded.mobileprovision"
    if not path.is_file():
        raise ValueError(f"{target.name} has no embedded development or ad hoc provisioning profile")
    profile = plistlib.loads(subprocess.check_output(["security", "cms", "-D", "-i", str(path)]))
    return check_group(info, signed, profile)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    app = parser.parse_args().app
    targets = [app, app / "PlugIns/DaymarkWidgetExtension.appex", app / "PlugIns/DaymarkShareExtension.appex"]
    if not all(target.is_dir() for target in targets):
        raise SystemExit("Choose an extracted Daymark.app with both extensions.")
    try:
        signatures = {inspect(target) for target in targets}
        if len(signatures) != 1:
            raise ValueError("All three targets must have the same team and App Group")
        print("App, widget and share extension all authorize", signatures.pop()[1])
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as exc:
        raise SystemExit(f"Could not confirm App Group support. {exc}") from exc


if __name__ == "__main__":
    main()
