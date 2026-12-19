#!/usr/bin/env python3
"""Publish a simple Markdown file as a Telegraph page (reads better on a phone than an .md attachment).

Usage: telegraph.py FILE.md [--edit PATH]

Supports: '# title' (first line), '## h3', '### h4', '- list', '> quote', **bold**, paragraphs.
Prints the page URL. The Telegraph account token is created on first use and stored in
.telegraph.json next to the assistant (override with TELEGRAPH_TOKEN_FILE).
The author name comes from TELEGRAPH_AUTHOR (default: Assistant).

Telegraph pages are PUBLIC to anyone with the link. Do not publish anything sensitive.
"""
import json
import os
import re
import sys
import urllib.parse
import urllib.request

API = "https://api.telegra.ph/"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOKEN_FILE = os.environ.get("TELEGRAPH_TOKEN_FILE") or os.path.join(ROOT, ".telegraph.json")
AUTHOR = os.environ.get("TELEGRAPH_AUTHOR") or "Assistant"


def call(method, **params):
    data = urllib.parse.urlencode(
        {k: json.dumps(v, ensure_ascii=False) if isinstance(v, (list, dict)) else v for k, v in params.items()}
    ).encode()
    with urllib.request.urlopen(API + method, data=data, timeout=30) as r:
        res = json.load(r)
    if not res.get("ok"):
        sys.exit(f"Telegraph error: {res}")
    return res["result"]


def token():
    if os.path.exists(TOKEN_FILE):
        with open(TOKEN_FILE) as f:
            return json.load(f)["access_token"]
    acc = call("createAccount", short_name=AUTHOR[:32], author_name=AUTHOR)
    fd = os.open(TOKEN_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(acc, f)
    return acc["access_token"]


def inline(text):
    out = []
    for i, part in enumerate(re.split(r"\*\*(.+?)\*\*", text)):
        if not part:
            continue
        out.append({"tag": "strong", "children": [part]} if i % 2 else part)
    return out


def convert(md):
    lines = md.splitlines()
    title = "Untitled"
    if lines and lines[0].startswith("# "):
        title, lines = lines[0][2:].strip(), lines[1:]
    nodes, ul, para = [], None, []

    def flush():
        nonlocal ul, para
        if para:
            nodes.append({"tag": "p", "children": inline(" ".join(para))})
            para = []
        if ul is not None:
            nodes.append({"tag": "ul", "children": ul})
            ul = None

    for raw in lines:
        line = raw.strip()
        if not line:
            flush()
        elif line.startswith("### "):
            flush()
            nodes.append({"tag": "h4", "children": inline(line[4:])})
        elif line.startswith("## "):
            flush()
            nodes.append({"tag": "h3", "children": inline(line[3:])})
        elif line.startswith("- "):
            if para:
                nodes.append({"tag": "p", "children": inline(" ".join(para))})
                para = []
            ul = ul if ul is not None else []
            ul.append({"tag": "li", "children": inline(line[2:])})
        elif line.startswith("> "):
            flush()
            nodes.append({"tag": "blockquote", "children": inline(line[2:])})
        else:
            if ul is not None:
                flush()
            para.append(line)
    flush()
    return title, nodes


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    with open(sys.argv[1], encoding="utf-8") as f:
        title, nodes = convert(f.read())
    tok = token()
    if "--edit" in sys.argv:
        path = sys.argv[sys.argv.index("--edit") + 1]
        page = call("editPage", access_token=tok, path=path, title=title, content=nodes, author_name=AUTHOR)
    else:
        page = call("createPage", access_token=tok, title=title, content=nodes, author_name=AUTHOR)
    print(page["url"])


if __name__ == "__main__":
    main()
