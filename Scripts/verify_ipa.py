"""Check an unsigned Daymark package before publishing or re-signing it."""

from pathlib import Path
import argparse
import plistlib
import struct
import zipfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(path):
    app = "Payload/Daymark.app/"
    widget = app + "PlugIns/DaymarkWidgetExtension.appex/"
    with zipfile.ZipFile(path) as package:
        require(package.testzip() is None, "Damaged IPA")
        app_info = plistlib.loads(package.read(app + "Info.plist"))
        widget_info = plistlib.loads(package.read(widget + "Info.plist"))
        for prefix, info in [(app, app_info), (widget, widget_info)]:
            name = info["CFBundleExecutable"]
            with package.open(prefix + name) as binary:
                magic, arch = struct.unpack("<II", binary.read(8))
            require(magic == 0xFEEDFACF and arch == 0x0100000C, f"{name} needs an arm64 device binary")
            require(info["DTPlatformName"] == "iphoneos", f"{name} is a simulator build")
            require(info["MinimumOSVersion"] == "17.0", f"{name} minimum OS changed")
            require(set(info["UIDeviceFamily"]) == {1, 2}, f"{name} must support iPhone and iPad")
            print(name, info["CFBundleIdentifier"], info["MinimumOSVersion"], info["DTSDKName"], "arm64")

        require(widget_info["CFBundleIdentifier"] == app_info["CFBundleIdentifier"] + ".widgets",
                "Widget and app bundle IDs do not match")
        require(widget_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
                "Missing WidgetKit registration")
        require(widget_info["DaymarkAppGroup"] == app_info["DaymarkAppGroup"], "Mismatched storage groups")
        require(app_info["UILaunchStoryboardName"] == "LaunchScreen", "Missing launch setting")
        require(any("LaunchScreen.storyboardc/" in name for name in package.namelist()),
                "Missing compiled launch screen")
        require(app + "Assets.car" in package.namelist(), "Missing compiled assets")
        require(app_info.get("NSFaceIDUsageDescription"), "Missing authentication prompt")
        require(app_info.get("NSCalendarsFullAccessUsageDescription"), "Missing Calendar prompt")
        require(app_info.get("NSRemindersFullAccessUsageDescription"), "Missing Reminders prompt")
        print("Verified", path.name)


def app_only(source, destination):
    """Leave the original package intact for signing with both profiles."""
    require(source.resolve() != destination.resolve(), "Choose a separate output for the app-only IPA")
    plugins = "Payload/Daymark.app/PlugIns/"
    with zipfile.ZipFile(source) as package, zipfile.ZipFile(destination, "w") as output:
        for item in package.infolist():
            if not item.filename.startswith(plugins):
                output.writestr(item, package.read(item))
    with zipfile.ZipFile(destination) as package:
        require(package.testzip() is None, "Damaged app-only IPA")
        require("Payload/Daymark.app/Daymark" in package.namelist(), "Missing main app")
        require(not any(".appex/" in name for name in package.namelist()), "Unexpected app extension")
        print("Verified", destination.name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path, nargs="?", default=Path("build/Daymark-unsigned.ipa"))
    parser.add_argument("--app-only", type=Path, metavar="OUTPUT")
    args = parser.parse_args()
    verify(args.path)
    if args.app_only:
        app_only(args.path, args.app_only)
