"""Read a merge in the glyph language. Python 3 stdlib only; git plumbing only.

Order of speech: tree identity first, bras (tests) second, knots (conflicts) last.
The tool never checks out, merges into the work tree, or commits. The one write it
makes is git merge-tree --write-tree, which stores unreachable tree/blob objects.
"""
from __future__ import annotations

import argparse
import math
import posixpath
import re
import subprocess
import sys
from collections import defaultdict
from dataclasses import dataclass, field

OK, DARK_EXIT, USAGE_EXIT = 0, 1, 2


class GitError(Exception):
    pass


class Repo:
    def __init__(self, path: str = "."):
        self.path = path
        self._blobs: dict[str, bytes] = {}

    def run(self, *args: str, ok=(0,), input: bytes | None = None) -> tuple[int, bytes]:
        env = {"GIT_OPTIONAL_LOCKS": "0"}
        import os
        p = subprocess.run(["git", "-c", "core.quotepath=false", *args], cwd=self.path,
                           input=input, capture_output=True, env={**os.environ, **env})
        if p.returncode not in ok:
            msg = p.stderr.decode("utf-8", "replace").strip() or f"exit {p.returncode}"
            raise GitError(f"git {' '.join(args[:2])}: {msg}")
        return p.returncode, p.stdout

    def out(self, *args: str, **kw) -> str:
        return self.run(*args, **kw)[1].decode("utf-8", "replace").strip()

    def commit(self, ref: str) -> str:
        return self.out("rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}")

    def tree(self, commit: str) -> str:
        return self.out("rev-parse", f"{commit}^{{tree}}")

    def merge_base(self, a: str, b: str) -> str | None:
        rc, out = self.run("merge-base", a, b, ok=(0, 1))
        return out.decode().strip() or None if rc == 0 else None

    def trial_merge(self, a: str, b: str) -> tuple[str, list[str]]:
        try:
            rc, out = self.run("merge-tree", "--write-tree", "--name-only", "--no-messages",
                               "-z", a, b, ok=(0, 1))
        except GitError as e:
            raise GitError(f"{e}\nthis git cannot do 'merge-tree --write-tree' (needs git 2.38+); "
                           "pass --merge <commit> to read an existing merge instead") from None
        parts = [p.decode("utf-8", "replace") for p in out.split(b"\0")]
        return parts[0].strip(), sorted({p for p in parts[1:] if p})

    def diff_files(self, tree_a: str, tree_b: str) -> list[str]:
        if tree_a == tree_b:
            return []
        out = self.run("diff-tree", "-r", "--name-only", "--no-renames", "-z", tree_a, tree_b)[1]
        return [p.decode("utf-8", "replace") for p in out.split(b"\0") if p]

    def blob_id(self, tree: str, path: str) -> str | None:
        rc, out = self.run("rev-parse", "--verify", "--quiet", f"{tree}:{path}", ok=(0, 1, 128))
        return out.decode().strip() if rc == 0 else None

    def blobs(self, oids: list[str]) -> dict[str, bytes]:
        need = [o for o in dict.fromkeys(oids) if o not in self._blobs]
        if need:
            data = self.run("cat-file", "--batch", input=("\n".join(need) + "\n").encode())[1]
            pos = 0
            for oid in need:
                nl = data.index(b"\n", pos)
                size = int(data[pos:nl].split()[2])
                self._blobs[oid] = data[nl + 1:nl + 1 + size]
                pos = nl + 1 + size + 1
        return {o: self._blobs[o] for o in oids}

    def tests_dir(self, tree: str) -> dict[str, str]:
        """path -> blob oid for the direct children of tests/."""
        out = self.run("ls-tree", "-z", tree, "tests/")[1]
        res = {}
        for ent in out.split(b"\0"):
            if not ent:
                continue
            meta, path = ent.decode("utf-8", "replace").split("\t", 1)
            mode, typ, oid = meta.split()
            if typ == "blob" and path.endswith((".py", ".gd")):
                res[path] = oid
        return res

    def source_stems(self, tree: str) -> set[str]:
        out = self.run("ls-tree", "-r", "--name-only", "-z", tree)[1]
        stems = set()
        for p in out.decode("utf-8", "replace").split("\0"):
            if p.endswith((".gd", ".py")) and not p.startswith("tests/"):
                stems.add(posixpath.basename(p).rsplit(".", 1)[0])
        return stems


# ---------------------------------------------------------------- bras

