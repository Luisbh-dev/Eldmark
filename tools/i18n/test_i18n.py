#!/usr/bin/env python3
"""Self-tests of the i18n tools. Run: python -I tools/i18n/test_i18n.py"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import i18nlib as L  # noqa: E402
import rename_doc_refs as R  # noqa: E402


def segs(path: str, text: str) -> list[L.Segment]:
	return L.analyze(path, text).segments


def apply(path: str, text: str, translate) -> str:
	ana = L.analyze(path, text)
	out = text
	for s in sorted(ana.segments, key=lambda s: s.start, reverse=True):
		new = translate(s)
		reason = L.validate(s, new)
		assert reason is None, reason
		out = out[:s.start] + L.render(s, new) + out[s.end:]
	assert L.code_view(path, out) == L.code_view(path, text)
	return out


def en(seg: L.Segment) -> list[str]:
	return ["EN " + ln if ln else ln for ln in seg.lines]


class GdScript(unittest.TestCase):
	def test_strings_hide_hashes(self):
		src = 'var a: String = "x # no" # el comentario real\nvar b = """\n# tampoco\n"""\n'
		got = segs("a.gd", src)
		self.assertEqual([s.lines for s in got], [["el comentario real"]])

	def test_blocks_and_region(self):
		src = "## Hace algo.\n## [param x] es el valor.\nfunc f(x):\n\t# otra cosa\n\t# mas cosas\n\tpass\n#region Zona uno\n#endregion\n"
		got = segs("a.gd", src)
		self.assertEqual([s.kind for s in got], ["doc", "comment", "region"])
		out = apply("a.gd", src, en)
		self.assertIn("#region EN Zona uno", out)
		self.assertIn("\t# EN otra cosa\n\t# EN mas cosas", out)

	def test_assert_messages(self):
		src = (
			'extends TestCase\nfunc t():\n\tassert_eq(a, "x, y", "valor %d de %s" % [1, "z"])\n'
			'\tassert_true(ok, "uno " + str(a) + " dos")\n\tassert_true(ok)\n\tfail("roto")\n'
		)
		got = [s.lines[0] for s in segs("tests/t.gd", src)]
		self.assertEqual(got, ["valor %d de %s", "uno ", " dos", "roto"])
		self.assertEqual(segs("scripts/t.gd", src), [])

	def test_assert_rules(self):
		s = segs("tests/t.gd", 'func t():\n\tassert_true(ok, "valor %d dos")\n')[0]
		self.assertIsNotNone(L.validate(s, ["valor %s dos"]))
		self.assertIsNotNone(L.validate(s, ['valor " dos %d']))
		self.assertIsNone(L.validate(s, ['valor \\" dos %d']))
		self.assertIsNotNone(L.validate(s, ["valor %d", "dos"]))

	def test_bbcode_and_backticks(self):
		s = segs("a.gd", "## Usa [code]foo[/code] y `bar`.\nvar x\n")[0]
		self.assertIsNotNone(L.validate(s, ["Usa foo y `bar`."]))
		self.assertIsNotNone(L.validate(s, ["Uses [code]foo[/code] and `baz`."]))
		self.assertIsNone(L.validate(s, ["Uses [code]foo[/code] and `bar`."]))

	def test_inline_single_line(self):
		s = segs("a.gd", "var a = 1  # pista corta\n")[0]
		self.assertIsNotNone(L.validate(s, ["a", "b"]))


