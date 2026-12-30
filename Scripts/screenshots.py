"""Copy only the named XCUITest screenshots into a small, browsable artifact."""

from pathlib import Path
import json
import re
import shutil
import sys


def export(source, destination):
    manifest = source / "manifest.json"
    if not manifest.is_file():
        return
    for test in json.loads(manifest.read_text(encoding="utf-8")):
        for item in test["attachments"]:
            filename = Path(item["exportedFileName"]).name
            name = item["suggestedHumanReadableName"].split("_", 1)[0]
            if not filename.lower().endswith(".png") or not re.fullmatch(r"\d+ [\w -]+", name):
                continue
            device = re.sub(r"[^a-zA-Z0-9 -]", "", item["deviceName"])
            destination.mkdir(parents=True, exist_ok=True)
            output = destination / f"{device} - {name}.png"
            shutil.copyfile(source / filename, output)
            print("Captured", output.name)


if __name__ == "__main__":
    export(Path(sys.argv[1]), Path(sys.argv[2]))