PATH_RE = re.compile(r"[A-Za-z0-9_./\\-]+\.(?:gd|py|tscn|json)\b")
SYM_RE = re.compile(r"\b[A-Z][a-z0-9]+(?:[A-Z][A-Za-z0-9]*)+\b")
DEF_RE = re.compile(r"^(\s*)(?:async\s+)?def (test_\w+)")


@dataclass
class Test:
    id: str
    label: str
    name: str | None
    mentions: set = field(default_factory=set)


def _mentions(text: str, stems: set[str]) -> set[str]:
    found = set()
    for m in PATH_RE.findall(text):
        found.add(posixpath.basename(m.replace("\\", "/")).rsplit(".", 1)[0])
    found.update(s for s in SYM_RE.findall(text) if s in stems)
    return found


def _py_tests(path: str, text: str, stems: set[str]) -> list[Test]:
    lines = text.splitlines()
    spans, i = [], 0
    while i < len(lines):
        m = DEF_RE.match(lines[i])
        if not m:
            i += 1
            continue
        indent, j = len(m.group(1)), i + 1
        while j < len(lines) and (not lines[j].strip() or len(lines[j]) - len(lines[j].lstrip()) > indent):
            j += 1
        spans.append((m.group(2), i, j))
        i = j
    inside = {k for _, a, b in spans for k in range(a, b)}
    module = _mentions("\n".join(l for k, l in enumerate(lines) if k not in inside), stems)
    return [Test(f"{path}::{n}", n, n, _mentions("\n".join(lines[a:b]), stems) | module)
            for n, a, b in spans]


def load_suite(repo: Repo, tree: str, stems: set[str]) -> dict[str, Test]:
    files = repo.tests_dir(tree)
    blobs = repo.blobs(list(files.values()))
    suite: dict[str, Test] = {}
    for path, oid in files.items():
        text = blobs[oid].decode("utf-8", "replace")
        if path.endswith(".py"):
            for t in _py_tests(path, text, stems):
                suite[t.id] = t
        else:
            suite[path] = Test(path, posixpath.basename(path).rsplit(".", 1)[0], None,
                               _mentions(text, stems))
    return suite


def _removing_commits(repo: Repo, base, side: str, lost: Test) -> dict[str, str]:
    """Files touched by the commits on `side` (since the merge base) that removed `lost`."""
    path = lost.id.split("::")[0]
    if lost.name:
        args = ["log", "--format=%H", f"-S{lost.name}", f"{base}..{side}", "--", path]
    else:
        args = ["log", "--format=%H", "--diff-filter=D", f"{base}..{side}", "--", path]
    touched: dict[str, str] = {}
    for sha in repo.out(*args).split()[:5]:
        for f in repo.out("show", "--name-only", "--no-renames", "--format=", sha).split("\n"):
            touched.setdefault(f.strip(), sha)
    return touched


def find_replacement(repo: Repo, lost: Test, held: set[int], merge: dict[str, Test],
                     parents: list[dict], commits: list[str], base):
    """('moved', test, why) same function name elsewhere;
    ('guess', test, why) specific evidence; ('weak', None, why) overlap only; None: no overlap.

    Evidence is weighted by inverse frequency across the merge's tests: a source file or
    symbol few tests mention counts for much, one every test mentions counts for nothing.
    A candidate added by the commit that removed the lost test outranks one that was not.
    A shared-evidence total below that of one unique mention (log N) is weak.
    """
    if lost.name:
        for t in sorted(merge.values(), key=lambda t: t.id):
            if t.name == lost.name and t.id != lost.id:
                return "moved", t, "same function name"
    old_held = set().union(*[set(parents[i]) for i in held]) if held else \
        set().union(*[set(p) for p in parents])
    own = posixpath.basename(lost.id.split("::")[0]).rsplit(".", 1)[0]
    need = lost.mentions - {own}
    n = len(merge)
    df: dict[str, int] = defaultdict(int)
    for t in merge.values():
        for m in t.mentions:
            df[m] += 1
    weight = lambda m: math.log(n / df[m]) if df[m] else math.log(max(n, 1))  # noqa: E731
    touched: dict[str, str] = {}
    if base:
        for i in (i for i in range(2) if i not in held):
            touched.update(_removing_commits(repo, base, commits[i], lost))
    best = None
    for t in merge.values():
        if t.id in old_held or t.id == lost.id:
            continue
        shared = need & t.mentions
        if not shared:
            continue
        sha = touched.get(t.id.split("::")[0])
        score = sum(weight(m) for m in shared)
        key = (1 if sha else 0, score, len(shared), t.id)
        if best is None or key > best[0]:
            best = (key, t, shared, sha, score)
    if best is None:
        return None
    _, t, shared, sha, score = best
    top = sorted(shared, key=lambda m: (weight(m), m), reverse=True)[:4]
    why = ("added by the commit that removed it, " + sha[:7] + "; " if sha else "") + \
        "shares " + ", ".join(top)
    if (sha and score > 1e-9) or score >= math.log(max(n, 2)) - 1e-9:
        return "guess", t, why
    return "weak", None, why


