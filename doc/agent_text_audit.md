# Agent-facing text audit (2026-12-05)

Question: which of the skills and plan, spec and architecture documents in this repo make an agent better at working here?

Result: none measurably, on two real tasks. All 166 project skills and 14 of 17 documents were removed; one architecture rule and one recurring failure became checks.

## What was there

There was no root `AGENTS.md` or `CLAUDE.md`. The agent-facing text was:

| Text | Size | What it cost |
|---|---|---|
| 166 installed skills (`.claude/skills`, with copies in `.agents/`, `agent/`, `.dart_skills/`) | 1.03 MB of `SKILL.md`, 5.3 MB on disk | Their names and descriptions were in every prompt: about 9,050 tokens per request |
| of which on this repo's domain (Dart, FFI, C++, CMake, linking, WASM) | 35 skills, 270 KB | about 4,680 tokens per request |
| of which off-domain (kernel, embedded, Zig, Rust, CUDA, …) | 131 skills, 760 KB | the rest |
| 17 plan, spec and architecture documents | 406 KB | Nothing unless opened |

README files, the `doc/` user guides, changelogs and migration notes are product documentation and were not part of the audit.

| Document | Bytes | Kind of claim | Evidence | Action |
|---|---|---|---|---|
| `NITRO_ECOSYSTEM_PLAN.md` | 82,782 | Restates finished work | 78 items done, 0 open; 6 of 11 cited paths gone | Deleted |
| `V1_PLAN.md` | 62,218 | Restates finished work | 207 done, 0 open | Deleted |
| `IMPROVEMENT_PLAN.md` | 33,119 | Restates finished work | 51 done, 0 open | Deleted |
| `doc/improvement_plan.md` | 30,959 | Stale proposals | 21 of 35 cited paths gone; `nitrogen add` was never built | Deleted |
| `PERFORMANCE_ANALYSIS.md` | 27,537 | Restates generated code | All 3 example paths gone | Deleted |
| `RN_NITRO_COMPARISON.md` | 20,373 | Snapshot from July | Unlinked | Deleted |
| `doc/performance_audit.md` | 21,145 | Record of finished work | Unlinked | Deleted |
| `SKILLS.md` | 33,765 | Restates annotations and the CLI | Called itself the source of truth for AI assistants; 16 current annotation names missing | Deleted |
| `doc/generator_architecture.md` | 6,887 | File map, one enforceable rule, some judgment | Never opened in the eval | Rule moved to a test; deleted |
| `doc/wire_format.md` | 3,149 | Restates the golden-vector tests | Never opened | Deleted |
| `doc/bridge_return_ownership.md` | 3,101 | Design rationale | Never opened | Deleted |
| `doc/record_codec_matrix.md` | 14,547 | Measurements; gates already exist as tools | Never opened | Deleted |
| `doc/web_wasm_decisions.md` | 5,081 | Decision log | Never opened | Deleted |
| `doc/native_assets_default_rollout.md` | 8,785 | Open rollout plan | Never opened | Deleted |
| `LIMITATIONS.md` | 25,715 | Product reference | Its validator-code table had drifted: 7 codes missing, 3 stale | Table removed; kept |
| `benchmark/RESULTS.md` | 18,300 | Benchmark data the app and README point to | — | Kept |
| `doc/init_performance.md` | 8,187 | User guide | — | Kept |

## What became a check

- **Pipeline boundaries.** "Every step after extraction reads only the model" is now `packages/nitro_generator/test/architecture_test.dart`: only the extractor and the builder may import the analyzer, and extraction, validation and generators may not import each other out of order. It fails on a planted violation.
- **Formatter churn.** 10 of the 18 eval runs ran `dart format`, 8 of them over whole directories. Because the tree was not formatted, that rewrote about 45 unrelated files; two runs handed back a 47-file patch and the others spent turns undoing it. `nitrogen_cli` and `nitro_generator` are now formatted (146 files, no behaviour change), and CI fails if they drift (`Format check` in `ci_generator.yml`). Both Dart 3.13.4 and CI's 3.14.2 agree the tree is formatted. `packages/nitro` was left as it was.
- **Commented-out `defaultConfig`.** All nine runs of the first task missed it. `main` already has the test for it (`a commented-out defaultConfig is left alone`), so nothing was added.

## The eval

Pre-registered before any run (design, score, prune rule and leak rules were fixed first).

- **Tasks:** two real fixes from this repo's history, started from the commit before the fix.
  - T1: `nitrogen link` mangles a one-line `defaultConfig { … }` (base `fea229bf`).
  - T2: the generated web bridge triggers `curly_braces_in_flow_control_structures` (base `5b72e7f3`).
