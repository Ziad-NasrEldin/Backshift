"""Writes Resources/dmg.DS_Store, the layout of the installer window.

uv run --with ds-store --with mac-alias scripts/dmg_layout.py <mounted volume>
"""
import pathlib
import sys

from ds_store import DSStore
from mac_alias import Alias

volume = pathlib.Path(sys.argv[1])
out = pathlib.Path(__file__).parent.parent / "Resources" / "dmg.DS_Store"
out.unlink(missing_ok=True)
with DSStore.open(str(out), "w+") as store:
    store["."]["vSrn"] = ("long", 1)
    store["."]["bwsp"] = {
        "ShowStatusBar": False, "ShowPathbar": False, "ShowToolbar": False, "ShowTabView": False,
        "ShowSidebar": False, "ContainerShowSidebar": False, "SidebarWidth": 0,
        "WindowBounds": "{{300, 240}, {660, 448}}",
    }
    store["."]["icvp"] = {
        "viewOptionsVersion": 1, "backgroundType": 2,
        "backgroundImageAlias": Alias.for_file(str(volume / ".background" / "dmg.tiff")).to_bytes(),
        "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
        "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0, "arrangeBy": "none",
        "showIconPreview": True, "showItemInfo": False, "labelOnBottom": True,
        "textSize": 13.0, "iconSize": 116.0, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
    }
    store["Backshift.app"]["Iloc"] = (170, 215)
    store["Applications"]["Iloc"] = (490, 215)
print("Wrote", out)
