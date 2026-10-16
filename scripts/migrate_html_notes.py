#!/usr/bin/env python3
"""Preview or migrate Trace HTML notes to Markdown with archived originals.

Only documents linked to .trace/style.css are recognized. Other HTML files
are left alone. Use --apply --backup-dir <new directory> after quitting Trace.
"""

import argparse
from dataclasses import dataclass, field
from datetime import datetime, timezone
import hashlib
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import shutil
import tempfile


@dataclass
class Element:
    tag: str
    attrs: dict = field(default_factory=dict)
    children: list = field(default_factory=list)

    def find(self, tag):
        for child in self.children:
            if isinstance(child, Element):
                if child.tag == tag:
                    yield child
                yield from child.find(tag)


class NoteParser(HTMLParser):
    VOID_TAGS = {"br", "hr", "img", "meta", "link", "input", "wbr"}

    def __init__(self, source):
        super().__init__(convert_charrefs=True)
        self.root = Element("root")
        self.stack = [self.root]
        self.feed(source)
        self.close()

    def handle_starttag(self, tag, attrs):
        node = Element(tag, dict(attrs))
        self.stack[-1].children.append(node)
        if tag not in self.VOID_TAGS:
            self.stack.append(node)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        if tag not in self.VOID_TAGS:
            self.handle_endtag(tag)

    def handle_endtag(self, tag):
        # Old Trace documents can contain duplicate closing body/html tags.
        for index in range(len(self.stack) - 1, 0, -1):
            if self.stack[index].tag == tag:
                del self.stack[index:]
                break

    def handle_data(self, data):
        self.stack[-1].children.append(data)


def plain_text(node):
    if isinstance(node, str):
        return node
    return "".join(plain_text(child) for child in node.children)


def render_children(node):
    block_tags = {"p", "div", "ul", "ol", "pre", "blockquote", "hr", "time", "h1", "h2", "h3", "h4", "h5", "h6"}
    output = []
    for index, child in enumerate(node.children):
        if isinstance(child, str) and not child.strip():
            neighbors = node.children[max(0, index - 1):index] + node.children[index + 1:index + 2]
            if any(isinstance(neighbor, Element) and neighbor.tag in block_tags for neighbor in neighbors):
                continue
        output.append(render(child))
    return "".join(output)


def render(node):
    if isinstance(node, str):
        return node
    tag = node.tag
    if tag in {"script", "style", "iframe", "table", "video", "audio"}:
        raise ValueError(f"不支持的笔记内容：<{tag}>，原文件保持不变")
    if tag == "pre":
        text = plain_text(node).strip("\n")
        longest = max((len(m[0]) for m in re.finditer(r"`+", text)), default=0)
        fence = "`" * max(3, longest + 1)
        return f"\n\n{fence}\n{text}\n{fence}\n\n"
    if tag in {"ul", "ol"}:
        items = []
        number = int(node.attrs.get("start", "1"))
        for child in node.children:
            if isinstance(child, str) and not child.strip():
                continue
            if not isinstance(child, Element) or child.tag != "li":
                raise ValueError("列表结构无法转换，原文件保持不变")
            prefix = f"{number}. " if tag == "ol" else "- "
            body = render(child).strip().splitlines()
            items.append(prefix + (body[0] if body else ""))
            items.extend(" " * len(prefix) + line for line in body[1:])
            number += 1
        return "\n\n" + "\n".join(items) + "\n\n"
    if tag == "img":
        if not node.attrs.get("src"):
            raise ValueError("图片缺少路径，原文件保持不变")
        alt = node.attrs.get("alt", "image").replace("]", r"\]")
        return f"![{alt}](<{node.attrs['src']}>)"
    if tag == "br":
        return "\n"
    if tag == "hr":
        return "\n\n---\n\n"
    body = render_children(node)
    if tag in {"strong", "b"}:
        return f"**{body}**"
    if tag in {"em", "i"}:
        return f"*{body}*"
    if tag in {"del", "s", "strike"}:
        return f"~~{body}~~"
    if tag == "code":
        fence = "`" * (max((len(m[0]) for m in re.finditer(r"`+", body)), default=0) + 1)
        padding = " " if body.startswith("`") or body.endswith("`") else ""
        return f"{fence}{padding}{body}{padding}{fence}"
    if tag == "a":
        return f"[{body}](<{node.attrs['href']}>)" if node.attrs.get("href") else body
    if tag == "blockquote":
        return "\n\n" + "\n".join("> " + line if line else ">" for line in body.strip().splitlines()) + "\n\n"
    if re.fullmatch(r"h[1-6]", tag):
        return "\n\n" + "#" * int(tag[1]) + " " + body.strip() + "\n\n"
    if tag in {"p", "div"}:
        return "\n\n" + body.strip("\r\n") + "\n\n"
    if tag not in {"span", "li", "time"}:
        raise ValueError(f"不支持的笔记内容：<{tag}>，原文件保持不变")
    return body


