extends RefCounted
## Fixture of the escape decoding of tools/i18n/l10n_extract.py (docs/localization.md section 10.1).
## [br][br]
## [constant CASES] holds string literals written in every way GDScript accepts. The engine reads them when it
## loads this script; [code]escapes.expected.json[/code] holds what it read (written by
## [code]dump_escapes.gd[/code]). [code]tests/test_l10n_catalog.gd[/code] checks that the engine still reads them
## that way and [code]tools/i18n/test_i18n.py[/code] checks that the extractor decodes them the same, so the two
## agree through the file. This script is not part of the game.

const CASES: Array[String] = [
	"plain text",
	"tab\there and new\nline",
	"quote \" and backslash \\ and apostrophe \'",
	'single "quotes" inside',
	"unicode é Ñ € «»",
	"astral \U01F600 end",
	"surrogate pair 😀 end",
	r"raw \n \t \" stays",
	"""triple
	quoted with \t tab and "quotes" """,
	"bell \a back \b form \f vertical \v return \r end",
	"Eldmark: {name} has %d items and 100%% of %s",
	"[b]bold[/b] and [color=#fff]color[/color]",
	"ñandú, canción, ¿qué? ¡hola!",
]
