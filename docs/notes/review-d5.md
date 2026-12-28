# D5 review of the system bench

[日本語](review-d5.ja.md) · This English text is the main version.

2026-12-28 · Codex · [Request](d5-review-request.md) · [Author’s record](d5-bench.md)

## Result

I reviewed `ae622b5` against sections 1.4 and 2 to 9 of the [specification](../../vplan/spec.txt), all 33 priority 1 rows of the [item table](../../vplan/ddr_mc_items.xlsx) and [D5](../ddr/PLAN.md#what-each-step-has-to-show). I used the tests and patches in the request, including the common harness and the connections to the AXI agent, the RTL and both sides of the PHY. I had already reviewed D2 to D4 and answered specification questions.

With the fault in 1, all 46 tests passed at seed 1. The extra count occurred in 39 tests. Point 6 is a separate error in the software sequence used by the bench. The pin checker detected it. I recommend correcting those two first, then the scoreboard and item goals below. I found no new RTL fault in this review.

## Checks that need attention

The cycle numbers in the short examples are local to each replay. I used copies of `tb_ddr_scoreboard.sv` with its player, reset between parts and four cycles of lookahead. As in that self-test, I shortened initialization and supplied port events directly. These examples test the scoreboard in isolation. The integrated runs below use the C driver and the real interfaces.

### 1. STAT-01 counts an idle cycle without a report

I changed only the input to `u_stats` at `rtl/ddr_mc.sv:244` from `busy` to `busy || (enable && busy_q)` and logged each extra increment outside reset and clear. The status bit still falls on time. The local property of the counter sees the same wrong input. Section 5.10#6 counts only cycles with the status bit high.

All 46 tests passed, including `t_counters`. There were 466 extra increments across 39 tests, eight of them in this test. In a separate run of the same fault I counted BUSY at each edge, zeroing the reference on reset and clear. The two APB reads returned 2,586 and 2,942 where the independent counts were 2,582 and 2,938. The difference need not equal eight because a clear discards earlier increments.

At `ddr_mc_scoreboard.svh:611–620,704–705,779–782` the four cycles allowed for BUSY to fall widen the cumulative bounds after each burst of activity. A final read within those bounds cannot establish equality. Keep the port checks and add an independent comparison against the actual BUSY presented to the register block on every edge, including clear and reset. Retain this wiring fault as a test.

### 2. Inconsistent counter reads pass

At `ddr_mc_scoreboard.svh:769–782` each read gets its own bounds. A previous read does not constrain the next. I wrote SW_CMD in cycle 7 for one REFRESH in cycle 9 with WAIT zero. There was no clear, wrap or further work.

- Reads of `STAT_REF` in cycles 9 and 11 gave 1 then 0 without a report. Moving the reads to 10 and 12 gave `SCB_REGISTER`. The first pair is impossible too, even with the ±3 cycles in 5.10#7.
- Reads of `STAT_CYCLES` in cycles 16 and 18 gave 5 then 2, or 2 then 6, without a report. The value must have settled by then. A second read of 7 was rejected.

Carry the last observation forward with the remaining possible increments. At a clear, account for the increments it can absorb under 5.10#9. Check both directions of the discrepancy, including a legal wrap.

### 3. INT-01 accepts irq high with a simultaneous read of zero

In `ddr_mc_status.svh:111–132` and `ddr_mc_scoreboard.svh:629–632,762–765`, irq high with two possible sources forces neither. The later check of the same cycle’s APB read loses the requirement that at least one was high (5.9#1).

I used the late-refresh story with TREFI 64, TRFC 1023, enable at 13, REFRESH at 88, 348 and 608, and debt 8 observed at 780. I set `INT_ENABLE` to 3 and added a refused read address at 781. At 782 the debt became 9. I tried all eight pairs of irq and the low two bits read from `INT_STATUS` at 782. At 783 irq was high, and the read at 788 gave 3. The three cases with irq low and nonzero status were rejected. The case with irq high and zero status passed, as did the four consistent pairs. Compare the masked read directly with irq on that edge and keep the constraint on the possible events.

### 4. A visible pass across directions is lost

At `ddr_mc_scoreboard.svh:494–505,515–538`, `count_passes` runs before the command adds its order constraint. This affects even an order that the ports determine completely.

- Use map 1 and `MAX_PASS` 1. Accept one-beat writes W0 to 0 and W1 to 0x20 in cycles 11 and 12. Take data 1 and 2 in 13 and 14, with both responses in 15 and 16 respectively. Accept a read R of 0x20 in 14. Issue ACT at 20, WRITE W1 at 24, READ R at 30 and WRITE W0 at 34. Return 2.
- By 5.5#4 and #9 the order must be W0, W1, R. W0 was passed twice, violating 5.6#7. There was no `SCB_PASS`. Moving AR to 18 without changing the commands gave one. With the limit at 0 both runs reported the first pass. At 2 neither reported.
- Incorporate the new constraint before counting. Check earlier passes if a later fact settles their order. Keep the same-line example separate from cases where the order really is invisible.

### 5. A reset can cause a false missing-command report

I wrote `SW_CMD` at 7 and reset the block at 9, before a command scheduled for 10. Section 3#4 drops the command. Section 5.2#3 allows issue in 8 through 11. At `ddr_mc_scoreboard.svh:577–581` the search stops at reset, but the missing-command check only exempts reset at 8. It reported `SCB_SW_CMD` for reset at 9 and 10. Reset at 8 was silent. Reset at 12, after the full window, correctly reported the omission. Cancel a pending command when reset cuts the window short. Keep the full-window negative control.

## Driver and handoff

### 6. Repeated short runs exceed the device refresh limit

In a copy of `ddr_mc_start_tests.svh` I added nine consecutive pairs of `disable_block()` and `resume_block()` after the 20 lines were read, before the end of the base body. The device, software, timings and both checkers were unchanged. Each pair sent two software refreshes. The first eight pairs completed without a window report. The ninth produced two `DEV_WINDOW` reports at each speed.

| Test | Time from REFRESH 1 to 17 | Limit in 5.8#10 and 9.2#4 |
| --- | --- | --- |
| `t_start_1600` | 7,000,000 ps | At most 16 in 15,600,000 ps |
| `t_start_2400` | 6,584,032 ps | At most 16 in 15,600,000 ps |

At `ddr_mc_base_test.svh:194–210` the caller charges a whole interval plus elapsed time on every disable. With POSTPONE 7 this rounds even a short round up to two commands. It discards overpayment and has no history of the last 16 refreshes. Keep the elapsed fraction across handoffs, count actual automatic and software commands through drain, and check both the gap and the rolling count before scheduling more. Add the eight and nine round cases at both speeds with retained data read after the last enable.

I checked the two profiles, MR order and values, rounding of waits, polling, and the DPI path. The host test covers the full and shortened waits. The C function `ddr_mc_refresh` sends the requested number using the supplied TRFC. The caller selects the count and passes the current setting after writes. Document this responsibility in `ddr_mc_driver.h`, including the need to account for time before a later enable. I found no incorrect profile constant or short startup wait.

## What the priority 1 tests can miss

In 7 to 13 I kept the checks and verdicts in place. Where I removed traffic or changed timing, the result describes a weakness of the goal. It does not say that the original stimulus was absent.

### 7. LOG-01 reads the error log too late

I registered `log_addr` once more on the way to `err_addr_addr_i` at `rtl/ddr_mc.sv:112`. In `t_log` the old address was visible for one cycle on 64 changes. All 80 bursts completed and the goal passed. Section 6.3#1 requires the change at the address handshake. At `ddr_mc_rule_tests.svh:661–665` the test waits for the whole burst before starting the APB read. Align APB setup with the refused address so that the access reads the next cycle. Repeat separately for ERR_INFO and ERR_ADDR, both directions and responses. Keep the existing checks of the second error and clears.

### 8. EN-03 checks the load before disable

At `ddr_mc_refresh_tests.svh:344–351` the scoreboard is four cycles behind and the APB access has yet to start. In `t_disable` I counted outstanding bursts and writes awaiting data at the actual edge accepting CTRL = 0. With the original timing, ten of eleven edges had eight reads and eight writes. One had eight and seven. With 560 cycles added just before the disable call, every edge had zero reads and at most one write. All four goals still passed. Sample at the accepted write and require eight of each and pending data on the same edge. For a short round, measure from the previous accepted enable through drain.

### 9. REF-02 credits an interruption before sending the request

At `ddr_mc_refresh_tests.svh:260–286` I removed just `run_axi(one)` from the branch with `read_status(100)`. All six interruptions were omitted and `t_refresh_idle` still reached all four goals. Line 277 only checks for debt before starting the read. Require the AR handshake during the TRFC of the second payment with debt still due. Observe renewed service after the request. For uninterrupted payment, distinguish five old units from four plus a new tick. For the held write, count payments after AW and before the last W beat of its first request.

### 10. SW-02 checks transport but can miss wrong decoding

At `ddr_mc_register_tests.svh:106–144`, `t_software` holds the DRAM in reset and disables `CMD_CKE` at both observation points. The scoreboard compares the raw bits at `ddr_mc_scoreboard.svh:396–399,584–589`. I changed `command_in` in `ddr_mc_spec.svh` to return ZQCL for code 6 even with A10 low. I logged 61 such decodes and the test passed. The goal counts accepted raw patterns. It cannot establish the separate legal-command cases of SW-02.

Keep the isolated raw test. Explicitly require both PRE forms, reject the ZQCL decode with A10 low, and check legal MR0 through MR6 and ZQCL with A10 high separately. Refer to the startup tests for legal operations they already exercise and count what the decoder observed. A raw port test with illegal software patterns cannot establish normal DRAM operation under 9#1.

### 11. AXI-02, AXI-03 and ORD-02 can lose required cases

I tried these stimulus changes separately in the respective tests of `ddr_mc_axi_tests.svh`. Each still reached both goals.

| Item and lines | Change that passed | What to require from handshakes |
| --- | --- | --- |
| AXI-02, 100–159 | In `t_lengths` keep only length 256, one start at byte 0 and the last legal position. Four bursts including the two initial writes sufficed. The two tests together also omit 128 beats from their lists | All ten listed lengths including 128 × 16 starts × both directions across the two tests. Check the final byte of the page separately |
| AXI-03, 182–217 | In `t_strobes` replace every single-byte and random strobe in the three rounds with FF. Keep the unaligned and masked cases | One-hot writes to all 16 bytes and both edges. Check the inverse mask at the pins or explicitly link the two edge checks in `tb_ddr_phy.sv:274,282` |
| ORD-02, 331–366 | In `t_read_after_write` leave all 60 target writes at FF/FF. No partial overwrite occurred | Cross full and partial writes with all five measured delays. Tie the pending write to the read of its line |

### 12. CMD-04 does not establish which stream reached the limit

At `ddr_mc_axi_tests.svh:405–438` the stream is always in two other banks. The target is in bank address `bank` and the stream uses a different address `other` in both groups. The same-bank conflict in the item is absent. At `ddr_mc_scoreboard.svh:531–538` a read with an empty write queue returns before recording its pass count. The limit check itself runs, but the maximum across the nine streams need not describe this read.

The seed 1 run with the counter fault recorded maxima of 0, 1, 4, 16 and 80. A separate writes-only variant failed the existing goals with maxima of 15 for settings 16 and 255. Preserve those failures. Add the same-bank case and record the target request’s passes by direction and bank relation, including pure reads.

### 13. Three register and limit goals cover less than their rows

- REG-ACCESS. `t_access` at `ddr_mc_rule_tests.svh:192–216` counts the settings and INT_ENABLE. It does not clear a set W1C bit. Link the clears in `t_events`, `t_irq` and `t_log` and require a witnessed 1 before and 0 after each one. Include CTRL, PINS and the writable command and clear bits in the two-value accounting.
- REG-LIMITS. At lines 101–129 the count of 21 is complete before either restricted state is tried. Only the upper legal value of each setting is then tried in those states. Exercise both endpoints and the representable neighbours against enabled, busy and idle states. Verify refusal and preservation with a value different from the old one where possible.
- LIM-05. `ddr_mc_limit_tests.svh:18–59` selects one speed and accepts any 12 exact rules. With the counter fault, `t_limits` at seed 1 reached all three goals at 1600 with TFAW and TRP_MRS absent from the exact hits. The author also records no exact TRP_MRS in the first regression. Aggregate exact hits per path and speed against LIM-08 across the named tests. Use directed isolated stimuli for paths the software cannot reach. The coverage implementation can follow in D6. Do not count this goal as proof of every bin.

### 14. REF-01 and REF-07 need the matching runs

The 12 intervals at both speeds and POSTPONE 7 in REF-01 come from `t_refresh_load` and `t_refresh_load_2400` under REF-07. REF-01 itself selects only `t_refresh_urgent` with TREFI 200. Conversely, neither load test nor `t_enable_long` under REF-07 hands control to software. `t_disable` under EN-03 does, with a randomly selected speed. The accelerated tests change the device interval at `ddr_mc_base_test.svh:77–85`.

Tie the two real-speed load runs to REF-01 and require retained data through disable and re-enable at both real speeds for REF-07. Keep the physical 7.8 µs in those runs. Link the existing isolated stimuli of D4 for the delay and window boundaries. Running only the tests of either row today can omit its required case.

## Other priority 1 rows

These are the checks I traced for the remaining rows. I found no further blocking case here. A directed sequence can exercise a case by construction even when its goal only records completion.

| Items | Evidence and limits |
| --- | --- |
| REG-RESET, REG-REFUSED, APB-01 | The reset reads cover both passes. The refusal loop tries 0 to 14 strobes, holes and misaligned offsets. The APB assertions and scoreboard stay active when errors are returned to the sequence |
| RST-01, EN-01, INIT-01 | The reset sequence uses one, two and ten edges and a pulse without an edge. The enable test targets all banks and counts idle refreshes. The startup test writes and reads 20 lines. See 5 for reset during a pending command |
| AXI-01, AXI-05, BAD-01 | The separate byte mirror checks known data. Channel assertions check stalled responses and prior write completion even before BREADY. The refused shapes run in both directions with each size. The inside boundary uses the final aligned word at size minus 8. Add a one-beat transfer at size minus 1 for the literal last byte in BAD-01 |
| MAP-01, ORD-01, CMD-01 | The map test also inspects stored lines. The scoreboard creates requests from AXI and matches the observed command to the oldest waiting request at that location and direction. The bank test tracks opened and closed banks. See 4 for the limit on passing |
| PHY-01, PHY-03, LIM-01, LIM-02, LIM-03 | Phase and adjacency goals are sampled on commands. The interface and pin rules run alongside. The three limit tests require six, ten and three exact paths respectively. The isolated one-slot violation for LIM-03 belongs to `ddr_rules_limits` |
| INT-02 | Both enable settings, refused reads and writes and both kinds of IDLE are driven. `late_refresh` also exercises REF_LATE with the block. Distinguish reaching 9 from keeping 9 on a further tick in the record of unconfirmed saturation. See 3 for concurrent sources |

## Rule switches and shared assumptions

I found no blanket report catcher or severity reduction. The manager timeout action exits the run. `t_pins` saves the two rule masks, disconnects the DRAM, masks RESET_LOW, CKE_WAIT and CKE_DROP, then checks restoration on return and at the end. Both CKE faults were detected. The raw software test needs the separate check in 10.

I found no additional common interpretation error across all four implementations. The port observations do not by themselves prove a unique hidden BUSY history or every ordering decision. Points 1 to 4 show where more evidence is available. In 6 the independent pin limit exposed an error that checking only the programmed interval would miss.

I would keep the longer arbitration delay of `axi_turn_lost` and the setting changes of `limits_window_hidden` and `top_twtr_short` in the directed D6 work identified by the author. Keep targeted tests for `regs_clear_wins` and `sched_rest_short` there too. Their detection by chance does not establish ACC-01 or EN-05. These do not replace the priority 1 corrections above.

## Runs and remaining limits

I used macOS, kirimasim 0.7.4 and UVM 2020.3.2 under `work/`. All integrated review runs used seed 1 without coverage.

| Run | Result |
| --- | --- |
| `python3 scripts/dv.py vplan check` | Both workbooks reported zero errors and zero warnings |
| `python3 tests/sims/run.py --only ddr_scoreboard driver_c` | Both printed `pass`. The scoreboard printed 162 parts and 174 checks. The C host printed 285 checks |
| `python3 scripts/dv.py sim --test NAME --seed 1` on the unchanged version | Eight finished and passed. I ran `t_start_1600`, `t_start_2400`, `t_log`, `t_counters`, `t_disable`, `t_refresh_idle`, `t_software` and `t_pins` |
| Same command on the design in 1 | All 46 names in `tb/sim.toml`, one build digest. All 46 result files gave `finish` with exit code 0. The two performance results were 14 and 957 cycles |
| `mutate.judge` in separate copies | 23 detections with the expected reports. All 19 `scb_` patches, `perf_latency_from_last`, `driver_cwl_high`, `top_cke_late` and `top_cke_twice` |

The author’s 105 passes are for `cc43591`. Since then the DRAM and both monitors changed. I did not repeat the full regression, all 37 RTL patches, the full power-up delays at the pins, Linux, formal checks or CI. After correcting the findings, rerun the probes above and `python3 scripts/dv.py regress --tag functional --jobs 4 --out work/review-d5-final` on the final revision. For full power-up use `power_up_ns` of −1 in the startup tests. Use the project checks on both platforms for the remaining runs. No approval is recorded.
