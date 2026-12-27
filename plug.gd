# SPDX-FileCopyrightText: 2021 Leroy Hopson <godot-xterm@leroy.nix.nz>
# SPDX-License-Identifier: MIT
extends "res://addons/gd-plug/plug.gd"


# GUT releases drop support for older Godot versions, so pick the newest
# release that works with the running engine.
func _gut_tag() -> String:
	var version := Engine.get_version_info()
	if version.major == 4 and version.minor <= 4:
		return "v9.4.0"
	if version.major == 4 and version.minor == 5:
		return "v9.5.0"
	if version.major == 4 and version.minor == 6:
		return "v9.6.1"
	return "v9.7.1"


func _plugging():
	plug("bitwes/Gut", {tag = _gut_tag()})
	plug("lihop/godot-pixelmatch", {tag = "v2.0.0", include = ["addons/pixelmatch"]})
	plug("YuriSizov/godot-editor-theme-explorer", {tag = "v2.1.1"})
	plug(
		"Zylann/godot_editor_debugger_plugin", {commit = "b0301fb58790c33ff1d839c4debddd4137ff90e9"}
	)