class GoPython(unittest.TestCase):
	def test_go_directives_and_output(self):
		src = (
			"package x\n\n// Foo hace algo.\n//\n// Sigue el texto.\n//go:noinline\nfunc Foo() {}\n\n"
			"func ExampleFoo() {\n\t// Output:\n\t// hola\n}\n"
		)
		got = segs("a_test.go", src)
		self.assertEqual([s.kind for s in got], ["godoc"])
		self.assertIsNotNone(L.validate(got[0], ["Does something.", "", "More."]))
		self.assertIsNone(L.validate(got[0], ["Foo does something.", "", "More."]))

	def test_go_block_comment(self):
		src = "package x\n/*\n * Hola mundo.\n * Segunda linea.\n */\nvar a = \"// no\" // si comentario\n"
		out = apply("a.go", src, en)
		self.assertIn("/*\n * EN Hola mundo.\n * EN Segunda linea.\n */", out)
		self.assertIn('"// no" // EN si comentario', out)

	def test_python(self):
		src = '"""Docstring del modulo.\n\nMas texto.\n"""\n# -*- coding: utf-8 -*-\nx = "#no"  # comentario\n\n\ndef f():\n\t"""Una linea."""\n'
		got = segs("a.py", src)
		self.assertEqual([s.kind for s in got], ["docstring", "inline", "docstring"])
		out = apply("a.py", src, en)
		self.assertIn('"""EN Docstring del modulo.\n\nEN Mas texto.\n"""', out)

	def test_hash_languages(self):
		src = "#!/bin/sh\n# Texto del script\necho hola # no se toca\n"
		got = segs("a.sh", src)
		self.assertEqual([s.lines for s in got], [["Texto del script"]])


GO_TEST_SRC = """package x

import "testing"

type harness struct {
	T *testing.T
}

func (h *harness) Logf(format string, args ...any) {
	h.T.Helper()
	h.T.Logf("[%5.1f s] %s", 1.5, fmt.Sprintf(format, args...))
}

func must(t *testing.T, ok bool, msg string) {
	t.Helper()
	if !ok {
		t.Fatal(msg)
	}
}

func label(t *testing.T, what string) {
	t.Fatalf("%s roto: %v", what, 1)
}

func TestX(t *testing.T) {
	t.Errorf("valor %d de %q\\n", 1, "no")
	t.Fatal("uno " + "dos", err)
	t.Skipf("sin base de datos")
	t.Fatalf("%s: %v", name, strings.Join(bad, "; sin"))
	h.Logf("arranca %s", name)
	must(t, ok, "fallo del helper")
	label(t, "etiqueta libre")
	t.Fatal(err)
	fmt.Errorf("no es un test")
	err.Error()
	t.Fatalf(`bruto %v`, 1)
}
"""


