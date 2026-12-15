"""Create a styled, read-only drag-install image without automating Finder."""
import argparse
import plistlib
import shutil
import subprocess
import tempfile
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias


def run(*args):
    result = subprocess.run(args, capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed: {result.stdout}\n{result.stderr}")
    return result


def build(app, output):
    app = app.resolve()
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    run("codesign", "--verify", "--strict", str(app))
    background = app.parent / "Gumpli-installer@2x.png"
    if not background.is_file():
        raise RuntimeError("Installer artwork is missing. Run scripts/build_app.sh first.")
    version = info["CFBundleShortVersionString"]
    output = (output or app.parent / f"Gumpli-{version}-alpha.dmg").resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="gumpli-dmg-") as temporary:
        root = Path(temporary)
        stage = root / "stage"
        stage.mkdir()
        run("ditto", str(app), str(stage / "Gumpli.app"))
        (stage / "Applications").symlink_to("/Applications", target_is_directory=True)
        (stage / ".background").mkdir()
        shutil.copy2(background, stage / ".background/installer.png")
        shutil.copy2(app / "Contents/Resources/Gumpli.icns", stage / ".VolumeIcon.icns")
        writable = root / "install.dmg"
        run("hdiutil", "create", "-fs", "HFS+", "-volname", "Gumpli", "-srcfolder", str(stage),
            "-format", "UDRW", str(writable))
        mount = root / "mount"
        mount.mkdir()
        run("hdiutil", "attach", "-nobrowse", "-noautoopen", "-mountpoint", str(mount), str(writable))
        try:
            with DSStore.open(str(mount / ".DS_Store"), "w+") as store:
                store["."]["bwsp"] = {
                    "ShowStatusBar": False, "ShowToolbar": False, "ShowPathbar": False,
                    "ShowSidebar": False, "ContainerShowSidebar": False, "SidebarWidth": 0,
                    "WindowBounds": "{{160, 160}, {640, 420}}",
                }
                store["."]["icvp"] = {
                    "viewOptionsVersion": 1, "backgroundType": 2,
                    "backgroundImageAlias": Alias.for_file(str(mount / ".background/installer.png")).to_bytes(),
                    "iconSize": 112.0, "textSize": 13.0, "gridSpacing": 100.0,
                    "gridOffsetX": 0.0, "gridOffsetY": 0.0, "arrangeBy": "none",
                    "labelOnBottom": True, "showItemInfo": False, "showIconPreview": True,
                }
                store["."]["vSrn"] = ("long", 1)
                store["."]["vstl"] = ("type", b"icnv")
                store["Gumpli.app"]["Iloc"] = (175, 240)
                store["Applications"]["Iloc"] = (465, 240)
            finder_info = bytearray(32)
            finder_info[8:10] = b"\x04\x00"  # kHasCustomIcon, on this generated volume only.
            run("xattr", "-wx", "com.apple.FinderInfo", finder_info.hex(), str(mount))
        finally:
            run("hdiutil", "detach", str(mount))
        compressed = root / "Gumpli.dmg"
        run("hdiutil", "convert", str(writable), "-format", "UDZO", "-imagekey", "zlib-level=9", "-o", str(compressed))
        run("hdiutil", "verify", str(compressed))
        shutil.copy2(compressed, output)
    print(f"Built {output}")
    print("Drag Gumpli into Applications, eject the image, then open Gumpli from Applications.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--output", type=Path)
    options = parser.parse_args()
    build(options.app, options.output)
