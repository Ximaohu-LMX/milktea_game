extends Node
## Persistence boundary; simulation also runs without scenes in regression tests.

signal changed
signal save_failed(message: String)

const FarmModel = preload("res://scripts/core/farm_model.gd")
const SAVE_PATH = "user://sideview_save_v2.json"

var model = FarmModel.new()
var startup_notice = ""
var last_save_error = ""
var save_blocked = false
var persistence_enabled = not OS.get_cmdline_user_args().has("--test-mode")


func _ready() -> void:
	if not persistence_enabled:
		return
	if not FileAccess.file_exists(SAVE_PATH):
		if FileAccess.file_exists(SAVE_PATH + ".bak") and _read_save(SAVE_PATH + ".bak"):
			startup_notice = "主存档缺失，已从备份恢复上次保存的进度。"
			return
		if FileAccess.file_exists("user://savegame.json"):
			startup_notice = "横屏版使用独立存档。旧版存档已保留，本次从新果园开始。"
		return
	if _read_save(SAVE_PATH):
		return
	if FileAccess.file_exists(SAVE_PATH + ".bak") and _read_save(SAVE_PATH + ".bak"):
		startup_notice = "主存档无法读取，已从备份恢复。"
		_quarantine_save()
		return
	startup_notice = "存档格式无效，已保留原文件，本次进入新果园。"
	_quarantine_save()


func _read_save(path: String) -> bool:
	return model.import_snapshot(JSON.parse_string(FileAccess.get_file_as_string(path)))


func _quarantine_save() -> void:
	var destination = SAVE_PATH + ".invalid-" + str(Time.get_unix_time_from_system())
	if DirAccess.rename_absolute(SAVE_PATH, destination) != OK:
		save_blocked = true
		startup_notice += " 原文件无法移开，自动保存暂不可用。"


func commit_result(result: Dictionary) -> Dictionary:
	if result.get("ok", false):
		changed.emit()
		save_game()
	return result


func save_game() -> bool:
	if not persistence_enabled:
		return true
	if save_blocked:
		return _save_error("旧存档无法移开，当前进度尚未保存")
	var temporary = SAVE_PATH + ".tmp"
	var file = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _save_error("无法写入存档，请检查可用空间和目录权限")
	file.store_string(JSON.stringify(model.export_snapshot()))
	file.flush()
	var error = file.get_error()
	file.close()
	if error != OK:
		return _save_error("存档写入失败，上一份存档已保留")
	if FileAccess.file_exists(SAVE_PATH):
		if FileAccess.file_exists(SAVE_PATH + ".bak"):
			if DirAccess.remove_absolute(SAVE_PATH + ".bak") != OK:
				return _save_error("无法更新存档备份")
		if DirAccess.rename_absolute(SAVE_PATH, SAVE_PATH + ".bak") != OK:
			return _save_error("无法备份旧存档")
	if DirAccess.rename_absolute(temporary, SAVE_PATH) != OK:
		if FileAccess.file_exists(SAVE_PATH + ".bak"):
			DirAccess.rename_absolute(SAVE_PATH + ".bak", SAVE_PATH)
		return _save_error("无法完成存档替换")
	last_save_error = ""
	return true


func _save_error(message: String) -> bool:
	last_save_error = message
	save_failed.emit(message)
	return false