class GoTestMessages(unittest.TestCase):
	PATH = "platform/x/x_test.go"

	def got(self) -> list[L.Segment]:
		return [s for s in segs(self.PATH, GO_TEST_SRC) if s.kind == "gotest"]

	def first(self, prefix: str) -> L.Segment:
		return next(s for s in self.got() if s.text.startswith(prefix))

	def test_extraction(self):
		self.assertEqual(
			[s.text for s in self.got()],
			[
				"%s roto: %v", "valor %d de %q\\n", "uno ", "dos", "sin base de datos",
				"arranca %s", "fallo del helper", "bruto %v",  # "%s: %v" and the Logf prefix have no words
			],
		)

	def test_not_in_production_code(self):
		self.assertEqual([s for s in segs("platform/x/x.go", GO_TEST_SRC) if s.kind == "gotest"], [])

	def test_helpers(self):
		self.assertEqual(L.go_helpers_of(GO_TEST_SRC), {"Logf": 0, "must": 2})

	def test_verbs(self):
		s = self.first("valor")
		self.assertIsNotNone(L.validate(s, ["value %s of %q\\n"]))
		self.assertIsNotNone(L.validate(s, ["value of %q %d\\n"]))
		self.assertIsNone(L.validate(s, ["value %d of %q\\n"]))

	def test_quotes_lines_and_escapes(self):
		s = self.first("valor")
		self.assertIsNotNone(L.validate(s, ['value %d of "%q"\\n']))
		self.assertIsNone(L.validate(s, ['value %d of \\"%q\\"\\n']))
		self.assertIsNotNone(L.validate(s, ["value %d of %q", "second"]))
		self.assertIsNotNone(L.validate(s, ["value %d of %q"]))  # lost the \n escape
		self.assertIsNotNone(L.validate(s, ["value %d of %q\\q"]))
		self.assertIsNotNone(L.validate(s, ["value %d of %q\\n\\"]))
		raw = self.first("bruto")
		self.assertIsNotNone(L.validate(raw, ["raw `%v`"]))
		self.assertIsNone(L.validate(raw, ["raw %v"]))

	def test_end_spaces(self):
		s = self.first("uno ")
		self.assertIsNotNone(L.validate(s, ["one"]))
		self.assertIsNone(L.validate(s, ["one "]))

	def test_roundtrip_changes_only_messages(self):
		out = apply(self.PATH, GO_TEST_SRC, en)
		self.assertIn('t.Fatal("EN uno " + "EN dos", err)', out)
		self.assertIn('t.Errorf("EN valor %d de %q\\n", 1, "no")', out)
		self.assertIn('strings.Join(bad, "; sin")', out)  # nested literal: not a message
		self.assertIn('fmt.Errorf("no es un test")', out)
		self.assertIn('label(t, "etiqueta libre")', out)  # the parameter is not only a message

	def test_checker_view(self):
		base = L.code_view(self.PATH, GO_TEST_SRC)
		changed = GO_TEST_SRC.replace('t.Skipf("sin base de datos")', 't.Skipf("sin base de datos", 7)')
		self.assertNotEqual(base, L.code_view(self.PATH, changed))
		changed = GO_TEST_SRC.replace('strings.Join(bad, "; sin")', 'strings.Join(bad, "; con")')
		self.assertNotEqual(base, L.code_view(self.PATH, changed))
		changed = GO_TEST_SRC.replace('"sin base de datos"', '"database missing"')
		self.assertEqual(base, L.code_view(self.PATH, changed))


class Rename(unittest.TestCase):
	def rw(self, text: str, rel: str = "docs/x.md") -> str:
		return R.rewrite(rel, text)[0]

	def test_matches(self):
		self.assertEqual(self.rw("ver docs/red.md#a y red.md \u00a74"), "ver docs/networking.md#a y networking.md \u00a74")
		self.assertEqual(self.rw("[fuerte.md](../fuerte.md)"), "[fortress.md](../fortress.md)")
		self.assertEqual(self.rw("`informe_noche.md`"), "`history/2026-10-night-report.md`")
		self.assertEqual(self.rw("docs/capturas/a.png y ](capturas/b.png)"), "docs/screenshots/a.png y ](screenshots/b.png)")

	def test_false_positives(self):
		for text in ["shared.md", "my-red.md", "scripts/red.md", "red.mdx", "red.md-old", "C:/capturas/demo", "bored.md"]:
			self.assertEqual(self.rw(text), text)


class GoHelperCacheOrder(unittest.TestCase):
	"""A helper declared in the first file (alphabetically) must be seen from the other files."""

	DECL = """package x

func (h *H) Logf(format string, args ...any) {
	h.t.Logf(format, args...)
}
"""
	USE = """package x

func TestA(t *testing.T) {
	h.Logf("el bot ha jugado %d", 1)
}
"""

	def test_helper_declared_in_first_file(self):
		import tempfile
		old_root = L.REPO_ROOT
		with tempfile.TemporaryDirectory() as tmp:
			d = Path(tmp) / "pkg"
			d.mkdir()
			(d / "a_test.go").write_text(self.DECL, encoding="utf-8")
			(d / "b_test.go").write_text(self.USE, encoding="utf-8")
			L.REPO_ROOT = Path(tmp)
			L._GO_HELPER_CACHE.clear()
			try:
				# the declaring file is analysed first, as the extractor does (sorted order)
				segs("pkg/a_test.go", self.DECL)
				found = [s.text for s in segs("pkg/b_test.go", self.USE) if s.kind == "gotest"]
			finally:
				L.REPO_ROOT = old_root
				L._GO_HELPER_CACHE.clear()
		self.assertEqual(found, ["el bot ha jugado %d"])


