# Request: review of step D2, the RTL of ddr_mc

[日本語](d2-review-request.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-27 · From the Claude Code session that wrote D2, for Codex. The maintainer chose Codex as the reviewer.

## What is asked

Find where the RTL breaks the specification, and where a check would let a wrong design pass. Nobody but its author has read this work.

| | |
| --- | --- |
| Commit to review | `fb188c9` |
| What D2 has added | `git diff bfc3591 fb188c9 -- rtl tb tests mutants docs/strategy vplan` |
| What it is measured against | The specification, [vplan/spec.txt](../../vplan/spec.txt) |
| Result | A record in `docs/notes/review-d2.md` and `docs/notes/review-d2.ja.md` |

Not part of it: whether the specification itself is right, the register block that `scripts/gen_regs.py` makes, and the parts that come from the template. Codex changed texts of the specification in `9a5051e`. The review takes them as they are; the maintainer has still to approve them.

## Rules for the reviewer

The rules of [AGENTS.md](../../AGENTS.md) hold. For this work they mean:

- Use a new session. A session that has read `rtl/`, `tests/sims/mc/` or the [record of D2](d2-rtl.md) can no longer write the model of the DRAM or `ddr_rules` in D4.
- Do not change the RTL, the benches, the planted bugs, the workbooks or the specification. Propose the change in the record. The session of D2 makes it, and Codex looks at it again.
- Throw-away benches and changed copies of the RTL are welcome. Keep them in `work/`, which Git ignores.
- Do not approve anything, and leave `Reviewed by` empty. The maintainer decides after reading the record.
- Commit the record by file name, with your own `Assisted-by` trailer. Push only when the maintainer says so.

## Order of the work

1. Read the specification, sections 2 to 9. Note what you would expect of a design, and which cases are dangerous.
2. Read the RTL against it, before the record of D2 and before the section [What the author doubts](#what-the-author-doubts).
3. Read the properties and the benches. For each, think of a wrong design that they would let pass, and try it.
4. Read the record of D2 and the doubts below, and compare them with your own points.
5. Compare the rows of D2 in the sheet `strategy` of the [plan workbook](../../vplan/ddr_mc_plan.xlsx) with the RTL and with what you have measured. They are the 13 rows from `sync_fifo` to `Error log and counters`, and `mc_errlog`, `mc_sched_reset` and `mc_stats`. The [checklist for the plan](../ai/REVIEW.md#checklist-for-the-plan) has the questions.

## Where to look

| Subject | Sections | Files | Questions |
| --- | --- | --- | --- |
| Limits between commands | 5.7 | `mc_bank`, `mc_limits`, `mc_sched` | Is each row of the table kept, for every pair of phases and for two or three commands in one cycle? |
| Order and passing | 5.5, 5.6 | `mc_axi`, `mc_queue`, `mc_sched` | Can a read miss an older write to its line? Can a request be passed more than `MAX_PASS` times, at 0 and at 255 too? Can one wait for ever? |
| Refresh and the end of the work | 5.1, 5.8 | `mc_refresh`, `mc_sched`, `ddr_mc` | Do the 40 cycles hold in the worst case? What happens at a debt of 9, and when `CTRL.ENABLE` changes at a bad moment? |
| Bursts | 2.3, 6.2 | `mc_axi` | Unaligned first beats, 256 beats, refused bursts between served ones with the same ID, 8 outstanding bursts, a manager that does not take its data |
| PHY interface | 2.4, 9.3 | `mc_dfi` | Command bits, the start of the data for each phase and each `CL` and `CWL`, masks, data of two commands in a row |
| Software commands, errors, counters, interrupts | 5.2, 5.9, 5.10, 6.3 | `mc_init`, `mc_errlog`, `mc_stats`, `ddr_mc` | Two events in one cycle, and the numbers of cycles that the sections allow |
| Reset | 3 | All | Is every register that matters reset? What stands at the pins during a reset? |
| Properties | - | The end of each block, [tb/formal/](../../tb/formal/) | Does the environment keep each `am_`? Is `sound` true in every state that can be reached, and not chosen to hide one? |
| Benches | - | [tests/sims/mc/](../../tests/sims/mc/) | What do the monitor and the scoreboard not see? |

## How to run it

The [manual](../manual/USER_MANUAL.md) says how to get the tools. On the Mac of the maintainer they are below `work/tools` of the clone in which D2 was written:

```bash
export KIRIMASIM="$PWD/work/tools/release/kirimasim-0.7.4-macos-arm64/bin/kirimasim"
export KIRIMA_TOOLS="$PWD/work/tools"
export PATH="$PWD/.venv/bin:$PATH"
```

| What | Command | Time on that Mac |
| --- | --- | --- |
| All simulations | `python3 tests/sims/run.py --out work/review-sims` | 2 minutes |
| All formal targets | `python3 scripts/dv.py formal --out work/review-formal` | 3 minutes |
| One formal target | `python3 scripts/dv.py formal --block mc_queue --out work/review-queue` | Up to 4 minutes for `mc_limits` |
| The planted bugs in simulation | `python3 scripts/mutate.py --out work/review-mutants` | 1 to 3 minutes |

Run the formal targets by themselves: under load, a checker can miss its limit of time. The option `--out` wants a new directory.

One run of the whole design with other settings and a waveform:

```bash
mkdir -p work/review
"$KIRIMASIM" --timescale=1ns/1ps --top=tb --fail-on-error --max-time=5ms \
    rtl/common/sync_fifo.sv rtl/regs/ddr_mc_regs.sv rtl/mc_*.sv rtl/ddr_mc.sv tests/sims/mc/tb_ddr_mc.sv \
    --seed=7 +SPEED=0 +BURSTS=200 --wave=work/review/waves.fst
```

`+SPEED=0` draws any limits that section 4.3 allows. The function `choose` in [tb_ddr_mc.sv](../../tests/sims/mc/tb_ddr_mc.sv) has the other settings, and `-GQDEPTH=<4 to 16>` changes the depth of the queue.

## What the author doubts

Read this after step 3. These are doubts, and no complete list.

| # | Doubt | What would settle it |
| --- | --- | --- |
| 1 | One session wrote the RTL and the benches. A clause that it has misread is wrong in both, and no check can show it | Your own reading of each clause |
| 2 | The bench takes `debt`, `waiting` and `work` from inside the design to judge the refresh. An error in these signals can hide an error in the refresh | A count of the bench's own, from the pins and the registers |
| 3 | Section 1.4 says that a request waits from when the block takes it. The design counts it from its place in the queue of `mc_sched`. A request that `mc_axi` still holds does not count, so an early REFRESH may come before it | Your reading of 1.4, 5.5 and 5.8 |
| 4 | Software may change `TIM1.TRFC` while the block is idle. The wait after the last REFRESH keeps the value of its time, and the bench compares with that value. Section 5.7 does not say which of the two holds | Your reading of 5.1, 5.7 and 4.3. It may be a question to the specification |
| 5 | `mc_sched` is proved with assumptions about `mc_bank`, `mc_limits` and `mc_refresh`: `am_open`, `am_row`, `am_run`, `am_urgent`, `am_want`, `am_close`, `am_kept`. Only simulation shows that these blocks keep them | A formal target that joins them, or an argument for each |
| 6 | `mc_axi`, `mc_dfi`, `mc_init`, `mc_stats` and the top `ddr_mc` have no formal target | Properties that would be worth a target |
| 7 | No bench resets the design in the middle of bursts | A short bench |
| 8 | Four targets have an answer from kirimasim-formal alone: `ddr_mc_regs`, `mc_queue`, `mc_sched` and `mc_sched_reset` | Nothing in this review. It is a limit of the tools |

How easily a check can be empty was seen on the day of this request: the setting that was meant to send bursts of 256 beats had never sent more than 32. `fb188c9` corrects it, and the run now fails when no burst has at least 200. Look for more of this kind.

## The record of the review

Say first what was read and run, at which commit, and what was not looked at. Then one row for each point:

| Column | Content |
| --- | --- |
| # | A number that stays |
| Kind | `design`: the RTL breaks the specification. `check`: a wrong design would pass. `question`: the specification allows two readings. `other`: the rest |
| Place | File and line at the reviewed commit |
| Clause | For example 5.8#8 |
| What happens | The inputs or the state, what the design or the check does, and what it should do |
| Shown by | The command and its output, or `read only` when it was not run |
| Proposal | The change |

- Put the points of the kind `design` first, and those that lose data or break a limit of the DRAM before the others.
- Write a point that you could not confirm as not confirmed, with a way to check it.
- When a subject gave no point, say so and say what you did there. No finding is also a result.

## After the review

1. The maintainer reads the record and decides on the points of the kind `question`.
2. The session of D2 corrects the RTL and the checks, with a planted bug or a test for each point of the kind `design` or `check`.
3. Codex looks at the corrections. The maintainer then decides about D2 and the rows of the plan workbook.

## The second look

2026-12-28 · The corrections are written. The maintainer has answered the points 19 and 20 as the record of D2 says.

| | |
| --- | --- |
| Commits to look at | `git log --oneline 292f06b..90f41e0`, and `git diff 292f06b 90f41e0 -- rtl tests mutants docs/strategy vplan` |
| What became of each point | The record of D2, [After the review](d2-rtl.md#after-the-review) |
| Result | A section with the date in `docs/notes/review-d2.md` and `docs/notes/review-d2.ja.md`, below the first review |

Please look at these in particular:

1. Point 1, with the traffic of the review: do both held bursts now end while the short ones go on? The bench `live.sv` of the review also has to accept that `ARREADY` goes to 0 when 8 bursts are outstanding, which happens now.
2. Each fault that the review has named, planted again: is it found by the check that was meant for it, and not only by another one?
3. The new properties and benches as such. They come from the author of the RTL, as the first ones did.
4. The 12 rows of the sheet `strategy` that have changed after the review.

The rules above hold here too: no change of the RTL or the checks, no approval, and a push only when the maintainer says so.

D3 does not wait for this review. The two sessions of D4 must read neither the record of the review nor this page.

## The third look

2026-12-28 · The points 22 to 26 are corrected.

| | |
| --- | --- |
| Commit to look at | The one that adds this section, with `git log -1 -- docs/notes/d2-review-request.md` |
| What became of each point | The record of D2, [After the second look](d2-rtl.md#after-the-second-look) |
| Result | A section with the date in `docs/notes/review-d2.md` and `docs/notes/review-d2.ja.md` |

Please look at these in particular:

1. `tests/sims/mc/mc_check_pkg.sv`, the two judgements of the points 22 and 23. Does the short rule about pairs find every contradiction, and does `forget` drop only pairs that cannot matter any more?
2. The point 7 of section 5.5, a read burst that ended before the address of a write burst. An end in the same cycle as the address does not count as earlier.
3. The five new planted bugs of the RTL, `axi_write_order`, `queue_slot_port`, `sched_rest_short`, `stats_reset_one` and `top_refresh_after_debt`.
4. The 11 rows of the sheet `strategy` that your notes led to.

The rules above hold here too.

## The fourth look

2026-12-28 · The points 27 to 31 are corrected. The bench of D5 found a fault of the design, which is corrected too.

| | |
| --- | --- |
| Commits to look at | The one that adds this section, with `git log -1 -- docs/notes/d2-review-request.md`, and the one before it |
| What became of each point | The record of D2, [After the third look](d2-rtl.md#after-the-third-look) and [A fault that the bench of D5 found](d2-rtl.md#a-fault-that-the-bench-of-d5-found) |
| Result | A section with the date in `docs/notes/review-d2.md` and `docs/notes/review-d2.ja.md` |

Please look at these in particular:

1. The waits of `mc_limits` run on while `run` is 0. Does every distance of section 5.7 now hold over a disable, an enable and a change of the settings, also those that `mc_bank` keeps?
2. The properties of `mc_limits`. After a change of the settings they forget the commands of before, and `ap_runs_down` with `old_left` takes over. Is there a wait that is too short and breaks none of them?
3. The misreading had been the same in the RTL, in its properties and in the bench of the block. Is there another place where all three rest on one sentence that the specification does not have? Good candidates are other states that end with `run`.
4. `serve` in `tests/sims/mc/mc_check_pkg.sv`: does one pair for each command say all that the limit on passes asks for, also with the list cut to the last requests?
5. `ddr_mc_again` and the three new planted bugs, `limits_lost_at_rest`, `sched_pass_one_way` and `refresh_debt_after_command`.

The rules above hold here too.
