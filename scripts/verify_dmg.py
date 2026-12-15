"""Verify a read-only drag installer and run checks from its copied application."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from ds_store import DSStore


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True)


def verify(image):
    run("hdiutil", "verify", str(image))
    with tempfile.TemporaryDirectory(prefix="gumpli-install-check-") as temporary:
        root = Path(temporary)
        mount = root / "disk"
        mount.mkdir()
        run("hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", str(mount), str(image))
        try:
            if os.readlink(mount / "Applications") != "/Applications":
                raise RuntimeError("The installer does not link to Applications.")
            with DSStore.open(str(mount / ".DS_Store"), "r") as store:
                app_position = store["Gumpli.app"]["Iloc"]
                destination = store["Applications"]["Iloc"]
                if not (0 < app_position[0] < destination[0] < 640 and app_position[1] == destination[1]):
                    raise RuntimeError("The installer icons have an invalid layout.")
                if store["."]["icvp"]["backgroundType"] != 2:
                    raise RuntimeError("The installer background is not configured.")
            if not (mount / ".background/installer.png").is_file():
                raise RuntimeError("The installer background is missing.")
            installed = root / "Applications/Gumpli.app"
            installed.parent.mkdir()
            run("ditto", str(mount / "Gumpli.app"), str(installed))
            run("codesign", "--verify", "--strict", str(installed))
            result = run(str(installed / "Contents/MacOS/Gumpli"), "--checks")
            print(result.stdout)
        finally:
            run("hdiutil", "detach", str(mount))
    print("PASS: DMG mounted read-only; Applications link, layout, copied signature and app checks passed.")


if __name__ == "__main__":
    verify(Path(sys.argv[1]).resolve())