# ---------------------------------------------------------------------------------------------
# Localization tools (docs/localization.md section 10)
# ---------------------------------------------------------------------------------------------

import json  # noqa: E402
import tempfile  # noqa: E402

import l10n_extract as X  # noqa: E402
import l10n_po as LP  # noqa: E402
import l10n_pofile as P  # noqa: E402

FIXTURES = Path(__file__).resolve().parent / "fixtures"


def extract_gd(text: str, ref: str = "scripts/client/x.gd") -> X.Template:
	template = X.Template()
	X.extract_gd(ref, text, template)
	return template


def keys(template: X.Template) -> list[tuple[str, str]]:
	return sorted(template.entries)


class EscapeDecoding(unittest.TestCase):
	def test_every_fixture_literal_is_read_as_the_engine_reads_it(self):
		with open(FIXTURES / "escapes.expected.json", encoding="utf-8", newline="") as handle:
			expected = json.loads(handle.read(), strict=True)
		with open(FIXTURES / "escapes.gd", encoding="utf-8", newline="") as handle:
			src = X.GdSource("escapes.gd", handle.read())
		start = next(i for i, t in enumerate(src.toks) if t.text == "CASES")
		got = [src.string_at(i) for i in range(start, len(src.toks)) if src.toks[i].kind == "str"]
		self.assertEqual(got, expected)

	def test_unknown_escapes_and_bad_unicode_are_errors(self):
		for bad in ("\\q", "\\u12", "\\uZZZZ", "\\"):
			with self.assertRaises(X.ExtractError):
				X.decode_escapes(bad)

	def test_a_lone_surrogate_is_an_error(self):
		with self.assertRaises(X.ExtractError):
			X.decode_escapes("\\ud83d alone")


