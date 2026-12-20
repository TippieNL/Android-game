extends Node
## Lightweight localisation from data/strings.json ({"en": {...}, "nl": {...}, ...}).
## Missing keys fall back to English, then to the key itself.

signal changed

const PATH := "res://data/strings.json"
const LANGUAGES := {"en": "English", "nl": "Nederlands", "de": "Deutsch", "fr": "Français", "es": "Español"}

var lang := "en"
var _table := {}


func _ready() -> void:
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			_table = d
	var want: String = Settings.language
	if want == "" or not LANGUAGES.has(want):
		want = OS.get_locale_language()
	set_language(want if LANGUAGES.has(want) else "en", false)


func set_language(code: String, persist := true) -> void:
	lang = code if LANGUAGES.has(code) else "en"
	if persist:
		Settings.set_value("language", lang)
	changed.emit()


func t(key: String, args: Array = []) -> String:
	var s = _table.get(lang, {}).get(key, null)
	if s == null:
		s = _table.get("en", {}).get(key, key)
	var out := str(s)
	if not args.is_empty():
		out = out % args
	return out


func has(key: String) -> bool:
	return _table.get("en", {}).has(key)
