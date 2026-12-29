# Review of the D2, D5 and project figures and tables

[日本語](review-diagrams.ja.md) · The English version is the reference.

2026-12-29 · Codex · `7d0a20a54ab9f5dd11a0a958ffa72a62e1113308`

This review describes RTL internals. The two D4 author sessions should skip it, as they do the [D2 record](d2-rtl.md) and its figures. I rendered all five figures in each language with WebKit and checked the labels, arrows and tables against the same commit. The findings apply to both languages.

## Corrections

1. [Bench](../diagrams/ddr_bench_parts.svg), lines 53–54. The two `ddr_rules` instances and the CL/CWL comparison belong to `ddr_mc_checks`. The exact BUSY count has a separate path. [tb_ddr_mc.sv](../../tb/top/tb_ddr_mc.sv) lines 46–50 instantiate `ddr_mc_busy_count` beside `ddr_mc_checks`. It reads APB and two internal DUT signals, `u_regs.status_busy_i` and `u_regs.stat_cycles_count_i`. Give it a separate box and show that tap. The port-based estimate of busy used by the refresh rules cannot check every edge of STAT_CYCLES. See [ddr_mc_checks.sv](../../tb/env/ddr_mc_checks.sv) lines 22–42 and 53–72 and specification 5.10#6.
2. [Controller blocks](../diagrams/mc_blocks.svg), lines 79 and 83. The caption implies that every command is counted. [ddr_mc.sv](../../rtl/ddr_mc.sv) lines 243–245 and specification 5.10 count READ, WRITE, ACTIVATE, REFRESH and busy cycles. Of the software commands, only REFRESH contributes to a command counter. PRECHARGE, MRS and ZQCL do not. Also move the write-data fetch in the caption to the cycle before the first data slot, as step 5 of the table already says. The settings arrow can say “register settings” without “all blocks”. For example, the queue has no configuration port.
3. [The way of a request](d2-rtl.md#the-way-of-a-request), step 3. Enqueuing the last line of a served write marks the burst ready for a response. [mc_axi.sv](../../rtl/mc_axi.sv) lines 305 and 364–377 load the B register on a later edge, in address order, when it is free or the previous response is accepted. The handshake can be later still. Do not imply a simultaneous response or that scheduling waits for BREADY. In step 4, add that a different open row first needs PRECHARGE, then ACTIVATE. See [mc_sched.sv](../../rtl/mc_sched.sv) lines 101–111 and 154–204 and specification 5.6#2–4.
4. [Bench](../diagrams/ddr_bench_parts.svg), line 80. D5 already measured coverage, including 103 of 131 bins and 17 of 70 RTL covers. D6 checks the goals. Use that distinction from the [D5 record](d5-bench.md) line 157. The performance monitor checks the measurement conditions and reports values. It does not hold the limits of section 7.2.
5. [Handoff](../../HANDOFF.md), D5 row. The status is correct. To show the scope, say that the 48 tests cover all 33 priority-1 items and four priority-2 items. Matching test names in [sim.toml](../../tb/sim.toml) to the [item table](../../vplan/ddr_mc_items.toml) gives 44 and four tests respectively. The four additional items are SW-01, INIT-02, PERF-01 and PERF-03.

## Timing checks

I ran two small simulations on macOS arm64 with kirimasim 0.7.5. The sources and logs are in `work/review-7d0a20a/`. Both ended with `$finish` and exit 0. These observations concern timing only. The logs report pending property attempts at the end.

- [Slots](../diagrams/mc_slots.svg). I applied the illustrated choices directly to [mc_bank](../../rtl/mc_bank.sv) and [mc_dfi](../../rtl/mc_dfi.sv) in `slots.sv`. The figure is correct on the scheduler timeline. Label the command row “Command chosen” to make the reference clear. ACT in phase 2 of cycle 0 gives a wait of 2 + 11 − 4 = 9, then 5 and 1. READ in phase 1 of cycle 3 is 13 − 2 = 11 slots later. The PHY interface showed ACT in cycle 1 and READ in cycle 4, both shifted by one register stage. See specification 2.4#2 and 5.7#3.
- In `timing.sv` I drove two one-beat writes to the controller and held BREADY low. At rising edges numbered from zero, the final requests entered at 6 and 7. The first BVALID was sampled at 8. The B handshakes were at 13 and 14. The first fetch was at 12 and the first write enable at 13. This short run used no DRAM model.

## Other checks

- The 23 registers, eight banks, nested queue, mapping and read-data return path agree with the RTL. In the bench, the probe samples 53 port values using the 54th port, clk. The sampler feeds the scoreboard and performance monitor. The register model and [C driver through DPI-C](../../tb/sw/ddr_mc_sw_pkg.sv) share the APB sequencer. See [ddr_mc_env.svh](../../tb/env/ddr_mc_env.svh) lines 89–101.
- [Project overview](../diagrams/project_at_a_glance.svg). I counted 172 distinct requirements, 112 items, 48 test names and 11 formal targets. The DRAM is 8 Gbit by default. “Up to 8 Gbit” also covers the tests with 14 and 15 row bits, as allowed by specification 1.3#3 and 4.2#17.
- [Three readings](../diagrams/three_readings.svg) agrees with the separation rule. [Q-09](questions.md) records the D2 summary visible at startup. The [plan](../ddr/PLAN.md#steps) and [decisions](questions.md) support the handoff states through D5 and the separate starts for D6–D10. The D2 figure restriction appears in both handoff and D2 records. I see no need to add figures to either D4 record. The bench figure can show how the two parts meet without giving either author the other implementation.