class CodeExtraction(unittest.TestCase):
	def test_calls_are_read_by_position(self):
		t = extract_gd(
			'func f():\n'
			'\ta = L10n.t("One")\n'
			'\ta = L10n.t("Two", &"ctx")\n'
			'\ta = L10n.mark("Three", "ctx2")\n'
			'\ta = L10n.tf("Four {x}", {"x": "not text"}, &"c")\n'
			'\ta = L10n.bind(node, "Five", &"c", &"tooltip_text")\n'
			'\ta = L10n.format_unit("{value} m", "3")\n'
		)
		self.assertEqual(keys(t), [
			("", "One"), ("c", "Five"), ("c", "Four {x}"), ("ctx", "Two"),
			("ctx2", "Three"), ("number", "{value} m"),
		])

	def test_dictionary_keys_of_the_parameters_are_never_text(self):
		t = extract_gd('x = L10n.tf("Hello {name}", {"name": name, "other": "value"})\n')
		self.assertEqual(keys(t), [("", "Hello {name}")])

	def test_plurals(self):
		t = extract_gd('x = L10n.tfn("{n} day", "{n} days", n, {"n": n}, &"time")\ny = L10n.tn("a", "b", 2)\n')
		entry = t.entries[("time", "{n} day")]
		self.assertEqual(entry.plural, "{n} days")
		self.assertEqual(t.entries[("", "a")].plural, "b")

	def test_non_literal_message_is_skipped_but_a_non_literal_context_is_an_error(self):
		self.assertEqual(keys(extract_gd("x = L10n.t(text, &'c')\ny = L10n.t(String(table[k]))\n")), [])
		with self.assertRaises(X.ExtractError):
			extract_gd('x = L10n.t("Text", ctx)\n')

	def test_a_context_can_be_a_constant_of_the_same_file(self):
		t = extract_gd('const CTX: StringName = &"shared"\nx = L10n.t("Text", CTX)\n')
		self.assertEqual(keys(t), [("shared", "Text")])

	def test_escapes_in_literals_are_decoded(self):
		t = extract_gd('x = L10n.t("A\\nB \\u00e9 \\"q\\"")\n')
		self.assertEqual(keys(t), [("", 'A\nB é "q"')])

	def test_marked_constants_take_values_and_never_keys(self):
		t = extract_gd(
			'const TABS: Dictionary = {  # l10n ctx=tab\n'
			'\tA: "Graphics", "Key text": "Audio",\n'
			'\tC: ["Nested one", "Nested two"],\n'
			'}\n'
			'const OTHER: Dictionary = {A: "Not marked"}\n'
			'const IGNORED: Array = ["x y"]  # l10n-ignore: not text\n'
		)
		self.assertEqual(keys(t), [("tab", "Audio"), ("tab", "Graphics"), ("tab", "Nested one"), ("tab", "Nested two")])

	def test_marked_record_tables_take_only_the_listed_fields(self):
		t = extract_gd(
			'const COMMANDS: Array[Dictionary] = [  # l10n ctx=chat_command fields=usage,help\n'
			'\t{"names": ["say", "decir"], "usage": "{command} [text]", "help": "Says something."},\n'
			'\t{"names": ["zone"], "usage": "{command} [text]", "help": "Talks to the zone."},\n'
			']\n'
		)
		self.assertEqual(keys(t), [
			("chat_command", "Says something."), ("chat_command", "Talks to the zone."),
			("chat_command", "{command} [text]"),
		])

	def test_translator_comments_become_extracted_comments(self):
		t = extract_gd(
			'func f():\n'
			'\t# TRANSLATORS: button, max ~14 characters.\n'
			'\t# Second line.\n'
			'\tx = L10n.t("Restore tab")\n'
			'\t# just a comment\n'
			'\ty = L10n.t("Other")\n'
		)
		self.assertEqual(t.entries[("", "Restore tab")].extracted,
				["TRANSLATORS: button, max ~14 characters.", "Second line."])
		self.assertEqual(t.entries[("", "Other")].extracted, [])

	def test_the_same_text_in_two_files_merges_the_references(self):
		t = X.Template()
		X.extract_gd("scripts/client/b.gd", 'x = L10n.t("Same")\n', t)
		X.extract_gd("scripts/client/a.gd", 'x = L10n.t("Same")\n', t)
		self.assertEqual(t.sorted_entries()[0].refs, ["scripts/client/a.gd", "scripts/client/b.gd"])

	def test_the_runtime_file_reads_its_own_unqualified_calls(self):
		src = (
			'const NUMBER_CTX: StringName = &"number"\n'
			'static func t(msgid: String, ctx: StringName = &"") -> String:\n'
			'\treturn _lookup(msgid, ctx)\n'
			'static func f() -> String:\n'
			'\t# TRANSLATORS: percentage.\n'
			'\treturn _lookup("{value}%", NUMBER_CTX) + tf("{h} h", {"h": 1}, &"duration")\n'
		)
		t = extract_gd(src, X.L10N_FILE)
		self.assertEqual(keys(t), [("duration", "{h} h"), ("number", "{value}%")])
		self.assertEqual(t.entries[("number", "{value}%")].extracted, ["TRANSLATORS: percentage."])


SCENE = """[gd_scene format=3]

[node name="Root" type="Control"]

[node name="Title" type="Label" parent="."]
text = "Choose your realm"

[node name="Multi" type="Label" parent="."]
text = "Line one\\nLine \\"two\\""
tooltip_text = "Tip"

[node name="Edit" type="LineEdit" parent="."]
text = "127.0.0.1"
placeholder_text = "address"

[node name="Raw" type="Label" parent="."]
text = "Player text"
metadata/l10n_raw = true

[node name="Ctx" type="Button" parent="."]
text = "Off"
metadata/l10n_ctx = "shadows"

[node name="Panel" type="Panel" parent="."]
tooltip_text = "Not a text control"

[node name="Rich" type="RichTextLabel" parent="."]
text = "A string
that spans lines"
"""


