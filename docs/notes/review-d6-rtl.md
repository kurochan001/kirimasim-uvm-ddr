# D6 review of the ports, clock and RTL covers

[日本語](review-d6-rtl.ja.md) · The English version is the reference.

2026-12-29 · Codex · `9d58f73277f00ad767e6d4f28a83b846d66827ec` on main

I found no discrepancy for PORT-01 or CLK-01. The maintainer decides both items. MAP-02 and REF-08 have the cases requested in the [item workbook](../../vplan/ddr_mc_items.xlsx), sheet plan, column To cover. LIM-07 has all 15 limits in all four phases, but two errors in how [mc_limits](../../rtl/mc_limits.sv) counts a hit can give credit for the wrong reason.

## LIM-07 findings

I used each block alone, as the workbook specifies. For the command at slot S, I computed the deadlines from earlier commands, using the settings at their issue as required by [section 5.7#23](../../vplan/spec.txt) and [Q-11](questions.md). Exactly one applicable limit must give S. All the others must give earlier slots. This works also in phase 0, when a wait port alone cannot distinguish a deadline at S from one already past.

1. Wrong value on the first cycle with changed settings. Lines 138–168 and 277–304 compare the old command age with the new limit. The change is allowed after an idle cycle by lines 198–208. In case A below the old limit expired at slot 16. The READ could go one slot earlier, yet `cp_twtr_l_1` counted it. The read wait port was zero.
2. A tie can disappear from the history. Lines 139–168 replace past ages with large values when the settings change. The design waits on lines 81–106 keep running. The strict comparisons on lines 291–304 can therefore miss another limit expiring at the very same slot. Cases B–D reproduced this. D also shows why testing only `!changed && old_left_q == 0` is insufficient. Both conditions held at slot 20.

### Reproduction

After reset, number slots from 0, four to a cycle. Use the values in `tight` at line 278 except for the old value shown below. Use run = 1 except for the idle cycles in the table. Keep the new values from the indicated cycle onward. A, W and R mean ACTIVATE, WRITE and READ. Their suffix gives the bank group. The number after @ is the slot. W–R is the full CWL + 4 + TWTR limit.

| Case | Commands | Idle cycles and change | Hit and independent calculation |
| --- | --- | --- | --- |
| A | W0@2, R0@17 | 1–3 idle. W–R same group 14 to 15 in cycle 4 | `cp_twtr_l_1` at 17. The deadline was 2 + 14 = 16 |
| B | A0@1, A1@9, A0@13 | 1 idle. TRRD_L 12 to 6 in cycle 1 | `cp_trrd_s_1` at 13. Both 9 + 4 and 1 + 12 give 13 |
| C | A0@0, A1@4, A0@8, A1@17, A0@21 | 3 idle. TFAW 21 to 17 in cycle 3 | `cp_trrd_s_1` at 21. Both 17 + 4 and 0 + 21 give 21 |
| D | W0@0, R1@16, R0@20 | 1 idle. W–R same group 20 to 15 in cycle 1 | `cp_tccd_s_0` at 20. Both 16 + 4 and 0 + 20 give 20 |

kirimasim 0.7.5 recorded one nonvacuous hit in each run and zero assertion failures. These are counterexamples to the cover conditions under the standalone contract. I did not test these histories through APB. The examples establish a coverage issue only.

For the 36 mc_limits covers alone, require `tight` on every sample since the last reset, including the current sample. Keep the assertions and their assumptions free to exercise configuration changes. In a temporary bench I tracked that condition in parallel with the original covers. It excluded all four examples and retained all 36 covers in the fixed-setting runs. Rerun both formal tools after a correction and check the witnesses against the deadlines above.

## Scope and coverage

- [mc_bank](../../rtl/mc_bank.sv) lines 165–206. TRCD governs the column command. TRC and TRP compete for ACTIVATE. TRAS, TRTP and CWL + 4 + TWR compete for PRECHARGE. The tests use widened sums and strict inequalities for the competitors. I found no false count here.
- [mc_limits](../../rtl/mc_limits.sv) lines 275–341. TRRD_S, TRRD_L, TFAW and TRFC compete for ACTIVATE. The column cases cover the fixed four slots across groups, TCCD_L, TRTW and both CWL + 4 + TWTR values. At fixed settings a column deadline within 15 slots needs a recent column command. A simultaneous TRFC deadline would forbid that preceding command for the 64-slot interval. The other column limits are compared explicitly.
- With fixed settings I simulated 28 bank and 44 shared-limit sequences, including both directions for TRCD and both same-direction pairs for the two column spacings. All 24 + 36 labels were reached. I counted limits as in RQ-LIM-01 through 15. RQ-LIM-16 defines how to count precharge-all. There is no additional delay. A hit for a limit does not demonstrate every command pair, precharge-all distribution, or isolation across the two blocks at the top level.
- [MAP-02](../../rtl/mc_map.sv) lines 33–68. The two consecutive lines have the same mode, equal bits 29–17 and 13–4, and different bits 16–14. In each mode I varied each of the three bits alone, within even the smallest memory. All three labels were reached. Each cover accepts any nonzero difference within that field.
- [REF-08](../../rtl/mc_refresh.sv) lines 98–135. The scheduler assumption requires positive debt for a retirement and the counter saturates at 9. The new `cp_both_below` thus counts debt 1–8. I observed simultaneous tick and retirement at 1 and 9, then a tick without retirement at 9, one loss, and retirement down to 8. The existing `cp_both_at_nine` and `cp_lost` cover the other requested cases.

## PORT-01 and CLK-01

I repeated the [T-14 comparison and clock checks](review-t14.md#reproduction) on this revision. Use the revision above in the archive command and change the supplementary script's expected property count from 184 to 238. The [specification text](../../vplan/spec.txt) has the digest of the Word master at this commit. The only RTL changes since T-14 are in the property sections of the four blocks above.

- Section 2.1 rows 2–55 and [ddr_mc.sv](../../rtl/ddr_mc.sv) lines 13–66 agree on every name, direction and width. The [54 individual comparisons](review-t14.md#port-01) are unchanged. There are 28 inputs of 358 bits in total and 26 outputs of 359 bits. No duplicate, missing or extra port. Verilator 5.054 gave the same elaborated list for the default and every QDEPTH from 4 to 16.
- Across all 14 SystemVerilog files under rtl, including [ddr_mc_regs.sv](../../rtl/regs/ddr_mc_regs.sv) lines 272 and 430, all 56 always_ff blocks use the rising edge of clk. The 238 clocked properties do too. I accounted for every remaining clk occurrence as an input declaration or child clock connection. The elaborated tree showed only positive edges and direct clock connections. Lint found no latch in the 19 always_comb blocks.
- The supplementary Yosys 0.70+post check on a temporary input removed the property statements and parenthesized one cast. At every depth, 523 D flip-flop cells and 55 memory write ports used the rising edge of clk. The 15 memory read ports were combinational. The internal FIFO resize warning described in T-14 recurred. Both ends were 37 bits on the original input in Verilator. I did not check data-path equivalence of the temporary input, a mapped netlist or external PHY timing.

## Formal results and independent witness check

On macOS arm64 I ran `python3 scripts/dv.py formal --block mc_map mc_refresh mc_bank mc_limits --jobs 1 --out work/d6-formal` with the pinned tools in a copy of this revision. The runner printed `4 of 4 targets pass`, with 36 assertions and 69 covers in total. It checks reachability of the expressions as written. For LIM-07 I also read each reached trace, took the commands since the last reset, and recomputed the deadlines using slot = 4 × cycle + phase. I used the native JSON traces and the fork's VCD traces.

| Block | kirimasim-formal-native | kirimasim-formal |
| --- | --- | --- |
| mc_bank | All 24 witnesses had a unique deadline | All 24 had a unique deadline |
| mc_limits | 32 reached, 24 with a unique deadline for the target. The four TRFC covers timed out at the 240 s run limit | 36 reached, 35 with a unique deadline for the target, including all four TRFC cases |
| mc_map | 5 reached. The three new witnesses differed only within bits 16–14 | Same result |
| mc_refresh | 4 reached. The two coincidences had debt 1 and 9. The recovery had one loss and debt 8 | Same result |

The eight native witnesses that missed the intended condition were `cp_trrd_l_0`, `cp_trrd_l_1`, `cp_tfaw_0`, `cp_tccd_l_0`, `cp_trtw_0`, `cp_twtr_l_0`, `cp_twtr_l_2` and `cp_twtr_l_3`. The fork also missed it on `cp_trrd_l_1`. In both traces ACTIVATE came at slots 3 and 9, with an idle cycle between. The first command's TRRD_L was 4 in native and 5 in the fork. The deadlines were 7 and 8. Both covers used the new 6. Neither trace establishes isolation for this label. The fixed-setting simulation did establish it.

The local evidence is under `work/review-d6-9d58f73/`. The formal output directory there is `formal/`. See `witnesses.py`, `witnesses.log`, `probe.sv`, `case1.cov` through `case4.cov`, `positive.py`, `guard.py` and `map_ref.sv`. I did not run full CI, Linux, a top-level regression or formal searches with the proposed extra condition.

## Second look at LIM-07, REF-08 and CMD-06

2026-12-29 · Codex · `97ae636` and `a909666` on main, tested at `a909666fe1a8f894a85399fbd13ddf6555eccd59`

Findings 1 and 2 are addressed. The new `steady` condition excludes all four earlier counterexamples. Removing `tight` exposed two counting errors in phase 0 and a separate limitation on which witnesses support LIM-07. Both formal tools reached the same four mc_limits labels without a preceding command. These findings concern coverage. They do not establish an error in the command waits.

### New findings

3. A cover can count a deadline even when there was no earlier command or the deadline has passed. In [mc_limits](../../rtl/mc_limits.sv) lines 139–168 and 296–312 and [mc_bank](../../rtl/mc_bank.sv) lines 93–105 and 165–178, the reset value and the largest age are both the largest legal value of some limits. Adding phase 0 leaves that value unchanged. Widening the addition cannot restore the lost distinction.
4. A missing command can also hide a real hit. In mc_limits lines 164–165, 299–300 and 315, with TRTW = 31, R0@1 followed by W0@32 has just one deadline, 1 + 31 = 32. Both READ ages are 31, including the group with no READ. Neither can be greater than 31, so `cp_trtw_0` misses the WRITE. In mc_bank, TRTP = 15 also hides `cp_tras_0` for A@3, P@20 with TRAS = 17 and no READ.

For each example below, start from reset, keep run high and change only the named setting from the old `tight` values at `9d58f73`. Use the notation above, with P for PRECHARGE and F for REFRESH. Both examples in each row produced the stated hit at the last command. In the middle column the command that would start the limit is absent. In the last column the deadline passed one slot earlier.

| Setting and hit | Missing history | One slot late |
| --- | --- | --- |
| TRRD_S = 15, `cp_trrd_s_0` | A0@0 | A1@0, A0@16 |
| TRRD_L = 15, `cp_trrd_l_0` | A0@0 | A0@0, A0@16 |
| TFAW = 63, `cp_tfaw_0` | A0@0 | A0@0, A1@4, A0@8, A1@12, A0@64 |
| TRFC = 1023, `cp_trfc_0` | A0@0 | F@0, A0@1024 |
| TRC = 127, `cp_trc_0` | A@0 | A@0, P@17, A@128 |
| TRP = 31, `cp_trp_0` | A@0 | A@3, P@20, A@52 |
| TRTP = 15, `cp_trtp_0` | A@0, P@20 | A@3, R@8, P@24 |

I compared the last command at the exact deadline and one slot later in all four phases for these seven settings, TRTW = 31 and CWL + 4 + TWR = 55. Of 72 comparisons, only the seven late hits and the missed TRTW hit above disagreed. The earlier 28 + 44 short-setting sequences still reached all 60 labels.

Keep `steady`. For coverage, distinguish an exact maximum from an absent or older command, for instance by saturating at maximum + 1 and starting there. Use the distinction for both equality and strict comparisons, including all four ACTIVATE ages. A bit recording only that the command once occurred would still accept the late cases. Rerun the table, the exact deadlines and the two formal searches after the change.

### Changes of settings

In mc_limits lines 275–290 a change after a command blocks cycle C itself and C+1 through C+255. Even a command in phase 3 of C−1 is 1025 slots old by phase 0 of C+256. The longest limit is 1023. Another change without a command in between leaves the countdown running. An intervening command, including one on the change itself, arms the next change again.

In kirimasim 0.7.5 the target hits in A–D disappeared. The two earlier TRRD_S hits at slots 4 and 8 in C remained. With an ACTIVATE in cycle 0 and changes in idle cycles 1 and 5, the first eligible cycle after the changes was 257. Adding an ACTIVATE in cycle 3 moved it to 261. In both runs a unique TRRD_S deadline one cycle before that boundary was excluded and the one at the boundary counted.

### Formal witnesses and the register ranges

I ran `python3 scripts/dv.py formal --block mc_limits mc_bank mc_refresh --jobs 1 --out ../formal` in a copy of the revision. For each reached LIM-07 label I recomputed the deadlines from the native JSON or the fork VCD as above. I used the inputs at each earlier command, including the fourth preceding ACTIVATE for TFAW. The middle count below requires exactly one deadline at the final slot and no later deadline. The last count also requires that the timing sums can come from legal register fields.

| Block and tool | Reached | Unique deadline for the target | Also within register ranges |
| --- | --- | --- | --- |
| mc_limits, native | 33 of 36 | 29 | 26 |
| mc_limits, fork | 36 of 36 | 32 | 28 |
| mc_bank, native | 24 of 24 | 21 | 19 |
| mc_bank, fork | 24 of 24 | 21 | 21 |

Both tools gave A0@0 alone for the first four rows of the examples above. Native timed out on `cp_trfc_1` through `cp_trfc_3` at the 240 s limit. The fork gave F@1 + 64 = 65, F@0 + 66 = 66 and F@3 + 64 = 67 for those phases. In mc_bank both tools gave A@0 alone for `cp_trc_0` and `cp_trp_0`. Both gave P@20 without any WRITE for `cp_twr_0`, using 63 for the write delay. Both gave a genuine deadline for `cp_trtp_0`.

5. The standalone assumptions (mc_bank line 124 and mc_limits lines 206–207) allow more than the register ranges in [section 4.3#17–32](../../vplan/spec.txt). [ddr_mc](../../rtl/ddr_mc.sv) lines 171–173 give CWL + 4 + TWR at most 55. The two WRITE to READ sums share CWL, so they can differ by at most 14. For example, both `cp_twtr_l_0` traces have a genuine 16-slot deadline, but the other sum is 37 in native and 38 in the fork. For the last column I checked for a common CWL in 9–20 giving both TWTR fields in 1–15. Keep the broad assertion checks. For LIM-07 require feasible sums in the covers or obtain another witness with feasible settings. This check alone does not establish a top-level sequence.

### REF-08 and CMD-06

- [mc_refresh](../../rtl/mc_refresh.sv) lines 62–83, 100–108 and 129–133. Removing `tight` preserves the requested events. A retirement requires positive debt, which is bounded by 9. At TREFI = 3 and 64, each with POSTPONE = 5, I observed a tick with retirement at debts 1 and 9, loss at 9, recovery to 8 and the end after two retirements. The existing counters are modulo 16. I also reproduced `cp_lost` after 17 losses and `cp_ended` after 18 retirements. Do not infer exact lifetime totals from them. REF-08 asks for loss followed by recovery.
- [mc_sched](../../rtl/mc_sched.sv) lines 244–269, 342–351 and 377. The watched request itself must leave. An older departure moves its position and only younger departures increase the count. `cp_passed` now accepts any positive MAX_PASS reached exactly. A hit alone no longer proves that exactly two requests passed. With the queue at depth 4 I held the first bank's column command and counted younger columns to a second bank. For 0 there was no hit. For 1, 2, 7, 16 and 255 there was one hit each at the specified count. For CMD-06 retain a witness within the workbook's range up to 7. Likewise TREFI = 64 exercises simulation outside the REF-08 formal range up to 15.

The first run printed `3 of 3 targets pass` for the expressions as written. Both tools reached all four mc_refresh covers with TREFI = 2, native with POSTPONE = 0 and the fork with 7. Replaying the inputs gave debts 1 and 9 on the two coincidences and one loss before recovery to 8.

I ran `python3 scripts/dv.py formal --block mc_sched --checker fork --jobs 1 --out ../sched` separately. The block list excludes native for this target. The fork reported 18 of 18 assertions and 7 of 7 covers. In `cp_passed` with MAX_PASS = 1, the younger READ of column 1 went before the watched WRITE of column 0 in bank 1. That WRITE went next. See `sched_trace.log`.

Local evidence is under `work/review-d6-a909666/`. From `src/` the two output directories are `../formal` and `../sched`. See `witnesses.py`, `details.py` and their logs for the calculations, `probe.sv` and `window.py` for changes, and `positive.py`, `edges.py`, `maxphase.py`, `other.py` and `wrapping.py` for the standalone simulations. I did not run full CI, Linux or a top-level regression. To check which hits the regression actually uses, compare its command history and issue-time settings with the same deadline test.

## Third look at LIM-07 and CMD-06

2026-12-29 · Codex · `d6277dcd71be5a990ed62ccd0ecb1fb1a397a78e` on main

Findings 3–5 are addressed. I found no remaining discrepancy in the 60 RTL covers. The command distances in [limit_covers.py](../../tests/sims/limit_covers.py) agree with section 5.7 for the two standalone blocks. The new simulation has two gaps in what it detects and two cases where it can report an error on correct covers.

### Findings in mc_limit_covers

6. A wrong phase can go undetected. In lines 30–46 and 70–85 the [bench](../../tests/sims/mc/tb_mc_limit_covers.sv) compares 9 and 6 limit bits each cycle. The [runner](../../tests/sims/sims_ddr_mc.py) checks all 60 labels only by their totals in lines 101–117. In a temporary copy I changed just [mc_limits](../../rtl/mc_limits.sv) line 332 to test phase 1 for `cp_tfaw_0`. The runner still printed `pass`. Phases 0 and 1 each have 40 hits, so the 40 missed and 40 extra hits cancel. Check the mapping of label, condition and phase directly, or add a separate run with distinct counts for the four phases of each limit. In a separate 537-cycle trial I gave each limit four distinct counts, including incidental hits. The original gave 1, 2, 3, 4 for TFAW and the altered copy gave 2, 2, 3, 4.
7. The random generator only draws feasible timing sums. Removing both filters of finding 5 in a temporary copy also gave `pass`. I tried all 676 pairs of WRITE to READ sums in 14–39 with A0@0, A1@4 and TRRD_S = 4, and all 43 WRITE to PRECHARGE sums in 21–63 with A@0, R@5 and TRCD = 5. Enumerating CWL, TWTR and TWR in section 4.3 gave 544 feasible pairs and 35 feasible sums. The current covers counted exactly these. The copy without the filters reported 140 mismatches. Include negative cases, at least differences 14 and 15 in both orders and sums 55 and 56. Keep the wider assertion assumptions.
8. Drawing the same settings again starts a spurious 256-cycle exclusion in `rank` lines 88–106. I forced the first choice at each settings draw in `rank(16, 1)`, keeping the other random choices. After idle cycle 13 the settings were identical. Counting the first input line as cycle 0, R0@67 and R0@71 gave TCCD_L = 4 alone. Python expected no hit at cycle 17. All seven discrepancies disappeared when the expected hits used actual changes. Compare the new tuple with the previous one before updating `silent_until` or clearing `used`. The default run had no identical redraws.
9. After either file ends, the bench holds its last command until the other file ends (lines 40–50, 79–96). With `rank(4, 1)` and `bank(42, 1)`, the bank's 78th and last line issues ACTIVATE. It repeats twice during the 80-line rank stream, failing `am_act` twice. Padding the shorter input with reset and ending both with two reset cycles gave the same 27 hits without errors or pending attempts. The default bank stream ends in WRITE. Its extra cycles gave no extra hits, but the simulator reported two pending attempts at finish.

### Independent checks

I ran `python3 tests/sims/run.py --out ../sim --only mc_limit_covers` on kirimasim 0.7.5. It printed `pass` and logged `CHECKS 18334`. I independently calculated the deadlines for each possible successor when a command was issued, using its settings and keeping the full history. For TFAW I assigned the deadline only to ACTIVATE number n+4. I compared each line's command, legality and expected limit, then all label totals and the phase selectors in the source.

| Input | Cycles | Commands | Ties | Hits | Mismatches |
| --- | --- | --- | --- | --- | --- |
| mc_limits | 297722 | 18381 | 196 | 4992 | 0 |
| mc_bank | 148493 | 27837 | 98 | 13342 | 0 |

The older entries in `acts[:-3]` cannot change a legal result. Each earlier fourth ACTIVATE has already met its deadline. The 60-command history of mc_limits suffices at one command per cycle. Its limits other than TRFC end within 63 slots and the very next command must meet TRFC. The generator applies TRFC to every command and credits its cover only on ACTIVATE. The 256 cycles are a coverage rule. They do not change command legality. These are block inputs. They do not demonstrate a complete controller sequence, simultaneous ACTIVATE and column issue, or the distribution of PRECHARGE to all banks.

### RTL and witnesses

- The widened ages and additions in mc_bank lines 84–104 and 166–180 and mc_limits lines 117–169 and 281–322 distinguish the exact maximum from missing and older commands. The existing 63 for the WRITE ages in mc_limits already exceeds 39. I reran cases A–D, both 256-cycle boundary runs, the missing-command examples, the 72 maximum-setting comparisons and the 72 short-setting sequences above. All agreed, including the genuine TRTW and TRAS hits in finding 4. The 60 declarations select the intended condition and phase.
- I ran `python3 scripts/dv.py formal --block mc_limits mc_bank --jobs 1 --out ../formal`. The runner printed `2 of 2 targets pass`. For mc_limits I checked 32 native and 36 fork witnesses and for mc_bank 24 from each. All 116 had a unique deadline for the intended limit and feasible timing sums. Native timed out on the four TRFC labels at 240 s. The fork's TRFC deadlines in phase order were 0 + 64, 1 + 64, 2 + 64 and 1 + 66.
- In [mc_sched](../../rtl/mc_sched.sv) line 377, `cp_passed` counted the watched departure after exactly 1, 2 and 7 passes in the respective simulations. It did not count 0, 8, 16 or 255. With `python3 scripts/dv.py formal --block mc_sched --checker fork --jobs 1 --out ../sched` the fork reported 18 of 18 assertions and 7 of 7 covers. At MAX_PASS = 1 a younger READ passed the watched WRITE once. As above, native is excluded for this target.

The archived inputs and local evidence are under `work/review-d6-d6277dc/`. Commands above ran from `src/`. See `audit.py`, `witnesses.py` and `details.py` for independent calculations, `trials.py` (phase and filters), `markers.py`, `legal.py`, `repeated.py` and `small.py` for findings 6–9. I did not run full CI, Linux or a top-level regression. To check regression hits, apply the same issue-time calculation to the top-level command trace.