# ---------------------------------------------------------------- knots

def _side_log(repo: Repo, base: str | None, side: str):
    rng = f"{base}..{side}" if base else side
    out = repo.out("log", "--no-renames", "--name-only", "--format=%x00%H%x1f%s", rng)
    files, subj = defaultdict(set), {}
    for rec in out.split("\0"):
        if not rec.strip():
            continue
        head, _, rest = rec.partition("\n")
        sha, _, s = head.partition("\x1f")
        subj[sha] = s
        for f in rest.split("\n"):
            if f.strip():
                files[f.strip()].add(sha)
    return files, subj


def knots(repo: Repo, base, ours, theirs, conflicts):
    """Tie conflicted files that share a commit or an #NNN in subjects. -> [(files, causes)]"""
    keys: dict[str, set] = defaultdict(set)
    subjects: dict[str, str] = {}
    for side in (ours, theirs):
        files, subj = _side_log(repo, base, side)
        subjects.update(subj)
        for f in conflicts:
            for sha in files.get(f, ()):
                keys[f].add(sha)
                keys[f].update(f"#{n}" for n in re.findall(r"#(\d+)", subj[sha]))
    parent = {f: f for f in conflicts}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x
    owner: dict[str, str] = {}
    for f in conflicts:
        for k in keys[f]:
            if k in owner:
                parent[find(f)] = find(owner[k])
            else:
                owner[k] = f
    comps = defaultdict(list)
    for f in conflicts:
        comps[find(f)].append(f)
    result = []
    for members in comps.values():
        count = defaultdict(int)
        for f in members:
            for k in keys[f]:
                count[k] += 1
        need = 1 if len(members) == 1 else 2
        causes = [k for k, c in count.items() if c >= need]
        issues = sorted((k for k in causes if k.startswith("#")), key=lambda k: int(k[1:]))
        bare = sorted(k[:7] for k in causes if not k.startswith("#") and "#" not in subjects.get(k, ""))
        result.append((sorted(members), (issues + bare)[:6]))
    return sorted(result)


# ---------------------------------------------------------------- speech

def label(path: str) -> str:
    return posixpath.basename(path).rsplit(".", 1)[0]


