from pathlib import Path

application = Path(defines["app"])
format = "UDZO"
compression_level = 9
files = [str(application), defines["marker"]]
symlinks = {"Applications": "/Applications"}
hide = [".trackit-installer.json"]
background = defines["background"]
window_rect = ((160, 160), (660, 452))
icon_locations = {"TrackIt.app": (180, 190), "Applications": (480, 190)}
icon_size = 112
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
include_icon_view_settings = True
include_list_view_settings = False
arrange_by = None
icon_path = application / "Contents/Resources/AppIcon.icns"
if icon_path.is_file():
    icon = str(icon_path)
