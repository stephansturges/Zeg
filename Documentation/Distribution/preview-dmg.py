"""Finder layout for the local preview. Run dmgbuild from the repository root."""

from pathlib import Path

app = Path(defines["app"]).resolve()
if app.name != "Zeg.app" or not app.is_dir():
    raise ValueError("Expected the path to a built Zeg.app")

format = "UDZO"
compression_level = 9
filesystem = "HFS+"
files = [str(app)]
symlinks = {"Applications": "/Applications"}
icon = "Brand/Zeg.icns"
background = "Brand/Install.png"
window_rect = ((140, 140), (600, 340))
icon_locations = {"Zeg.app": (145, 169), "Applications": (455, 169)}
icon_size = 108
text_size = 14