def run(argv: list[str], out=None, err=None) -> int:
    out, err = out or sys.stdout, err or sys.stderr
    ap = argparse.ArgumentParser(prog="python -m tools.mergeglyph",
                                 description="Read a merge in the glyph language (read-only).")
    ap.add_argument("ours")
    ap.add_argument("theirs")
    ap.add_argument("--merge", help="read this existing merge commit instead of a trial merge")
    ap.add_argument("--names", nargs=2, metavar=("A", "B"), help="scope names for ours and theirs")
    ap.add_argument("--all", action="store_true", help="also speak of moved tests and same-change knots")
    ap.add_argument("--repo", default=".", help="repository path (default: current directory)")
    try:
        a = ap.parse_args(argv)
    except SystemExit as e:
        return USAGE_EXIT if e.code else OK
    name_a, name_b = a.names or (a.ours, a.theirs)
    repo = Repo(a.repo)
    try:
        ours, theirs = repo.commit(a.ours), repo.commit(a.theirs)
        if not ours or not theirs:
            raise GitError(f"cannot resolve {a.ours if not ours else a.theirs} to a commit")
        base = repo.merge_base(ours, theirs)
        t_a, t_b = repo.tree(ours), repo.tree(theirs)
        conflicts: list[str] = []
        if a.merge:
            mcommit = repo.commit(a.merge)
            if not mcommit:
                raise GitError(f"cannot resolve {a.merge} to a commit")
            m_tree, tag, how = repo.tree(mcommit), mcommit[:4], "merge commit"
            try:
                conflicts = repo.trial_merge(ours, theirs)[1]
            except GitError:
                conflicts = []
        else:
            m_tree, conflicts = repo.trial_merge(ours, theirs)
            tag, how = m_tree[:4], "trial merge, tag is the tree id"
        scope = f"git/{name_a}⊗{name_b}@{tag}"
        d_a, d_b = repo.diff_files(t_a, m_tree), repo.diff_files(t_b, m_tree)

        # 1. identity
        if m_tree == t_a and m_tree == t_b:
            print(f"{scope}  🟰 {name_a} = {name_b}  tree identical, 0 files", file=out)
        elif m_tree == t_a or m_tree == t_b:
            same, other, n_other = (name_a, name_b, len(d_b)) if m_tree == t_a else (name_b, name_a, len(d_a))
            print(f"{scope}  🟰 {same}  tree identical, 0 files", file=out)
            print(f"  the join adds history only to {same}: it changes no file of {same}, and brings no content "
                  f"from {other} ({how}). {other}'s tree differs from it in {n_other} files; "
                  "commit counts say nothing about that.", file=out)
        else:
            print(f"{scope}  ⚠ neither parent  merge tree differs from both", file=out)
        print(f"  content, not commits: {name_a} differs from the merge in {len(d_a)} files, "
              f"{name_b} in {len(d_b)} files", file=out)

        # 2. bras
        stems = set().union(*[repo.source_stems(t) for t in (t_a, t_b, m_tree)])
        s_a, s_b, s_m = (load_suite(repo, t, stems) for t in (t_a, t_b, m_tree))
        every = set(s_a) | set(s_b) | set(s_m)
        tests_stems = {label(i.split("::")[0]) for i in every}
        for s in (s_a, s_b, s_m):
            for t in s.values():
                t.mentions -= tests_stems
        print(f"  bras: {name_a} {len(s_a)}, {name_b} {len(s_b)}, merge {len(s_m)}  "
              "(✅ a test asks it; read from the tree, not run)", file=out)
        lost = sorted((set(s_a) | set(s_b)) - set(s_m))
        identical = m_tree in (t_a, t_b)
        if identical:
            # the merge changes no file of one parent, so it cannot lose a question or tie a
            # knot: what the other side has and the merge lacks belongs to the branch histories
            if lost:
                other = name_b if m_tree == t_a else name_a
                print(f"  {len(lost)} test(s) on {other} are absent from the merge; those differences "
                      "belong to the two branches' histories, not to this join"
                      + ("" if a.all else " (--all shows them in full)"), file=out)
            if not a.all:
                return OK
        dark, moved = 0, []
        for tid in lost:
            t = s_a.get(tid) or s_b[tid]
            held = {i for i, s in enumerate((s_a, s_b)) if tid in s}
            ra, rb = ("✅" if tid in s_a else "?"), ("✅" if tid in s_b else "?")
            rep = find_replacement(repo, t, held, s_m, [s_a, s_b], [ours, theirs], base)
            head = f"{scope}  ⚠ ⟨{t.label}|  {ra}₁ {rb}₂ → "
            if rep and rep[0] == "moved":
                moved.append(f"{scope}  🟰 ⟨{t.label}|  {ra}₁ {rb}₂ → ✅  moved to {rep[1].id}")
            elif rep and rep[0] == "weak":
                print(f"{head}?~  {tid}; no specific replacement found ({rep[2]} is all that overlaps)",
                      file=out)
            elif rep:
                print(f"{head}?~  {tid}; a guess: {rep[1].id} [{rep[2]}]", file=out)
            else:
                dark += 1
                print(f"{head}?  {tid}; nothing in the merge asks it", file=out)
        if moved:
            print(f"  {len(moved)} lost test(s) found again under the same name elsewhere"
                  + ("" if a.all else " (--all lists them)"), file=out)
            if a.all:
                for line in moved:
                    print(line, file=out)

        # 3. knots
        quiet = {f for f in conflicts if repo.blob_id(t_a, f) == repo.blob_id(t_b, f)}
        spoken = [f for f in conflicts if a.all or f not in quiet]
        for members, causes in knots(repo, base, ours, theirs, spoken):
            cause = ", ".join(causes) or "no commit found since the merge base"
            same = "  (same change on both sides)" if all(f in quiet for f in members) else ""
            print(f"{scope}  ⚠ |{'⌢'.join(label(f) for f in members)}⟩  <causes: {cause}>{same}",
                  file=out)
        return DARK_EXIT if dark and not identical else OK
    except GitError as e:
        print(f"mergeglyph: {e}", file=err)
        return USAGE_EXIT


def main(argv: list[str] | None = None) -> int:
    for s in (sys.stdout, sys.stderr):
        if hasattr(s, "reconfigure"):
            s.reconfigure(encoding="utf-8", errors="replace")
    return run(sys.argv[1:] if argv is None else argv)
