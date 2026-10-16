import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest


spec = importlib.util.spec_from_file_location("migrate_html_notes", Path(__file__).parents[1] / "migrate_html_notes.py")
migration = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = migration
spec.loader.exec_module(migration)


def document(body):
    return '<!DOCTYPE html><html><head><link rel="stylesheet" href="../.trace/style.css"></head><body><h1>2026-10-16</h1>' + body + '</body></html>'


def section(body, title="Note"):
    return f'<section data-section="{title}"><h2>{title}</h2>{body}</section>'


def card(body, timestamp="2026-10-16 12:30"):
    return f'<div class="card">{body}\n<time>{timestamp}</time>\n</div>'


class ConversionTests(unittest.TestCase):
    def test_preserves_sections_raw_markdown_entities_and_every_timestamp(self):
        body = '<p>中文 &amp; English\n\n![image](assets/picture.png)\n**原有 Markdown**</p>'
        source = document(section(card(body) + card('<p>第二条</p>', "2026-10-16 12:31")) + section(card('<p>链接</p>'), "Link"))
        result, count = migration.convert_html(source)
        self.assertEqual(count, 3)
        self.assertTrue(result.startswith("# Note\n\n"))
        self.assertIn("中文 & English\n\n![image](assets/picture.png)\n**原有 Markdown**", result)
        self.assertIn("# Link\n\n", result)
        self.assertEqual(result.count("2026-10-16 12:30"), 2)
        self.assertLess(result.index("第二条"), result.index("**原有 Markdown**"))
        self.assertNotIn("<", result)

    def test_converts_rich_text_lists_links_images_and_code(self):
        rich = '<p><strong>标题</strong> <em>强调</em> <a href="https://example.com/a?q=1&amp;b=2">链接</a></p><ul><li>条目 <strong>一</strong></li><li>条目二<ul><li>子条目</li></ul></li></ul><ol start="3"><li>第三项</li></ol><blockquote><p>引用</p></blockquote><pre><code>let text = "```"\nnext()</code></pre><p><img src="assets/a b.png" alt="截图"></p>'
        result, _ = migration.convert_html(document(section(card(rich))))
        for expected in ["**标题** *强调*", "[链接](<https://example.com/a?q=1&b=2>)", "- 条目 **一**", "  - 子条目", "3. 第三项", "> 引用", '````\nlet text = "```"\nnext()\n````', "![截图](<assets/a b.png>)"]:
            self.assertIn(expected, result)

    def test_preserves_appended_card_chunks_and_tolerates_duplicate_document_end(self):
        chunks = '<p>首条</p><time>2026-10-16 10:00</time><hr class="separator"><p>续写</p>'
        result, count = migration.convert_html(document(section(card(chunks))) + '</body></html>')
        self.assertEqual(count, 1)
        self.assertIn("\n\n---\n\n", result)
        self.assertIn("2026-10-16 10:00", result)
        self.assertIn("2026-10-16 12:30", result)

    def test_leaves_unrelated_html_alone_and_rejects_unsupported_note_content(self):
        self.assertIsNone(migration.convert_html('<html><div class="card">看板</div></html>'))
        for body in ['<table><tr><td>不可丢失</td></tr></table>', '<script>code()</script>', '<custom>未知元素</custom>']:
            with self.subTest(body=body), self.assertRaises(ValueError):
                migration.convert_html(document(section(card(body))))
        with self.assertRaises(ValueError):
            migration.convert_html(document(section('<div class="card"><p>没有时间</p></div>')))

    def test_cleans_only_legacy_spans_and_keeps_html_code_samples(self):
        legacy = '> [!quote|trace-notion]\r\n> <span class="trace-marker" style="display:none;">trace-notion</span>\r\n> 正文\r\n> <span class="trace-time" style="color: var(--text-muted); font-size: 0.86em;">2026-10-16 12:30</span>\r\n'
        example = '```html\n' + legacy + '```\n<span class="custom">保留</span>\n'
        self.assertEqual(migration.clean_legacy_spans(legacy + example), '> 正文\r\n> 2026-10-16 12:30\r\n' + example)
        flashnote = legacy.replace("trace-", "flashnote-")
        self.assertEqual(migration.clean_legacy_spans(flashnote), '> 正文\r\n> 2026-10-16 12:30\r\n')

    def test_keeps_spaces_between_inline_elements_in_lists_and_wrappers(self):
        source = document(section(card('<ul><li><strong>第一项</strong> <em>说明</em></li></ul><div><strong>两个</strong> <strong>词语</strong></div>')))
        result, _ = migration.convert_html(source)
        self.assertIn("- **第一项** *说明*", result)
        self.assertIn("**两个** **词语**", result)


class FileMigrationTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.notes = self.root / "Daily"
        self.notes.mkdir()
        self.source = self.notes / "今日.html"
        self.source.write_text(document(section(card('<p>正文 &amp; ![image](assets/a.png)</p>'))), encoding="utf-8")
        self.backup = self.root / "Archive" / "migration"

    def test_preview_does_not_mutate_and_apply_archives_original_then_is_idempotent(self):
        original = self.source.read_bytes()
        plan = migration.plan_migrations([self.notes, self.source])
        self.assertEqual(len(plan), 1)
        self.assertEqual(self.source.read_bytes(), original)
        self.assertFalse(self.source.with_suffix(".md").exists())
        migration.apply_migrations(plan, self.backup)
        self.assertFalse(self.source.exists())
        self.assertEqual((self.backup / "001-今日.html").read_bytes(), original)
        self.assertEqual(self.source.with_suffix(".md").read_bytes(), plan[0].converted)
        self.assertTrue((self.backup / "manifest.json").exists())
        self.assertEqual(migration.plan_migrations([self.notes], clean_inline=True), [])

    def test_collision_preserves_both_files(self):
        target = self.source.with_suffix(".md")
        target.write_text("已有日记", encoding="utf-8")
        with self.assertRaises(ValueError):
            migration.plan_migrations([self.notes])
        self.assertTrue(self.source.exists())
        self.assertEqual(target.read_text(encoding="utf-8"), "已有日记")
        self.assertFalse(self.backup.exists())

    def test_changed_source_aborts_before_backups_or_writes(self):
        plan = migration.plan_migrations([self.notes])
        self.source.write_text("新增内容", encoding="utf-8")
        with self.assertRaises(ValueError):
            migration.apply_migrations(plan, self.backup)
        self.assertEqual(self.source.read_text(encoding="utf-8"), "新增内容")
        self.assertFalse(self.source.with_suffix(".md").exists())
        self.assertFalse(self.backup.exists())

    def test_two_html_extensions_cannot_target_the_same_markdown_file(self):
        self.source.with_suffix(".htm").write_bytes(self.source.read_bytes())
        with self.assertRaises(ValueError):
            migration.plan_migrations([self.notes])

    def test_inline_cleanup_keeps_original_backup_and_preserves_plain_markdown(self):
        note = self.notes / "旧日记.md"
        original = '> 正文\n> <span style="color: var(--text-muted); font-size: 0.86em;">2026-10-16 12:30</span>\n'
        note.write_text(original, encoding="utf-8")
        plan = migration.plan_migrations([note], clean_inline=True)
        migration.apply_migrations(plan, self.backup)
        self.assertEqual(note.read_text(encoding="utf-8"), '> 正文\n> 2026-10-16 12:30\n')
        self.assertEqual((self.backup / "001-旧日记.md").read_text(encoding="utf-8"), original)
        self.assertEqual(migration.plan_migrations([note], clean_inline=True), [])

    def test_skips_symlink_and_unrelated_dashboard(self):
        link = self.notes / "链接.html"
        link.symlink_to(self.source)
        dashboard = self.notes / "行动看板.html"
        dashboard.write_text('<html><h1>看板</h1></html>', encoding="utf-8")
        self.assertEqual([item.source for item in migration.plan_migrations([self.notes])], [self.source])


if __name__ == "__main__":
    unittest.main()