class SceneExtraction(unittest.TestCase):
	def test_text_properties_of_text_controls(self):
		t = X.Template()
		X.extract_tscn("scenes/ui/x.tscn", SCENE, t)
		self.assertEqual(sorted(t.entries), [
			("", "A string\nthat spans lines"), ("", "Choose your realm"), ("", "Line one\nLine \"two\""),
			("", "Tip"), ("", "address"), ("shadows", "Off"),
		])


RESOURCE = """[gd_resource type="Resource" script_class="ItemDefinition" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/shared/item_definition.gd" id="1_x"]

[resource]
script = ExtResource("1_x")
display_name = "Iron Sword"
description = "A plain blade."
id = "iron_sword"
"""


class ResourceExtraction(unittest.TestCase):
	def test_fields_of_a_known_resource_script(self):
		with tempfile.TemporaryDirectory() as tmp:
			root = Path(tmp)
			(root / "scripts/shared").mkdir(parents=True)
			(root / "scripts/shared/item_definition.gd").write_text("class_name ItemDefinition\nextends Resource\n", encoding="utf-8")
			t = X.Template()
			X.extract_tres("data/items/sword.tres", RESOURCE, t, root, {})
		self.assertEqual(sorted(t.entries), [("item", "Iron Sword"), ("item_desc", "A plain blade.")])


class TemplateBuild(unittest.TestCase):
	def make_root(self, tmp: str) -> Path:
		root = Path(tmp)
		(root / "scripts/client").mkdir(parents=True)
		(root / "scenes/ui").mkdir(parents=True)
		(root / "tools/i18n").mkdir(parents=True)
		(root / "scripts/client/b.gd").write_text('x = L10n.t("Zeta")\ny = L10n.t("Alpha", &"z")\n', encoding="utf-8")
		(root / "scripts/client/a.gd").write_text('x = L10n.t("Beta")\n', encoding="utf-8")
		(root / "scenes/ui/in.tscn").write_text(SCENE, encoding="utf-8")
		(root / "scenes/ui/out.tscn").write_text(SCENE.replace("Choose your realm", "Not in the scope"), encoding="utf-8")
		(root / "tools/i18n/l10n_scope.txt").write_text("# comment\nscenes/ui/in.tscn  # trailing\n", encoding="utf-8")
		return root

	def test_scenes_outside_the_scope_stay_out_and_the_order_is_deterministic(self):
		with tempfile.TemporaryDirectory() as tmp:
			root = self.make_root(tmp)
			first = X.format_template(X.build_template(root))
			second = X.format_template(X.build_template(root))
		self.assertEqual(first, second)
		self.assertIn('msgid "Choose your realm"', first)
		self.assertNotIn("Not in the scope", first)
		order = [line for line in first.split("\n") if line.startswith("#: ")]
		self.assertEqual(order, sorted(order), "entries are sorted by the file of their first reference")
		self.assertNotRegex(first, r"#: \S+:\d+", "no line numbers in the references")

	def test_the_template_parses_back_to_the_same_entries(self):
		with tempfile.TemporaryDirectory() as tmp:
			template = X.build_template(self.make_root(tmp))
		text = X.format_template(template)
		parsed = P.parse(text)
		self.assertEqual({e.key for e in parsed.live()}, set(template.entries))
		self.assertEqual(X.format_template(template), text)

	def test_check_reports_an_outdated_template(self):
		with tempfile.TemporaryDirectory() as tmp:
			root = self.make_root(tmp)
			(root / "locale").mkdir()
			self.assertEqual(X.main(["--root", str(root)]), 0)
			self.assertEqual(X.main(["--root", str(root), "--check"]), 0)
			(root / "scripts/client/a.gd").write_text('x = L10n.t("Beta changed")\n', encoding="utf-8")
			self.assertEqual(X.main(["--root", str(root), "--check"]), 1)


