"""Exercise the optional Web-Slim support link with a shell fixture and Node."""

import configparser
from html import escape
from html.parser import HTMLParser
import json
import re
import shutil
import subprocess

import pytest

from conftest import ROOT, read_source


TEST_URL = "https://support.example.invalid/tip"


class ShellMarkup(HTMLParser):
    def __init__(self):
        super().__init__()
        self.setting = None
        self.anchors = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "meta" and attrs.get("name") == "SW_TIP_JAR_URL":
            self.setting = attrs.get("content", "")
        if tag == "a":
            self.anchors.append(attrs)


def test_web_slim_default_has_no_tip_url():
    presets = configparser.ConfigParser(interpolation=None)
    presets.read(ROOT / "export_presets.cfg", encoding="utf-8")
    preset = next(section for section in presets if presets[section].get("name") == '"Web-Slim"')
    options = presets[f"{preset}.options"]
    assert options["html/custom_html_shell"] == '"res://web/spacewheat_shell.html"'
    assert options["html/head_include"] == '""'

    shell = read_source("web/spacewheat_shell.html").replace("$GODOT_HEAD_INCLUDE", "")
    markup = ShellMarkup()
    markup.feed(shell)
    assert markup.setting is None
    assert not markup.anchors
    assert "support.example.invalid" not in shell


@pytest.mark.parametrize(
    ("value", "expected"),
    [
        (None, None),
        ("", None),
        (TEST_URL, TEST_URL),
        ("http://support.example.invalid/tip", None),
        ("javascript:alert(1)", None),
        ("https://", None),
    ],
)
def test_shell_support_link(value, expected):
    node = shutil.which("node")
    if node is None:
        pytest.skip("Node.js is required to run the shell JavaScript")
    head = "" if value is None else f'<meta name="SW_TIP_JAR_URL" content="{escape(value)}">'
    shell = read_source("web/spacewheat_shell.html").replace("$GODOT_HEAD_INCLUDE", head)
    markup = ShellMarkup()
    markup.feed(shell)
    script = re.search(r'<script id="support-link">(.*?)</script>', shell, re.DOTALL)
    assert script is not None

    # Execute the shell script with the fixture's meta element and record
    # anything added to the body. Node supplies the browser-compatible URL API.
    dom = """
const { strict: assert } = require('node:assert');
const setting = JSON.parse(process.argv[2]);
function element(tag) {
    return { tag, children: [], appendChild(child) { this.children.push(child); } };
}
const document = {
    body: element('body'),
    createElement: element,
    querySelector(selector) {
        assert.equal(selector, 'meta[name="SW_TIP_JAR_URL"]');
        return setting === null ? null : { content: setting };
    },
};
"""
    result = subprocess.run(
        [node, "-", json.dumps(markup.setting)],
        input=dom + script.group(1) + "\nconsole.log(JSON.stringify(document.body.children));",
        capture_output=True,
        text=True,
        check=True,
        timeout=10,
    )
    added = json.loads(result.stdout)
    if expected is None:
        assert added == []
    else:
        (footer,) = added
        assert footer["tag"] == "footer"
        assert footer["children"] == [{
            "tag": "a",
            "children": [],
            "textContent": "Support the developer",
            "href": expected,
            "target": "_blank",
            "rel": "noopener noreferrer",
        }]
