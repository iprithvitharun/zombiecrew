#!/usr/bin/env python3
"""Builds the website into a folder, ready to deploy (D41).

Copies site/ and fills in the releases from CHANGELOG.md: every release on changelog/index.html,
the newest on the home page. With --notes VERSION it prints that release's notes as Markdown
instead, for the GitHub release.

    python3 scripts/build-site.py OUT_DIR
    python3 scripts/build-site.py --notes 0.1.1
"""
import html
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SITE = ROOT / "site"
CHANGELOG = ROOT / "CHANGELOG.md"
HEADING = re.compile(r"^## (\d+\.\d+\.\d+) · (.+)$")


def releases():
    """[(version, date, [markdown lines])], newest first, as the file lists them."""
    found, current = [], None
    for line in CHANGELOG.read_text(encoding="utf-8").splitlines():
        match = HEADING.match(line)
        if match:
            current = (match.group(1), match.group(2).strip(), [])
            found.append(current)
        elif line.strip() == "## Unreleased":
            # Notes collecting for the next release: not published until renamed '## 1.2.3 · DATE'.
            current = None
        elif line.startswith("## "):
            sys.exit(f"CHANGELOG.md: write release headings as '## 1.2.3 · 16 Dec 2026', not '{line}'")
        elif current:
            current[2].append(line)
    if not found:
        sys.exit("CHANGELOG.md has no releases.")
    return found


def inline(text):
    """Escapes the text, then turns `code` and **bold** into HTML."""
    out = []
    for i, part in enumerate(text.split("`")):
        if i % 2:
            out.append(f"<code>{html.escape(part)}</code>")
        else:
            out.append(re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", html.escape(part)))
    return "".join(out)


def body(lines):
    """Paragraphs, ### subheadings and - lists: all the Markdown the changelog uses."""
    out, in_list = [], False
    for line in lines + [""]:
        if line.startswith("- "):
            if not in_list:
                out.append("<ul>")
                in_list = True
            out.append(f"<li>{inline(line[2:].strip())}</li>")
            continue
        if in_list:
            out.append("</ul>")
            in_list = False
        if line.startswith("### "):
            out.append(f"<h4>{inline(line[4:].strip())}</h4>")
        elif line.strip():
            out.append(f"<p>{inline(line.strip())}</p>")
    return "\n".join(out)


def release_html(version, date, lines, level):
    return (f'<article class="release" id="v{version}">\n'
            f'<div class="release-head"><{level}>v{version}</{level}><time>{html.escape(date)}</time></div>\n'
            f"{body(lines)}\n</article>")


def fill(page, marker, content):
    text = page.read_text(encoding="utf-8")
    if text.count(marker) != 1:
        sys.exit(f"{page} needs exactly one {marker}")
    page.write_text(text.replace(marker, content), encoding="utf-8")


def build(out):
    all_releases = releases()
    if out.exists():
        shutil.rmtree(out)
    shutil.copytree(SITE, out, ignore=shutil.ignore_patterns(".DS_Store"))
    fill(out / "changelog" / "index.html", "<!-- changelog -->",
         "\n".join(release_html(v, d, lines, "h2") for v, d, lines in all_releases))
    v, d, lines = all_releases[0]
    fill(out / "index.html", "<!-- latest -->", release_html(v, d, lines, "h3"))
    print(f"Built the site in {out} (latest v{v})")


def notes(version):
    for v, _, lines in releases():
        if v == version:
            print("\n".join(lines).strip())
            return
    sys.exit(f"CHANGELOG.md has no section for {version}. Add '## {version} · DATE' first.")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--notes":
        notes(sys.argv[2])
    elif len(sys.argv) == 2:
        build(Path(sys.argv[1]).resolve())
    else:
        sys.exit(__doc__)