def convert_html(source):
    root = NoteParser(source).root
    if not any(link.attrs.get("href", "").endswith(".trace/style.css") for link in root.find("link")):
        return None
    sections = list(root.find("section"))
    if not sections or any(not section.attrs.get("data-section") for section in sections):
        raise ValueError("Trace 日记缺少分区，原文件保持不变")
    output = []
    entry_count = 0
    for section in sections:
        title = section.attrs["data-section"].replace("\n", " ")
        output.append(f"# {title}")
        entries = []
        for card in section.children:
            if isinstance(card, str) and not card.strip():
                continue
            if isinstance(card, Element) and card.tag == "h2":
                continue
            if not isinstance(card, Element) or card.tag != "div" or card.attrs.get("class") != "card":
                raise ValueError("Trace 分区包含未知内容，原文件保持不变")
            times = list(card.find("time"))
            if not times or any(not plain_text(time).strip() for time in times):
                raise ValueError("笔记缺少时间，原文件保持不变")
            # Keep every timestamp, including multiple chunks in an appended card.
            entries.append(render_children(card).strip())
            entry_count += 1
        # HTML appended cards at the bottom; the Markdown writer appends to the
        # first entry. Put the newest card first so continuation stays correct.
        output.extend(reversed(entries))
    if not entry_count:
        raise ValueError("没有找到 Trace 笔记，原文件保持不变")
    return "\n\n".join(output) + "\n", entry_count


def clean_legacy_spans(source):
    """Remove only generated, full-line timestamp/marker spans outside fences."""
    result = []
    fence = None
    for line in source.splitlines(keepends=True):
        quoted = re.sub(r"^(?:> ?)+", "", line)
        opening = re.match(r"^ {0,3}(`{3,}|~{3,})(.*)", quoted)
        if opening:
            run, rest = opening.groups()
            if fence is None:
                fence = run
            elif run[0] == fence[0] and len(run) >= len(fence) and not rest.strip():
                fence = None
            result.append(line)
            continue
        if fence is not None:
            result.append(line)
            continue
        marker = re.fullmatch(r'(?P<prefix>> ?)\s*<span class="(?:trace|flashnote)-marker" style="display:none;">(?:trace|flashnote)-[^<]+</span>\s*', line)
        if marker:
            if result and re.fullmatch(r'> \[![^\n]+\]\s*', result[-1]):
                result.pop()
            continue
        time = re.fullmatch(r'(?P<prefix>> ?)\s*<span (?:class="(?:trace|flashnote)-time" )?style="color: var\(--text-muted\); font-size: 0\.86em;">(?P<time>\d{4}-\d{2}-\d{2} \d{2}:\d{2})</span>(?P<ending>\r?\n)?', line)
        result.append(time["prefix"] + time["time"] + (time["ending"] or "") if time else line)
    return "".join(result)


@dataclass
class Migration:
    source: Path
    target: Path
    original: bytes
    converted: bytes
    entries: int = 0


