# A merge, read in the glyph language

**Status:** partly built. `tools/mergeglyph/` exists and is read-only; the `git/` scope
is a proposal and is not in the pinned grammar of [GLYPH_LANGUAGE.md](../GLYPH_LANGUAGE.md).

## Why

On 4 Dec a join PR (#231, merge `62ac524f` of parents `d1facf57` "playtest" and
`d7245e6d` "main", merge base `0cae856d`) was prepared at real cost. Its tree was
byte-identical to main, because the playtest branch had already reached main as a squash
merge (#63). Commit counts said 138 commits were missing; the trees said nothing was. A
test that looked dropped, `test_gate_plant_uses_the_predicates_biome`, had been replaced
on main by `tests/quest_planting_smoke.gd`. So the tool speaks in this order: **tree
identity first, bras second, knots last.**

## The mapping

| Glyph idea | In a merge |
|---|---|
| scope (§1) | a branch head: `git/<name>@<first 4 hex of the commit>` |
| product scope | a merge: `git/A⊗B@<4 hex>`. The only place two branches are compared |
| register | one claim about the game |
| bra `⟨…\|` (§3) | a test: a question asked of the state. `def test_*` in `tests/*.py`; each `tests/*.gd` file is one whole unit |
| measured / forecast `~` / dark `?` (§6) | a test asks it on that head / resolved by reading, not run / no test asks it |
| `🟰` / `⚠` (§7, §8) | the two sides agree / disagree |
| tie `⌢` | files that knot for one cause: the same commit, or the same `#NNN` in commit subjects, on either side since the merge base |

Tests are read from the tree, never run, so a `✅` means "a test asks it", not "it passes".

## The one rule

Already in §6: one `?` makes a result `?`. For a merge: **it must not turn a measured
register dark.** A test on a parent and absent from the merge is a candidate lost question.
Before calling it dark the tool looks for a replacement, and says which kind it found:

- same function name elsewhere in the merge: `✅` (listed with `--all`);
- a test new to the merge that names the same source files or CamelCase symbols: `?~`.
  That is a guess, never a confident dark, and it does not fail the run;
- nothing: `?`. Exit code 1.

## Output

`python -m tools.mergeglyph <ours> <theirs> [--merge <commit>] [--names A B] [--all]`.
Without `--merge` it asks `git merge-tree --write-tree` for a trial merge (git 2.38+;
otherwise it says so and exits 2). Exit codes: 0 normally, 1 if a register went dark with
no replacement, 2 on usage or git errors.

The PR 231 join, from a real run (long lines trimmed with `…`):

```
git/playtest⊗main@62ac  🟰 main  tree identical, 0 files
  the join adds history only to main: it changes no file of main, and brings no content from playtest (merge commit). playtest's tree differs from it in 249 files; commit counts say nothing about that.
  content, not commits: playtest differs from the merge in 249 files, main in 0 files
  bras: playtest 913, main 1140, merge 1140  (✅ a test asks it; read from the tree, not run)
git/playtest⊗main@62ac  ⚠ ⟨test_gate_plant_uses_the_predicates_biome|  ✅₁ ?₂ → ?~  tests/test_owner_calls_2026_11_09.py::test_gate_plant_…; a guess: tests/test_reap_milk_route.py::test_refused_reap_records_milk_short_… names the same source (Guide, story_flags)
git/playtest⊗main@62ac  ⚠ |Guide⌢GuideFade⌢campaign⌢QuantumInstrument⌢story_flags⌢tutorial_arc⌢…⟩  <causes: #63, #75, #76, #77, #79, #80>
```

Read it plainly. The identity line is the finding: nothing to merge. The `?~` for
`test_gate_plant_…` is the honest limit of the heuristic: it did **not** find
`quest_planting_smoke.gd`, the real replacement, and offered a weak guess instead. The
tool flags it as a guess and leaves the call to a human. The knot line is the trial
merge's conflicts, tied by the issues that touched them; on a join that is already a
no-op, those conflicts are moot.

## `git/` as a fourth scope kind (proposal)

| Scope | Example | Its registers |
|---|---|---|
| git | `git/main@d724` | the claims its tests ask |
| product | `git/playtest⊗main@62ac` | two heads read together |

The `@tag` here is a commit's first four hex digits, not SHA-256 over pole pairs as in §1.
Whether that is the same kind of version, or a different tag rule, is part of the proposal.

## What the tool cannot see

- Whether a replacement test asks the *same question*. Source-name overlap is a guess, and
  the guess above shows it can be wrong. `?~` means "go and look", nothing stronger.
- Anything inside a `tests/*.gd` file. Each is one whole unit, so a deleted case inside a
  surviving file is invisible, and a `.gd` replacement is matched only by the sources it names.
- Tests outside `tests/` direct children, tests generated at run time, parametrized cases
  (one function counts once), and whether any test passes.
- Renamed files in the knot ties (they are read with renames off).
- It writes unreachable tree and blob objects when it makes a trial merge. It touches no
  ref, index or work tree.

## Not decided

- Whether this becomes a CI check on join PRs (and whether `?~` should warn or stay quiet).
- Whether `git/` joins the pinned grammar, or stays a tool-local notation.
- Whether `.gd` tests need a finer unit than the file.
