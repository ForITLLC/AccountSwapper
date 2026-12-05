#!/usr/bin/env python3
"""Extract and verify the four named Store screenshots from exported XCTest attachments."""

import hashlib
import json
from pathlib import Path
import sys


def export(attachments: Path, output: Path) -> None:
    filenames = {f"{scene}-{appearance}.png" for scene in ("menu", "manage-accounts")
                 for appearance in ("light", "dark")}
    expected = {f"store-shot-{Path(filename).stem}": filename for filename in filenames}
    expected["store-shots-metadata-light"] = None
    expected["store-shots-metadata-dark"] = None
    artifacts = {}
    result = json.loads((attachments / "manifest.json").read_bytes())
    for test in result:
        for attachment in test["attachments"]:
            suggested = attachment.get("suggestedHumanReadableName", "")
            name = Path(suggested).stem.split("_", 1)[0]
            if name not in expected:
                continue
            filename = attachment["exportedFileName"]
            source = attachments / filename
            if name in artifacts or source.name != filename or source.is_symlink() or not source.is_file():
                raise ValueError(f"Invalid screenshot attachment: {name}")
            artifacts[name] = source.read_bytes()

    if artifacts.keys() != expected.keys():
        raise ValueError(f"Missing screenshot attachments: {sorted(expected.keys() - artifacts.keys())}")
    light = json.loads(artifacts["store-shots-metadata-light"])
    dark = json.loads(artifacts["store-shots-metadata-dark"])
    menu_brightness = {"light": light.pop("menuBrightness"), "dark": dark.pop("menuBrightness")}
    window_brightness = {"light": light.pop("windowBrightness"), "dark": dark.pop("windowBrightness")}
    if not window_brightness["light"] - window_brightness["dark"] > 0.2:
        raise ValueError("The rendered light and dark accounts windows did not differ")
    captures = light.pop("captures") + dark.pop("captures")
    if light != dark:
        raise ValueError("Screenshot appearances have different app metadata")
    if len(captures) != len(filenames) or {capture["filename"] for capture in captures} != filenames:
        raise ValueError("Unexpected screenshot manifest entries")
    for capture in captures:
        screenshot = artifacts[f"store-shot-{Path(capture['filename']).stem}"]
        if len(screenshot) != capture["bytes"] or hashlib.sha256(screenshot).hexdigest() != capture["sha256"]:
            raise ValueError(f"Screenshot digest mismatch: {capture['filename']}")

    for name, filename in expected.items():
        if filename:
            with (output / filename).open("xb") as file:
                file.write(artifacts[name])
    with (output / "manifest.json").open("x") as file:
        json.dump({**light, "captures": captures, "menuBrightness": menu_brightness,
                   "windowBrightness": window_brightness}, file, indent=2)
        file.write("\n")


if __name__ == "__main__":
    export(Path(sys.argv[1]), Path(sys.argv[2]))
