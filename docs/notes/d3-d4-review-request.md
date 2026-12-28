# Request: review of the steps D3 and D4

[日本語](d3-d4-review-request.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · From the Claude Code session that wrote D3 and that joins the work of D4, for Codex. The maintainer chose Codex as the reviewer ([Q-10](questions.md)).

The order is: the [second look at D2](d2-review-request.md#the-second-look), then D3, then D4. The checker `ddr_rules` still changes with the answers to Q-11 and Q-13 of the [questions](questions.md). A commit of its own will bring this, so it need not hold up the review.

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

## D4: the models and the checker ddr_rules

| | |
| --- | --- |
| Commits | `57b555f` to `9a7bab7`, those whose files stand in `tb/ddr/`, `tests/sims/ddr/` and `mutants/` |
| What D4 has added | `git diff e13b659 9a7bab7 -- tb/ddr tests mutants scripts` |
| What it is measured against | The [specification](../../vplan/spec.txt), sections 2.4, 3, 5.1 to 5.3, 5.6 to 5.8, 9.1 and 9.3, and the two public documents that section 5.3 names |
| Records of the authors | [d4-model.md](d4-model.md) and [d4-rules.md](d4-rules.md) |
| Result | `docs/notes/review-d4.md` and `docs/notes/review-d4.ja.md` |

The session that writes this page has written the RTL. It has read neither the models nor the checker, so it can say nothing about their code.

### Questions

1. Is there a misreading that all sessions share? The RTL, the models, the checker and the specification come from one AI model, and the maintainer accepts D4 as separate work on the condition that the review looks for this ([Q-09](questions.md)). Read each clause for yourself first, and then compare the RTL, the models and the checker with your reading. The sections 5.3, 5.7 and 5.8 matter most.
2. Do both records say what their session has seen, and does any of it make the work less independent? The model session has read the record of the [trials of D0](d0-trials.md), whose session had read the generated RTL of another controller, and took the form of the pages from it. It has not opened the files of the trials.
3. Does the checker report each violation of a row of section 5.7, for each pair of phases, at the registers and at the pins, and does it stay silent at the exact limit?
4. Can the model of the DRAM answer a wrong READ with right data? Think of a wrong row, bank, latency, burst order, mask or byte lane, and of data that was never written.
5. Is a wrong design possible that neither the models, nor the checker, nor the comparison of the data would find? Write it down, so that D5 can close the gap.

### How to run it

| What | Command |
| --- | --- |
| The models | `python3 tests/sims/run.py --only ddr_dram ddr_dram_2400 ddr_dram_reports ddr_phy ddr_phy_2400 ddr_phy_reports --out work/review-d4-models` |
| The monitors and the checker | `python3 tests/sims/run.py --only ddr_mon ddr_rules_limits ddr_rules_state ddr_rules_start ddr_rules_refresh ddr_rules_random --out work/review-d4-rules` |
| One planted bug, with a name from `mutants/` | `python3 scripts/mutate.py --only ddr_rules_tfaw_three --out work/review-d4-mutant` |

### What the authors doubt

Read this after your own look at the files. The sections "Not confirmed" of both records have more.

| # | Doubt | What would settle it |
| --- | --- | --- |
| 1 | The models know only the mode register values of section 5.3 for the two speeds: CL 11 and 17, CWL 9 and 12 | Whether D5 and D6 need others |
| 2 | The model of the DRAM checks no limit of time. Only `ddr_rules` does | A comparison of the list of its rules with section 5.7 |
| 3 | Neither part checks the 40 cycles and the urgency of section 5.8, nor CL and CWL of the registers against the mode registers | Whether the bench of D5 takes this over |
| 4 | The checker does not look at the data and the strobes at the pins | Whether the model of the DRAM and the scoreboard see every wrong one |
| 5 | The authors wrote the lists of what they have seen about themselves, and nobody has compared them with a log | Nothing in this review. The maintainer decides whether it is enough |

## The next look

2026-12-28 · D3 is corrected for the second time, and D4 for the first time.

| | D3 | D4 |
| --- | --- | --- |
| Commits to look at | The two that change `scripts/mutate.py` and `tb/agents/axi4_mgr/` after `34d509f` | `36b3b86` to `01204e2` for the models, `b71c2e5` to `bf9c312` for the monitors and the checker |
| What became of each point | [After the second look](d3-axi4-mgr.md#after-the-second-look) | The part about the review in the [record of the models](d4-model.md) and in that [of the checker](d4-rules.md) |
| Result | A section with the date in `review-d3.md` and `review-d3.ja.md` | The same in `review-d4.md` and `review-d4.ja.md` |

Please look at these in particular:

1. The new rules of the checker, `HANDOVER`, `SW_PHASE`, `REF_IDLE`, `REF_URGENT`, `URGENT_CMD`, `REF_NEXT`, `STABLE` and `TRP_MRS`. Does each of them follow from a sentence of the specification, and which legal sequence could break one?
2. `ddr_rules` has a new input `postpone`. Without a connection the checker takes 7.
3. The commit `b2023e5` alone fails four comparisons of `ddr_mon`, and the next one corrects this. Only the last commit of each session is meant to pass.
4. Q-32 to Q-37 in the [questions](questions.md), which both sessions asked. After the answers, the checker loses the cycles that it allows on top.

The rules above hold here too. The two sessions do not read this page.
