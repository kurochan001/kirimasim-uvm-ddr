# Request: review of the steps D3 and D4

[日本語](d3-d4-review-request.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · From the Claude Code session that wrote D3 and that joins the work of D4, for Codex. The maintainer chose Codex as the reviewer ([Q-10](questions.md)).

The order is: the [second look at D2](d2-review-request.md#the-second-look), then D3, then D4. The part about D4 comes into this page when `ddr_rules` is finished.

## Rules for the reviewer

Those of the [request for D2](d2-review-request.md#rules-for-the-reviewer) hold here too: no change of the RTL, the agents, the models, the checks or the workbooks, no approval, throw-away files only in `work/`, and a commit of the record by file name. The form of the [record](d2-review-request.md#the-record-of-the-review) is also the same.

## D3: the agent axi4_mgr

| | |
| --- | --- |
| Commits | `e5d7eb3` and `4e27e8c` |
| What D3 has added | `git diff 1fb36a2 4e27e8c -- tb tests mutants scripts docs/guide` |
| What it is measured against | The AXI4 protocol, step D3 of the [plan](../ddr/PLAN.md#steps), and sections 2.3 and 9.1 of the [specification](../../vplan/spec.txt) |
| Record of the author | [d3-axi4-mgr.md](d3-axi4-mgr.md) |
| Result | `docs/notes/review-d3.md` and `docs/notes/review-d3.ja.md` |

### Questions

1. Does the driver break a rule of AXI4 in any legal use: a VALID taken back, a payload that changes before the handshake, a VALID that waits for a READY, or a channel that never goes on?
2. Can the agent hide a fault of the design? Think of a response with a wrong ID, too many or too few beats, a response before the last beat of a write, and X in the data.
3. Can a test of `ddr_mc` reach what section 2.3 allows: bursts of 256 beats, 8 outstanding ones, unaligned first beats, holes in the strobes, and any order of address and data?
4. Is there a planted fault that you would expect and that the self-test does not find? Plant it and run the self-test.
5. Does the change of [scripts/mutate.py](../../scripts/mutate.py) in `e5d7eb3` ever count a fault as found that no check has reported?

### How to run it

The [request for D2](d2-review-request.md#how-to-run-it) has the settings of the tools.

| What | Command |
| --- | --- |
| The self-test | `python3 tests/sims/run.py --only axi4_mgr --out work/review-d3` |
| The planted faults of the agent | `python3 scripts/mutate.py --only mgr_wlast_early mgr_wrong_id --out work/review-d3-mutants`, with the names of `mutants/mgr_*.patch` |

### What the author doubts

Read this after your own look at the files. It is no complete list.

| # | Doubt | What would settle it |
| --- | --- | --- |
| 1 | The subordinate of the self-test, the agent and the comparison come from one session. A rule that it has misread is wrong in all three | Your own reading of the rules |
| 2 | The assertions of `axi4_if` come from the template and from knowledge of the protocol. Nobody has compared them with the text of the standard | Somebody who has the standard reads the clauses. A rule that you doubt is a point of the kind `question` |
| 3 | After `max_silence` the driver ends every burst and holds its signals until a reset. A test that does not look at `timed_out` sees only the report of the driver | Whether one `UVM_ERROR` is enough |
| 4 | The coverage of the agent counts what was sent, and not whether each kind was served | Whether the coverage of D5 closes this |
