# D5 review of the system bench

[日本語](review-d5.ja.md) · This English text is the main version.

2026-12-28 · Codex · [Request](d5-review-request.md) · [Author’s record](d5-bench.md)

## Result

The [second look](#second-look-at-d5) covers the corrections through `de4df7e`. All 15 findings and both additional cases are resolved. The original review follows.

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

## Second look at D5

2026-12-28 · Codex, in the session of the first review. Under [Q-41](questions.md) a separate Codex session took over the corrections of the bench from Claude Code. I kept the changes that I made to reproduce faults in disposable copies under `work/`. I used macOS, kirimasim 0.7.4 and UVM 2020.3.2.

### Corrections on main

I checked the changes through `ae85d7f` on `318b1cf`. I replayed the short input sequences from the first review against the updated scoreboard and checked for the expected report for each fault. The self-test of the repository separately checks the expected messages.

| Point | What changed and what I found |
| --- | --- |
| 1 | `ddr_mc_busy_count` samples BUSY and the count at the inputs of the two registers, checks the next edge and checks the read path. The clear comes from an accepted APB write. `top_busy_counted_late` changes the input of the counter, leaving the observed BUSY alone. The full local check on `318b1cf` detected all 197 patches, this one included. |
| 2 | The second read now has to fit the history. `STAT_REF` of 1 then 0 in cycles 9 and 11 and `STAT_CYCLES` of 5 then 2 or 2 then 6 in 16 and 18 all gave `SCB_REGISTER`. The controls 0 then 1 and 2 then 2 stayed quiet. I checked the clear bounds and the self-test at wrap. I did not simulate four billion cycles. |
| 3 | The eight simultaneous observations of irq and the two status bits now split into four accepted and four rejected, including a report when irq was high and both status bits were zero. See 15 for a separate case across a clear. |
| 4 | Both placements of AR, at 14 and at 18, gave `SCB_PASS` with limits 0 and 1. Neither did with 2. The check keeps the order constraints of earlier commands. It can report the conflict at the service of W0, when the order of the two passes is settled. |
| 5 | Reset in 8, 9, 10 or 11 cut the window short without a report. Reset in 12 or 13 still gave `SCB_SW_CMD`. |
| 6, 14 | In the startup tests with seed 1 I repeated nine immediate disables and enables after the first readback, then read all 20 lines again. Both speeds passed with the pin rules on. The software now carries elapsed time across a handoff and includes commands during drain. REF-01 selects both load runs with the physical interval plus the accelerated run. REF-07 selects both handoff runs and names the isolated tests for the boundaries. Both rows remain draft. The two workbooks had zero errors and warnings in `dv.py vplan check`. |

### 15. One interrupt event can survive its own clear

On `318b1cf` I enabled AXI_ERR in cycle 9 and sent one refused AR in 12. In 13 irq already showed the event. A write of 1 cleared that bit at the end of 13. With no second event, leaving irq high and reading 1 in 16 gave no report. The scoreboard could use the same event again at the end of its two-cycle window. Under 4.1#5 and #7 and 5.9#4 and #7, a first assertion coincident with the clear can win. An assertion already observed for that one event cannot do so again.

I varied the refused AR cycles over {12}, {12, 13}, {12, 14} and {12, 13, 14}, cleared in 13 or 14, and tried all 16 irq patterns in 13 through 16. I held the final value through a read in 18 and a clear in 20. For each event I enumerated the two possible assertion edges, once per event, applying a simultaneous set after the clear. Of 128 traces the old scoreboard accepted all 25 legal ones and missed two of the 103 illegal ones. Both misses kept irq high throughout, cleared in 13 and had a refusal in 12, with or without another in 14.

On `87264df` the scoreboard tracked which events had fired in each possible state. It accepted exactly those 25 and rejected all 103 others. The eight observations in point 3 still gave the expected results. The scoreboard self-test passed with 205 parts and 223 checks, including a comparison with enumeration in 4,000 ordering cases. The C host test passed with 285 checks.

### Handoff, register and bus tests

| Point | Evidence |
| --- | --- |
| 6 | I traced the two patches in `8078b04` to the pin reports in the author's runs. Charging two REFRESH commands on each return and bypassing the room check gave `DEV_WINDOW`. Forgetting partial intervals on each enable gave `DEV_GAP` and `DEV_POSTPONED`. Both handoff tests failed in both cases. The three unmodified REF-07 tests passed. |
| 7 | In `7cf4358`, `t_log` measures the actual handshakes. It needs both log registers, each direction and each response at a delay of one cycle. The initial patch in the work branch did not compile. That failed build is no detection. The corrected version declares its delayed signal before use. |
| 8 | In `f5ad170` the count includes the handshakes on the edge accepting disable and the short round ends at a BUSY read of 0. The author's seed 1 log showed 11 of 11 full queues. In my copy with a delay of 560 cycles the count was 0 of 11. Both the load and the missing data goals gave `GOAL_OPEN` even though the 11 rounds were short. |
| 9 | The monitor now counts the old debt at the last column of the stream and checks the time of the first payment against early retirement. It places the AR handshake inside the second TRFC and requires a READ before payment resumes. The original seed 1 log showed six interruptions and six resumptions. I delayed the added read by 40 cycles and removed the data delay of the held write. Both goals failed, while the six uninterrupted cases remained. The author's omission of AR also failed. |
| 10 | `ac0bf40` separates startup, both PRE forms and a software refresh on the attached device from the raw patterns in reset. The monitor checks the decoded modes and A10. Both rule masks are restored after the raw part. |
| 11 | `d8c7e6a` measures the ten lengths including 128, 16 starts and both directions on completed monitor items, excluding the fill. It checks page end separately. The two inverse mask comparisons at the pins are in `tests/sims/ddr/tb_ddr_phy.sv`, lines 274 and 282. For ORD-02 both sets of five delay bits were full at seed 1, with 45 reads before the WRITE in the author's log. I checked the negative logs too. Keeping only length 256 at start 0, taking away the one-byte masks, and using full writes only each left the corresponding goal open. |

On `ac0bf40` I ran `scripts/mutate.py --only top_busy_counted_late top_log_addr_late scb_zqcl_short scb_irq_forgotten scb_irq_reused` in a fresh copy with its own output directory. All five printed `detected`. The first three named BUSY_COUNT, LOG_LATE and SW_DECODE. The last two failed the self-test for a missing SCB_REGISTER and SCB_IRQ respectively. The clean versions of STAT-01, LOG-01 and SW-02 each passed both seeds.

I also replaced just the 128-beat length by 127 in `t_lengths_between`. The run failed with LENGTH for the missing 128 beats and GOAL_OPEN.

### Pass counts, registers and the last byte

- 12, `ffc49db`. The scoreboard watches the first command to the selected location and direction. The test verifies the target and 40 stream bursts per trial at the AXI monitor. It requires 30 combinations of five actual settings, three direction pairs and two bank relations. The same-bank and writes-only omissions failed separately. The latter still failed to reach 16 and to exceed 16 at 255.
- 13, `ae1dc8b`. REG-LIMITS checks the two endpoints of each of 22 fields and 21 representable neighbours, in each of the idle, enabled and busy states. I omitted just the low SCHED endpoint while busy. The counts were 65, 65, 64 and only the busy goal failed. Replacing the write of 1 to STAT_CLEAR by 0 in REG-ACCESS instead gave ACCESS at 0x064 and GOAL_OPEN. The W1C observation requires a read of 1, an accepted write of 1 and a read of 0. The event and log tests supply these observations.
- INT-02 now reads debt 9, clears REF_LATE, waits 65 cycles at TREFI 64, checks that debt is still 9 and the flag is clear, and requires a window with no intervening REFRESH. BAD-01 in `d687808` uses a single beat at size minus 1 for both directions. It inverts the final byte, requires strobe 0x80 and checks the other seven bytes of the aligned word.

In the final functional runs all four seeds of `t_disable` showed full queues on all eleven disables. All three seeds of `t_refresh_idle` showed six interruptions during the second TRFC and six resumptions. In each speed profile, `t_hand_over` or its 2400 variant used 10 software refreshes and no automatic ones over 12 partial intervals. In the loaded part each observed three postponed refreshes and three automatic payments during drain.

### Timing limits and the final regression

For point 13 the original goal for each run stays in place. I checked the new [LIM-05 calculation](../../tests/sims/bench/check_ddr_limits.py) against the paths of section 5.7. The counts must be sampled after the end of traffic and the final drain. In the earlier timing trial the third seed of `t_limits` had no exact TRC_REF before drain and one afterwards. The final version takes the count in the report phase, together with the list of unobserved limits.

On `de4df7e` I ran the following checks.

| Check | Result |
| --- | --- |
| `python3 scripts/dv.py regress --tag functional --jobs 4 --out work/review-d5-final` | The run list matched the exported plan exactly. All 107 simulations of 48 tests passed on the first attempt. All 33 priority 1 items and four others passed. The 75 other items were not run. |
| `ddr_rules_limits`, `ddr_scoreboard`, `driver_c` in `tests/sims/run.py` | All passed. The counts were 4,141, 223 and 285 checks. |
| `check_ddr_limits.py` with the regression's `sim` directory and the D4 self-test output | The 14 runs of four tests covered 19 paths exactly at each speed. For TRP_MRS the isolated test had 20 exact and 20 one-slot-short cases per speed. The calculation printed `pass LIM-05 exact paths`. |
| Six changes in separate copies of the timing evidence | The calculation rejected each change. I removed a run, repeated one, marked one failed, changed a build digest, deleted one exact TRP_MRS case and removed all exact TRCD hits at 1600 from both the counts and the accompanying rule summaries. |
| `t_start_1600`, seed 1, with `power_up_ns = -1` and passive timestamps in a copy | Passed. At the pins RESET_n rose at 200,098,125 ps and CKE rose 500,030,000 ps later. The simulation finished at 703,270 ns. |
| `python3 tools/local_ci.py` in a clean worktree | Exit code 0. Thirteen checks passed. There was nothing to check for `unr` and `init`. The mutation run detected all 202 planted bugs. Across 11 formal targets, 109 assertions held to the specified depths and 43 covers were reached. Both engines supplied 71 results and kirimasim-formal alone supplied 81. |

No point of this review remains open. I found no new fault of the RTL. This is a review of D5. The wider coverage goals, the remaining directed faults and the nightly runs still belong to D6. I did not check the corrected version on Linux or record any approval. After an authorized push, check the Ubuntu jobs of the CI and Formal workflows on the same revision.