def plan_migrations(paths, clean_inline=False):
    candidates = set()
    for supplied in paths:
        path = Path(supplied).expanduser().absolute()
        if not path.exists():
            raise ValueError(f"路径不存在：{path}")
        candidates.update(path.rglob("*") if path.is_dir() else [path])
    plan = []
    for path in sorted(candidates):
        if path.is_symlink() or not path.is_file():
            continue
        suffix = path.suffix.lower()
        if suffix not in {".html", ".htm"} and not (clean_inline and suffix == ".md"):
            continue
        original = path.read_bytes()
        source = original.decode("utf-8-sig")
        if suffix == ".md":
            converted = clean_legacy_spans(source)
            if converted == source:
                continue
            plan.append(Migration(path, path, original, converted.encode("utf-8")))
        else:
            conversion = convert_html(source)
            if conversion is None:
                continue
            converted, entries = conversion
            plan.append(Migration(path, path.with_suffix(".md"), original, converted.encode("utf-8"), entries))
    validate_plan(plan)
    return plan


def validate_plan(plan):
    targets = set()
    for item in plan:
        if item.target in targets or (item.target != item.source and item.target.exists()):
            raise ValueError(f"Markdown 目标已存在，未覆盖：{item.target}")
        if item.source.read_bytes() != item.original:
            raise ValueError(f"预览后原文件发生变化，请重新预览：{item.source}")
        targets.add(item.target)


def apply_migrations(plan, backup_dir):
    validate_plan(plan)
    if not plan:
        return
    backup_dir = Path(backup_dir).expanduser().absolute()
    if any(backup_dir == item.source or backup_dir.is_relative_to(item.source.parent) for item in plan):
        raise ValueError("备份目录必须位于待迁移笔记目录之外")
    backup_dir.mkdir(parents=True, exist_ok=False)
    records = []
    for index, item in enumerate(plan, 1):
        archived = backup_dir / f"{index:03d}-{item.source.name}"
        shutil.copy2(item.source, archived)
        if archived.read_bytes() != item.original:
            raise ValueError(f"备份校验失败：{item.source}")
        records.append({
            "source": str(item.source), "target": str(item.target), "backup": str(archived),
            "original_sha256": hashlib.sha256(item.original).hexdigest(),
            "markdown_sha256": hashlib.sha256(item.converted).hexdigest(),
            "entries": item.entries,
        })
    manifest = {"created": datetime.now(timezone.utc).isoformat(), "tool": "Trace HTML to Markdown migration", "reason": "Archive original records before converting to Markdown", "files": records}
    (backup_dir / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    validate_plan(plan)
    for item, record in zip(plan, records):
        if item.target == item.source:
            descriptor, temporary = tempfile.mkstemp(dir=item.target.parent, prefix=".trace-migrate-")
            try:
                with os.fdopen(descriptor, "wb") as stream:
                    stream.write(item.converted)
                shutil.copystat(item.source, temporary)
                os.replace(temporary, item.target)
            finally:
                if os.path.exists(temporary):
                    os.unlink(temporary)
        else:
            with item.target.open("xb") as stream:
                stream.write(item.converted)
            shutil.copystat(item.source, item.target)
            if item.target.read_bytes() != item.converted:
                raise ValueError(f"写入校验失败，保留原 HTML：{item.target}")
            # Move originals into the archive; never discard them.
            item.source.replace(record["backup"])


def main():
    parser = argparse.ArgumentParser(description="将 Trace HTML 日记转为 Markdown；默认仅预览。迁移前请退出 Trace。")
    parser.add_argument("paths", nargs="+", type=Path, help="笔记文件或目录（递归）")
    parser.add_argument("--clean-inline", action="store_true", help="同时清理旧版 Trace/FlashNote 生成的 Markdown 内嵌样式")
    parser.add_argument("--apply", action="store_true", help="实际迁移，原文件归档到备份目录")
    parser.add_argument("--backup-dir", type=Path, help="新的备份目录（--apply 必填）")
    args = parser.parse_args()
    if args.apply and not args.backup_dir:
        parser.error("--apply 需要 --backup-dir")
    try:
        plan = plan_migrations(args.paths, args.clean_inline)
        for item in plan:
            print(f"{item.source} → {item.target}（{item.entries} 条记录）" if item.entries else f"清理旧样式：{item.source}")
        if args.apply:
            apply_migrations(plan, args.backup_dir)
        print(f"{'已迁移' if args.apply else '待迁移'} {len(plan)} 个文件，{sum(item.entries for item in plan)} 条 HTML 记录")
    except (OSError, ValueError) as error:
        parser.exit(1, f"迁移停止：{error}\n")


if __name__ == "__main__":
    main()
