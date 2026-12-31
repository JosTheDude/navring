# /// script
# dependencies = ["ds-store==1.3.1", "mac-alias==2.2.2"]
# ///
"""Writes Resources/disk-image/DS_Store, which tells Finder how to lay out the disk image's window.

Only needed after moving something, and after scripts/disk-image.swift: uv run scripts/disk-image.py
The result is committed, so that building a release needs nothing but hdiutil.
"""
import pathlib, shutil, subprocess, tempfile

from ds_store import DSStore
from mac_alias import Alias

here = pathlib.Path(__file__).resolve().parent.parent / "Resources/disk-image"
volume = pathlib.Path("/Volumes/Navring")  # Finder finds the picture again by this name, so build.sh uses it too
assert not volume.exists(), "Eject the Navring disk image first"

with tempfile.TemporaryDirectory() as scratch:
    image = f"{scratch}/scratch.dmg"
    subprocess.run(["hdiutil", "create", "-quiet", "-size", "10m", "-fs", "HFS+", "-volname", "Navring", image], check=True)
    subprocess.run(["hdiutil", "attach", "-quiet", "-nobrowse", image], check=True)
    try:
        picture = volume / ".background.tiff"
        shutil.copy(here / "background.tiff", picture)
        with DSStore.open(f"{scratch}/DS_Store", "w+") as store:
            store["."]["vSrn"] = ("long", 1)
            store["."]["bwsp"] = {
                "WindowBounds": "{{200, 160}, {660, 468}}",  # 28 of the height is the title bar
                "ShowStatusBar": False, "ShowToolbar": False, "ShowTabView": False, "ShowPathbar": False,
                "ShowSidebar": False, "ContainerShowSidebar": False, "PreviewPaneVisibility": False, "SidebarWidth": 180,
            }
            store["."]["icvp"] = {
                "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": Alias.for_file(str(picture)).to_bytes(),
                "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
                "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "arrangeBy": "none",
                "showIconPreview": True, "showItemInfo": False, "labelOnBottom": True, "textSize": 14.0,
                "iconSize": 128.0, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
            }
            store["Navring.app"]["Iloc"] = (180, 210)
            store["Applications"]["Iloc"] = (480, 210)
        shutil.copy(f"{scratch}/DS_Store", here / "DS_Store")
    finally:
        subprocess.run(["hdiutil", "detach", "-quiet", str(volume)], check=True)
