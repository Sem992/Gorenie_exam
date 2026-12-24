#!/usr/bin/env python3
"""Parse every inline JavaScript block in index.html with Node's syntax checker."""
from html.parser import HTMLParser
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]

class InlineScripts(HTMLParser):
    def __init__(self):
        super().__init__()
        self.in_script = False
        self.external = False
        self.parts = []
        self.scripts = []

    def handle_starttag(self, tag, attrs):
        if tag.lower() == "script":
            self.in_script = True
            self.external = any(k.lower() == "src" for k, _ in attrs)
            self.parts = []

    def handle_data(self, data):
        if self.in_script and not self.external:
            self.parts.append(data)

    def handle_endtag(self, tag):
        if tag.lower() == "script" and self.in_script:
            if not self.external and "".join(self.parts).strip():
                self.scripts.append("".join(self.parts))
            self.in_script = False
            self.external = False
            self.parts = []

html = (ROOT / "index.html").read_text(encoding="utf-8")
parser = InlineScripts()
parser.feed(html)
if not parser.scripts:
    raise SystemExit("No inline JavaScript blocks found")
for i, source in enumerate(parser.scripts, 1):
    result = subprocess.run(
        ["node", "--check"],
        input=source,
        text=True,
        capture_output=True,
    )
    if result.returncode:
        sys.stderr.write(f"Inline script #{i} has a syntax error:\n{result.stderr}")
        raise SystemExit(result.returncode)
print(f"Inline JavaScript: PASS ({len(parser.scripts)} script block(s))")
