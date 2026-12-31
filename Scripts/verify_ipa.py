"""Check an unsigned Daymark package before publishing or re-signing it."""

from pathlib import Path
import argparse
import plistlib
import struct
import zipfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify(path, signing_files=None):
    app = "Payload/Daymark.app/"
    widget = app + "PlugIns/DaymarkWidgetExtension.appex/"
    share = app + "PlugIns/DaymarkShareExtension.appex/"
    with zipfile.ZipFile(path) as package:
        require(package.testzip() is None, "Damaged IPA")
        app_info = plistlib.loads(package.read(app + "Info.plist"))
        widget_info = plistlib.loads(package.read(widget + "Info.plist"))
        share_info = plistlib.loads(package.read(share + "Info.plist"))
        group = app_info["DaymarkAppGroup"]
        require(group.startswith("group.") and "$(" not in group, "Invalid App Group")
        for prefix, info in [(app, app_info), (widget, widget_info), (share, share_info)]:
            require(info["DaymarkAppGroup"] == group, "Mismatched storage group")
            require(info["CFBundleVersion"] == app_info["CFBundleVersion"], "Version mismatch")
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
        require(share_info["CFBundleIdentifier"] == app_info["CFBundleIdentifier"] + ".share",
                "Share extension and app bundle IDs do not match")
        require(share_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.share-services",
                "Missing share extension registration")
        require(share_info["NSExtension"]["NSExtensionPrincipalClass"].endswith(".ShareViewController"),
                "Invalid share view controller")
        print("Shared App Group:", group)
        if signing_files:
            write_entitlements(signing_files, group, app_info["DaymarkCloudContainer"])
        require(app_info["UILaunchStoryboardName"] == "LaunchScreen", "Missing launch setting")
        require(any("LaunchScreen.storyboardc/" in name for name in package.namelist()),
                "Missing compiled launch screen")
        require(app + "Assets.car" in package.namelist(), "Missing compiled assets")
        require(app_info.get("NSFaceIDUsageDescription"), "Missing authentication prompt")
        require(app_info.get("NSPhotoLibraryAddUsageDescription"), "Missing Photos prompt")
        require(app_info.get("NSLocationWhenInUseUsageDescription"), "Missing location prompt")
        require(app_info.get("NSCalendarsFullAccessUsageDescription"), "Missing Calendar prompt")
        require(app_info.get("NSRemindersFullAccessUsageDescription"), "Missing Reminders prompt")
        print("Verified", path.name)


def write_entitlements(directory, group, cloud_id):
    """Provide the exact capability requests for each target to the final signer."""
    directory.mkdir(parents=True, exist_ok=True)
    root = Path(__file__).resolve().parents[1]
    for filename in ["Daymark/Config/Daymark.entitlements", "DaymarkWidgetExtension/Config/Widget.entitlements",
                     "DaymarkShareExtension/Config/Share.entitlements"]:
        path = root / filename
        contents = path.read_text().replace("$(DAYMARK_GROUP_ID)", group).replace("$(DAYMARK_CLOUD_ID)", cloud_id)
        values = plistlib.loads(contents.encode())
        require(values.get("com.apple.security.application-groups") == [group], f"{path.name} missing App Group")
        require("$(" not in contents, f"Unexpanded setting in {path.name}")
        (directory / path.name).write_bytes(plistlib.dumps(values))


def sideloadly(source, destination):
    """Local storage plus a configurable widget, with no shared group dependency."""
    require(source.resolve() != destination.resolve(), "Choose a separate output")
    app = "Payload/Daymark.app/"
    widget = app + "PlugIns/DaymarkWidgetExtension.appex/"
    share = app + "PlugIns/DaymarkShareExtension.appex/"
    manifests = [app + "Info.plist", widget + "Info.plist"]
    with zipfile.ZipFile(source) as package, zipfile.ZipFile(destination, "w") as output:
        for item in package.infolist():
            if item.filename.startswith(share):
                continue
            data = package.read(item)
            if item.filename in manifests:
                info = plistlib.loads(data)
                info["DaymarkStandalone"] = True
                for setting in ("DaymarkAppGroup", "DaymarkCloudContainer", "CKSharingSupported"):
                    info.pop(setting, None)
                data = plistlib.dumps(info, fmt=plistlib.FMT_BINARY)
            output.writestr(item, data)
    with zipfile.ZipFile(destination) as package:
        require(package.testzip() is None, "Damaged Sideloadly IPA")
        require(widget + "DaymarkWidgetExtension" in package.namelist(), "Missing configurable widget")
        require(not any(name.startswith(share) for name in package.namelist()), "Extra extension")
        for name in manifests:
            info = plistlib.loads(package.read(name))
            require(info.get("DaymarkStandalone") and "DaymarkAppGroup" not in info, "Unexpected group requirement")
        print("Verified", destination.name)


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
    parser.add_argument("--sideloadly", type=Path, metavar="OUTPUT")
    parser.add_argument("--app-only", type=Path, metavar="OUTPUT")
    parser.add_argument("--signing-files", type=Path, metavar="DIRECTORY")
    args = parser.parse_args()
    verify(args.path, args.signing_files)
    if args.sideloadly:
        sideloadly(args.path, args.sideloadly)
    if args.app_only:
        app_only(args.path, args.app_only)