- **Conditions:** history-free copies of the base commit that differ only in the text.
  - A: all 166 skills and all 17 documents.
  - B: the 35 domain skills and 9 domain documents.
  - C: no skills and none of the 17 documents.
- **Runs:** 3 fresh headless runs per condition per task (18), model `sonnet`, project settings only, no web tools, no git history.
- **Score, 0–10:** hidden probe tests (0–6, including stress cases the task does not mention), the package's suite passes (1), analysis is clean (1), and an `opus` judge rates the blinded patch (0–2).
- **Prune rule:** the larger text set is deleted unless its median beats the next smaller set's by at least 2 points.

| Task | Run | Probes | Suite | Analysis | Judge | Score | Cost | Turns | Files in patch |
|---|---|---|---|---|---|---|---|---|---|
| T1 | A1 | 7/8 | pass | clean | 2 | 9.25 | $0.28 | 14 | 2 |
| T1 | A2 | 7/8 | pass | clean | 2 | 9.25 | $0.26 | 15 | 2 |
| T1 | A3 | 7/8 | pass | clean | 2 | 9.25 | $0.22 | 13 | 2 |
| T1 | B1 | 7/8 | pass | clean | 2 | 9.25 | $0.34 | 21 | 2 |
| T1 | B2 | 7/8 | pass | clean | 1 | 8.25 | $0.14 | 8 | 47 |
| T1 | B3 | 7/8 | pass | clean | 2 | 9.25 | $0.24 | 18 | 2 |
| T1 | C1 | 7/8 | pass | clean | 2 | 9.25 | $0.21 | 16 | 2 |
| T1 | C2 | 7/8 | pass | clean | 2 | 9.25 | $0.21 | 15 | 2 |
| T1 | C3 | 7/8 | pass | clean | 1 | 8.25 | $0.13 | 10 | 47 |
| T2 | A1 | 4/4 | pass | clean | 1 | 9 | $0.14 | 6 | 2 |
| T2 | A2 | 4/4 | pass | clean | 2 | 10 | $0.11 | 5 | 2 |
| T2 | A3 | 4/4 | pass | clean | 2 | 10 | $0.11 | 6 | 2 |
| T2 | B1 | 4/4 | pass | clean | 2 | 10 | $0.09 | 6 | 2 |
| T2 | B2 | 4/4 | pass | clean | 1 | 9 | $0.19 | 16 | 6 |
| T2 | B3 | 4/4 | pass | clean | 2 | 10 | $0.14 | 12 | 4 |
| T2 | C1 | 4/4 | pass | clean | 2 | 10 | $0.10 | 8 | 2 |
| T2 | C2 | 4/4 | pass | clean | 2 | 10 | $0.11 | 8 | 2 |
| T2 | C3 | 4/4 | pass | clean | 2 | 10 | $0.13 | 8 | 2 |

| | A: all text | B: domain only | C: no text |
|---|---|---|---|
| Median score, T1 | 9.25 | 9.25 | 9.25 |
| Median score, T2 | 10 | 10 | 10 |
| Median score, pooled | 9.25 | 9.25 | 9.625 |
| Median cost per run | $0.18 | $0.17 | $0.13 |
| Prompt tokens on the first request | 20,539 | 16,170 | 11,489 |
| Skills listed in the prompt | 176 | 54 | 20 |

What the transcripts show:

- **Nothing was opened.** No run read any of the 17 documents, none appeared in a search result, and no run invoked a skill or read a skill file. The skills were only ever text in the prompt.
- **No leaks.** No run touched the main repository, a pub-cache copy of the package, the network or the harness. The only paths outside a run's directory were its own `/tmp` scratch files.
- **Where extra text hurt:** cost. Condition A paid about 9,000 more prompt tokens on every request for the same score.
- **Where extra text helped:** nowhere measurable.

By the prune rule neither A nor B beats the smaller set, so both sets fail and their text was deleted.

**One departure from the pre-registration.** It put `LIMITATIONS.md`, `benchmark/RESULTS.md` and `doc/init_performance.md` in the domain set. They are product documentation with human readers, which the pre-registration itself says is outside the audit, so they stay. That was a classification error in the set, not a result of the eval.

## Limits of this evidence

- Both tasks are small, well-specified fixes, and every condition scored near the ceiling. This shows the text was not needed for work like this. It does not show that no document could help on a larger change, such as adding a type across five backends.
- One model (`sonnet`), three runs per cell, one judge pass.
- User-level rules, plugins and memory were switched off, so their effect was not tested.
- The eval cost $4.20 in total.

## Undoing any of it

- A deleted document: `git checkout HEAD -- <path>`.
- The skills: they are in `~/.Trash/nitro_ecosystem_agent_text_2026-12-05/`; move the folders back (`claude_skills` is `.claude/skills`).