class PoFiles(unittest.TestCase):
	def test_quote_and_unquote_round_trip(self):
		for text in ["plain", 'say "hi"', "back\\slash", "tab\tnew\nline", "ñandú ¿qué?", ""]:
			self.assertEqual(P.unquote(P.quote(text)), text)

	def test_unicode_escapes_are_refused_because_the_engine_does_not_read_them(self):
		with self.assertRaises(P.PoError):
			P.unquote('"caf\\u00e9"')

	def test_multiline_strings_are_split_after_each_break_and_read_back(self):
		lines = P.string_lines("msgid", "one\ntwo\n")
		self.assertEqual(lines, ['msgid ""', '"one\\n"', '"two\\n"'])
		po = P.parse("\n".join(['msgid ""', 'msgstr ""', '"Plural-Forms: nplurals=2; plural=(n != 1);\\n"', ""] + lines + ['msgstr ""', ""]))
		self.assertEqual(po.live()[0].msgid, "one\ntwo\n")

	def test_entries_round_trip_with_comments_context_and_plurals(self):
		text = (
			"# File comment.\n\n"
			'msgid ""\nmsgstr ""\n"Language: es\\n"\n"Plural-Forms: nplurals=2; plural=(n != 1);\\n"\n\n'
			"# own comment\n#. TRANSLATORS: hint\n#: scripts/client/a.gd\n#, fuzzy\n"
			'msgctxt "ctx"\nmsgid "One"\nmsgstr "Uno"\n\n'
			'msgid "{n} day"\nmsgid_plural "{n} days"\nmsgstr[0] "{n} dia"\nmsgstr[1] "{n} dias"\n\n'
			'#~ msgid "Gone"\n#~ msgstr "Ido"\n'
		)
		po = P.parse(text)
		self.assertEqual(po.leading, ["# File comment."])
		first, second = po.live()
		self.assertEqual((first.ctx, first.translator, first.extracted, first.refs, first.flags),
				("ctx", ["own comment"], ["TRANSLATORS: hint"], ["scripts/client/a.gd"], ["fuzzy"]))
		self.assertEqual(second.plural_strs, ["{n} dia", "{n} dias"])
		self.assertEqual([e.msgid for e in po.obsolete_entries()], ["Gone"])
		again = P.parse(P.format_file(po))
		self.assertEqual(P.format_file(again), P.format_file(po))


def make_catalogs(template_entries: str, po_entries: str) -> tuple[P.PoFile, P.PoFile]:
	template = P.parse('msgid ""\nmsgstr ""\n"Plural-Forms: nplurals=2; plural=(n != 1);\\n"\n\n' + template_entries)
	catalog = P.parse('msgid ""\nmsgstr ""\n"Language: es\\n"\n"Plural-Forms: nplurals=2; plural=(n != 1);\\n"\n\n' + po_entries)
	return template, catalog


