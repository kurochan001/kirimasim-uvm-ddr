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
