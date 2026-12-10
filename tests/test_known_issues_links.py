"""Check the published issue list's local Markdown links and source citations."""

import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
KNOWN_ISSUES = ROOT / "docs" / "KNOWN_ISSUES.md"


def test_known_issues_source_links_resolve():
    content = KNOWN_ISSUES.read_text(encoding="utf-8")
    for citation in set(re.findall(r"`(docs/[^`]+\.md)`", content)):
        assert (ROOT / citation).is_file(), citation

    for link in re.findall(r"\]\(([^()\s]+)\)", content):
        if "://" in link:
            continue
        path, _, fragment = link.partition("#")
        target = KNOWN_ISSUES.parent / path if path else KNOWN_ISSUES
        assert target.is_file(), link
        if fragment:
            headings = re.findall(r"^#{1,6} (.+)$", target.read_text(encoding="utf-8"), re.M)
            anchors = {re.sub(r"[^\w -]", "", heading.lower()).replace(" ", "-")
                       for heading in headings}
            assert fragment in anchors, link