class CatalogMerge(unittest.TestCase):
	def test_update_adds_new_entries_empty_and_moves_removed_ones_to_the_end(self):
		template, catalog = make_catalogs(
			'#: scripts/client/a.gd\nmsgid "New"\nmsgstr ""\n\n#: scripts/client/a.gd\nmsgid "Kept"\nmsgstr ""\n',
			'# own\n#: old/path.gd\nmsgid "Kept"\nmsgstr "Conservada"\n\nmsgid "Removed"\nmsgstr "Quitada"\n',
		)
		merged = LP.merge(template, catalog)
		live = merged.live()
		self.assertEqual([e.msgid for e in live], ["New", "Kept"], "the order of the template")
		self.assertEqual((live[0].msgstr, live[1].msgstr), ("", "Conservada"))
		self.assertEqual(live[1].translator, ["own"], "the translator's comments are kept")
		self.assertEqual(live[1].refs, ["scripts/client/a.gd"], "references come from the template")
		self.assertEqual([e.msgid for e in merged.obsolete_entries()], ["Removed"])
		text = P.format_file(merged)
		self.assertIn('#~ msgid "Removed"', text)
		self.assertEqual(P.format_file(LP.merge(template, P.parse(text))), text, "update twice changes nothing")

	def test_update_gives_plural_entries_the_forms_of_the_header(self):
		template, catalog = make_catalogs('msgid "{n} day"\nmsgid_plural "{n} days"\nmsgstr[0] ""\nmsgstr[1] ""\n', "")
		self.assertEqual(LP.merge(template, catalog).live()[0].plural_strs, ["", ""])


class CatalogCheck(unittest.TestCase):
	def problems(self, template_entries: str, po_entries: str) -> list[str]:
		template, catalog = make_catalogs(template_entries, po_entries)
		return LP.check_catalog(template, catalog, "es.po")

	def test_a_complete_catalog_passes(self):
		self.assertEqual(self.problems('msgid "Hello {name}"\nmsgstr ""\n', 'msgid "Hello {name}"\nmsgstr "Hola {name}"\n'), [])

	def test_empty_fuzzy_missing_extra_and_obsolete_entries_fail(self):
		found = self.problems(
			'msgid "A"\nmsgstr ""\n\nmsgid "B"\nmsgstr ""\n\nmsgid "C"\nmsgstr ""\n',
			'msgid "A"\nmsgstr ""\n\n#, fuzzy\nmsgid "B"\nmsgstr "be"\n\nmsgid "Extra"\nmsgstr "x"\n\n#~ msgid "Old"\n#~ msgstr "viejo"\n',
		)
		text = "\n".join(found)
		for fragment in ("'A' is empty", "'B' is fuzzy", "'Extra' is not in the template", "'C' is missing", "obsolete entry 'Old'"):
			self.assertIn(fragment, text)

	def test_placeholders_and_bbcode_must_match(self):
		self.assertTrue(self.problems('msgid "Free {free} of {total}"\nmsgstr ""\n', 'msgid "Free {free} of {total}"\nmsgstr "Libres {libres} de {total}"\n'))
		self.assertTrue(self.problems('msgid "%d FPS"\nmsgstr ""\n', 'msgid "%d FPS"\nmsgstr "FPS"\n'))
		self.assertTrue(self.problems('msgid "[b]Bold[/b]"\nmsgstr ""\n', 'msgid "[b]Bold[/b]"\nmsgstr "Negrita"\n'))
		self.assertEqual(self.problems('msgid "[b]Bold[/b] {x}"\nmsgstr ""\n', 'msgid "[b]Bold[/b] {x}"\nmsgstr "{x} [b]Negrita[/b]"\n'), [])

	def test_the_number_of_plural_forms_must_match_the_header(self):
		found = self.problems(
			'msgid "{n} day"\nmsgid_plural "{n} days"\nmsgstr[0] ""\nmsgstr[1] ""\n',
			'msgid "{n} day"\nmsgid_plural "{n} days"\nmsgstr[0] "{n} dia"\n',
		)
		self.assertTrue(any("plural forms" in p for p in found))

	def test_msgids_that_look_spanish_are_found_unless_allowed(self):
		for spanish in ("Elige tu reino", "Dirección", "Salir", "Para el servidor", "¿Seguro?"):
			self.assertTrue(LP.looks_spanish(spanish), spanish)
		for english in ("Restore tab", "No limit", "Pick a realm to enter", "Vardheim", "{count} players", "Dexterity 5 points"):
			self.assertFalse(LP.looks_spanish(english), english)
		self.assertFalse(LP.looks_spanish("Vado Gris"))


if __name__ == "__main__":
	unittest.main()
