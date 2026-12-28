# D3 review of axi4_mgr

[日本語](review-d3.ja.md) · This English text is the main version.

2026-12-28 · Codex · [Request](d3-d4-review-request.md) · [Author's record](d3-axi4-mgr.md)

## Scope and runs

I read the changes of `e5d7eb3` and `4e27e8c`, the driver, sequences, item, monitor, assertions, coverage, self-test, patches, harness and mutation tests. I used [D3](../ddr/PLAN.md#steps), [2.3 and 9.1](../../vplan/spec.txt) and [Arm IHI 0022H](https://developer.arm.com/-/media/Arm%20Developer%20Community/PDF/IHI0022H_amba_axi_protocol_spec.pdf?hash=6325311012DDADF238C35A6C0FD734E520754F82&la=en&revision=71bd7c57-2ed7-487b-bc3e-68c4ab56fa5f#page=44) A3.1.2, A3.2.1–2, A3.3.1 and A3.4.1 for reset, handshakes, channel dependencies and bursts. This is a focused comparison. I did not audit every interface assertion against the standard, prove liveness or run the D5 integration.

I used a copy of `4e27e8c` under `work/` with kirimasim 0.7.4 and UVM 2020.3.2. All variants below were local to the review. File names below refer to `tb/agents/axi4_mgr/`, `tb/agents/axi4_mem/` and `tests/sims/agents/` unless qualified.

| Command or variant | Result |
| --- | --- |
| `python3 tests/sims/run.py --only axi4_mgr` and a separate run of `axi4_rules` | Both printed `pass`. Seeds 1 and 2 of the manager printed `CHECKS 35572` and `CHECKS 37032`. The negative parts deliberately provoke reports. I did not repeat seeds 3 to 24 |
| `python3 scripts/mutate.py --only` with all 12 names from `mutants/mgr_*.patch` | 12 printed `detected`. The two loose matches in `shapes` actually reported `ap_w_lanes` and `ap_aw_4k` respectively |
| `python3 -m unittest discover -s tests -p test_mutate.py` | 13 tests, `OK` |
| Extra parts before `fast` in the same self-test, run by the manager command for both seeds | The deliberate bus errors below produced `FAIL` with the stated labels. I also inspected the handshakes, the completed items and the raw reports separately |

## Findings

The driver belongs to the bench. No row is a `design` finding against the RTL. The first two affect what the test can write to the design and which faults it counts.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | other | `axi4_mgr_driver.svh:28–35,71–87,140–180` | D3, A3.2.1 | Stall AW and W, mute replies, set `max_silence=10` and send one single-beat write to 0x7000. After timeout `halted` skips every update. When READY returns, the frozen offer is accepted again on each edge. The item has already ended | Release both stalls at `wait_end()`. Ten falling edges later both seeds print `LATE timed_out=1 aw=8 writes=8` | Stop simulation on timeout or drain outstanding transfers exactly once and then require reset. Hold a stalled offer only until accepted. Test late READY and a partial burst |
| 2 | check | `scripts/mutate.py:106–126,171–186`, `tests/sims/harness.py:63–79` | D3 planted faults | A substring can match an absent diagnostic in a harness explanation, or an expected diagnostic from another part of seed 1. An unrelated failure is enough for the latter | Two extra patches with `--only probe_rejected probe_wrongpart`. Delete the `AXI4_MGR_STUCK` report. Zero matching raw errors, yet `detected … expected AXI4_MGR_STUCK, reported nothing`. Invert AWPROT and ask for `AXI4_STRAY`. `detected` cites the normal negative case, while `fast` failed on protection | Compare actual unexpected reports by seed and part with the baseline. Match the label and relevant message. Classify missing expected reports separately and test both examples |
| 3 | other | `axi4_mgr_driver.svh:41–50,71–80` | 9.1#2, D3 reset | With `max_reads=1` mute replies to 0x5000. Offer 0x6000 five clocks later, reset after five more. Clearing the first item frees a slot during reset. The blocked fetch does not recheck reset. The second address has never handshaken before reset | One reset edge gives `second_reset=0` and two accepted addresses in total. Two edges give `second_reset=1` and only one. Both seeds agree | Define whether to cancel or defer the waiting item. Check capacity and sampled reset together. Exercise both widths on reads and writes |
| 4 | other | `axi4_mgr_seqs.svh:78–95` | D3 sequence settings | With `longest=1`, WRAP rounds up to two and falls back to INCR without restoring the bound. `max_wait=0` can still draw one | 24 reads at 0x2000, WRAP and both late weights 100%. Seed 1 starts `type=1 beats=2 addr_wait=1 data_wait=0` | Bound the final length and handle zero wait explicitly. Assert the configured limits on generated items |
| 5 | check | `axi4_mgr_item.svh:36–43,55–58`, `tb_axi4_mgr.sv:177–221,265–324` | 2.3#7,9, D3 | The comparison follows the generated strobes. A generator can turn all writes into no-ops. Comparing individual responses also leaves the aggregate result untested | Separately replace the assignment from `beat_lanes` by zero, and `worst = resp[n]` by `worst = OKAY`. Both variants print `pass axi4_mgr` on the normal run | Predict the no-hole mask independently for every offset. Check selected sparse masks and `worst()` on mixed responses with the error first, middle and last |
| 6 | check | `axi4_pkg.sv:10–13`, `axi4_mgr_item.svh:11–19`, `axi4_mgr_driver.svh:90–110`, `axi4_if.sv:121–131` | 2.3#8, 9.1#3 | A consumer of the two-state item alone can mistake X for a valid zero. The enabled interface and monitor do report it on a used lane. The exception for unwritten input bytes requires care at the PHY boundary | Set the low byte to X on an OKAY read at 0x3000. `completed=1 worst=0 data=0000000000000000` with `ap_r_data_known` and `AXI4_UNKNOWN`. At 0x3001 the unused byte gave no report | Keep checks enabled. Use four-state bus samples and track initialized bytes and active lanes separately in D5. Test an X on a previously written byte |

## Other results and limits

- In normal operation I found no withdrawal of stalled VALID, change of its payload or dependency of a new VALID on READY. AW and W can lead each other. W stays in issue order. The 256-beat read and write had the expected span of 255 cycles. With replies held off I observed `accepted_r=8 accepted_w=8` together, with reads from 0x2001 and writes from 0x1003, strobes A8 then 00. All drained after release.
- A stray RID and an extra beat each gave `ap_r_wanted` and `AXI4_STRAY`. Early RLAST on beat one of two gave `ap_r_last` and then `AXI4_MGR_STUCK`. B before W gave `ap_b_wanted` and `AXI4_STRAY` with `done=0`. The driver counts beats from ARLEN. Keep the separate RLAST check.
- With both IDs open, data A under ID 2 and B under ID 1 completed both items with `open=0`. This order is legal. To detect exchanged payloads, preload distinct patterns and compare each address, beat and ID independently. A global silence counter cannot bound one starved ID under other traffic. Exercise that with a per-burst deadline in D5.
- The generic subordinate can take W early. Check 2.3#11 and #15 on every cycle in D5, including READY without VALID. The manager coverage samples the monitor's published items (`axi4_mgr_agent.svh:42–44`, `axi4_mgr_coverage.svh:25–26`). It does not establish correct service. D5 coverage remains unconfirmed until request counts, responses, outstanding depth and independent comparisons agree, including at reset and end of test.

## Second look, 2026-12-28

I read `e87f1f3` (mutation results and harness) and `9e6b7b6` (manager, self-test and patches), the [author's account](d3-axi4-mgr.md#after-the-review) and sections 2.3 and 9.1 at `9e6b7b6`. I used a `git archive` of that commit and disposable copies under `work/recheck-d3-9e6b7b6/` with kirimasim 0.7.4 and UVM 2020.3.2. The file names follow the first review. TB below is `tests/sims/agents/tb_axi4_mgr.sv`. I did not review D5, repeat seeds 3–24, run full CI or test other bus widths. These are findings about the bench. No approval is recorded.

| Run | Result |
| --- | --- |
| `python3 tests/sims/run.py --only axi4_mgr axi4_rules --out ...` | Both printed `pass`. Manager seeds 1 and 2 printed `CHECKS 71770` and `CHECKS 73520`. I used the manager command alone for the variants below. |
| `python3 -m unittest discover -s tests -p test_mutate.py` and the same with `test_sims.py` | 14 and 8 tests, both `OK`. |
| `python3 scripts/mutate.py --only` with all 18 names from `mutants/mgr_*.patch` and a fresh `--out` | All 18 printed `detected`. I checked the unexpected reports in the individual logs. The requested match occurred on both seeds for 17 faults and only on seed 1 for `mgr_page_crossed`. |

### What changed for points 1–6

1. With the original late READY, both seeds now give `LATE timed_out=1 aw=1 writes=1`. I also stalled AR, AW and W together, then released W alone after timeout. One beat arrived, with both addresses still held. After release I counted one AW, one AR, one data beat, no VALID left on those channels and no pending reply. `mgr_offer_frozen` failed in `taken after giving up`. A partial write can still require reset, as the driver documents. See 7 for the edge on which the driver gives up.
2. I repeated `scripts/mutate.py --only probe_rejected probe_wrongpart --out ...` with the two patches from the first review. Both now say `MISSED` as required. Suppressing the error gives `missing AXI4_MGR_STUCK`. Inverting AWPROT gives an unexpected protection error. The announced `AXI4_STRAY` never credits that patch. The two shape faults reported `ap_w_lanes` and `ap_aw_4k` in `shapes`. See 8 for a different source of text in the result.
3. The combined wait in `axi4_mgr_driver.svh:44–51` defers the item still waiting for room. The original 0x5000 and 0x6000 probe now gives `first=1 second_reset=0 second_done=1` and two addresses for both reset widths on both seeds. TB 498–516 covers reads and writes at one to three edges. `mgr_room_in_reset` breaks the check of the second completion.
4. The one-beat limit with forced WRAP and zero maximum wait now gives `type=1 beats=1 addr_wait=0 data_wait=0`. Besides the 45 settings in TB 339–355, I fixed the address at 0x2fff for 24 full-width writes each at limits 1, 3 and 5 with WRAP requested and both waits forced late at maximum zero. All had one beat, strobe 80 hex and no wait. Both new limit faults were detected.
5. The walk in TB 177–186 is independent of `beat_lanes`. TB 316–337 checks full masks, all holes, allowed lanes, a population count, fixed masks A5/00/18/81 and response priority at five positions. `mgr_strobes_none` and `mgr_worst_hidden` both fail here. See 10 for the sequence that calls the generator.
6. The new item comment is accurate. Repeating the used-byte X at 0x3000 still gives zero in the item and both `ap_r_data_known` and `AXI4_UNKNOWN` on the bus. The deliberate X and early B made this separate probe fail as expected. The protection depends on enabled checks.

### Further findings

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 7 | other | `axi4_mgr_driver.svh:28–36,141–189` | D3 timeout contract | `drive` schedules a first offer before `watch` gives up on the same edge. A write can start after its item has already ended. This is distinct from preserving an existing stalled VALID. | A below, `end_cycle=51 first_valid=52`, one write accepted. | Decide timeout after sampled handshakes and before scheduling new offers. On timeout retain only offers already on the bus. |
| 8 | check | `scripts/mutate.py:123–131,187–194`, `tests/sims/sims_common.py:45–50` | D3 planted faults | The harness explanation `no part breaks` can still count as a report of a named assertion. Also, adding formatted faults without their seed loses the seed in 10 of the 18 summary lines. | B below, `detected  quiet  no part breaks ap_quiet`, zero occurrences in the raw log. | For tests with parts, match only structured faults with seed, part, kind and diagnostic. Keep other reasons for explaining the failed run. |
| 9 | check | TB 473–495, `scripts/verdict.py:65–86` | D3 timeout reports | The one-beat and interrupted four-beat cases share one expected label. One report satisfies both cases. | C below, only the first case reports, yet `pass axi4_mgr`. | Give each case its own part with its own expected report. |
| 10 | check | `axi4_mgr_seqs.svh:96`, TB 299–337, 357–369 | D3 sequence settings, 2.3#7 | The random sequence can ignore `with_holes` entirely. The direct item tests still exercise holes and the generated writes remain legal. | D below, `pass axi4_mgr` with `CHECKS 69923` and `CHECKS 70854`. | Check the sequence at both extremes on aligned full-width writes and count the bus masks. |

### Reproductions

- A. Before `fast`, leave READY high, mute replies and set `max_silence=10`. Send a single-beat write to 0x7000 with both waits set to 8, 9 or 10, resetting between runs. At 8 the write was accepted before timeout. At 9 neither VALID was up at timeout. Both rose in the next cycle and the subordinate accepted the write. At 10 no write arrived. Both seeds agreed. In a copy I called `watch()` after `requests()`, then `if (halted) let_go(); else drive();`. No new write arrived at 9, the stalled transfers above still completed once and the full manager self-test passed both seeds.
- B. For `python3 scripts/mutate.py --only quiet --out ...` add just `ap_quiet: assert property (1'b1);` before `ap_aw_hold` in `axi4_if.sv`. Use `Check: axi4_rules` and `Expects: ap_quiet`. The good and changed logs have the same 100 part markers and error texts combined, ignoring source locations. `part_faults` returns an empty list for each. The harness correctly flags an unexercised assertion. Mutation matching credits that explanation even though the assertion cannot fail.
- C. Guard only the report at `axi4_mgr_driver.svh:188` with `if (w_beat == 0)`. Leave `give_up` unconditional. The total number of stuck reports falls from three to two on each seed. The normal check counts remain unchanged.
- D. Replace the call at `axi4_mgr_seqs.svh:96` with `t.choose_data(0)` for writes. In a separate probe send 64 single-beat writes at 0x2000 per setting. With `with_holes=0` all observed masks were FF. At 100, the original sequence produced 60 and 56 masks other than FF on the two seeds. The changed one gave zero on each seed and failed the added check.

## Third look, 2026-12-28

I compared `fc19d5b` and `c378332` with points 7–10 and the [author's record](d3-axi4-mgr.md#after-the-second-look). The submitted driver handles the cases below. I found one additional gap in the self-test. All experiments used copies of `c378332` under `work/` with kirimasim 0.7.4.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 11 | check | `tb_axi4_mgr.sv:508–525` | D3 timeout contract | All 21 cases of a first offer near timeout send writes. The earlier stalled AR is already valid when the driver gives up. A first AR after timeout escapes both checks. | In a copy restore `drive(); watch();` only when `ar_todo` is nonempty and both write queues are empty. The original self-test still reports `pass axi4_mgr`, with 74,364 and 76,288 checks. | Also test a single read with READY high, replies muted and address waits around the timeout. Check the first ARVALID cycle and any acceptance against the end of the item. |

With `max_silence=10` and a reset between waits 8, 9 and 10, the submitted driver produced one read at 8 and none at 9 or 10. The changed copy at 9 gave `end=54 valid=55 reads=1`. Comparing the observed AR cycle with the end produced `AR cycle: got 55, expected 0 to 54` on both seeds. This failure concerns the changed copy alone.

### Points 7–10

- 7. The driver processes sampled answers and requests before deciding whether to halt. On timeout it keeps the stalled offers and makes no fresh ones. Repeating A with equal write waits 8, 9 and 10 gave respectively one, zero and zero writes. In a separate run with all three channels stalled, releasing W alone gave `data=1 valids=110`. Releasing the addresses gave `aw=1 ar=1 data=1 valids=000 pending_r=0 pending_b=0`.
- 8. I repeated B and the rename to `ap_aw_stable`. Both `quiet` and `absent_label` printed `MISSED` with the unexercised assertion as an explanation. The manager detections now include the seed. For tests with parts I checked the requested matches against the separate logs.
- 9. The two interrupted writes have separate parts. `mgr_stuck_once` gave `taken after giving up, 4 beats: missing AXI4_MGR_STUCK` on each seed.
- 10. The new aligned writes distinguish masks at both settings. `mgr_holes_ignored` gave `writes with holes: got 0, expected 40 to 64`. The threshold checks these runs and does not establish a distribution.

### Runs and limits

`python3 tests/sims/run.py --only axi4_mgr axi4_rules` reported two pass lines, with `CHECKS 74364` and `CHECKS 76288` for the manager. `python3 -m unittest discover -s tests -p test_mutate.py` and the same with `test_sims.py` reported 14 and 8 tests, both OK. `python3 scripts/mutate.py --only` with all 21 names from `mutants/mgr_*.patch` reported 21 detected. Twenty had the expected fault on both seeds, including `mgr_offer_after_end`. Only seed 1 had it for `mgr_page_crossed`.

I did not repeat full CI, review D5 or establish coverage of every overlap of reset, timeout and backpressure. To extend 11, vary ARREADY and interleave unrelated write handshakes while counting consecutive silent cycles. No approval is recorded.

## Mutation detection across variants, 2026-12-28

I checked `f2e29d3` here because it extends the matcher in 2 and 8. A patch can still receive credit without its requested failure. The change to read every log works for the three existing edge cases below. The loose matching predates this change. It can now also end the run early.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 12 | check | `scripts/mutate.py:109–134,187–198`, `tests/sims/harness.py:48–57`, `sims_ddr_mc.py:63–68` | Mutation contract, D2/D3 | An elaboration error can both stop the variants and earn a detection. For tests without part markers, a variant argument or a status explanation can also count as a report. | E and V below | Keep the result and diagnostics together for each variant. Require evidence from a failed simulation. Keep build errors, run arguments and harness explanations outside the match. Use the same rule for stopping and scoring. |
| 13 | check | `scripts/mutate.py:190–192` | Mutation contract, assertion labels | Asking for `ap_trc` also accepts `ap_trcd`. These protect different waits. | L below | Match an assertion label exactly, including in a self-test fault. Keep substring matching for message text. Test these two names together. |

### Evidence

E. In a copy, change `trcd` to `ap_trc` in `rtl/mc_bank.sv:55`. With `Check: mc_waits` and `Expects: ap_trc`, `python3 scripts/mutate.py --only bad_name bad_rtl` gave `detected` for the undeclared identifier and `MISSED` for the same typo spelled `TRCD_cw`. The first result file says `stage=elaboration`, `exit_code=2`. With `ddr_mc_edges`, `judge` returned 0 after just one log, at the same stage. The clean control ran all five variants.

V. With `ddr_mc_edges` the first matching reports for `init_wait_short`, `top_write_error_lost` and `dfi_enable_after_reset` came in parts 0, 2 and 4. I checked the raw errors, the result files and the log counts of 1, 3 and 5. Changing only `Expects` on copies of the first patch to `+PART=0` and `exit code 1` gave `detected` after five runs and one run respectively. Neither text occurs in the 16 error messages. The simulator reached `finish`. The harness adds `exit code 1, without a normal end` even then. With `TURN:` all five ran and the result was `MISSED`.

L. In the assignment in E, change `+ trcd - 5'd4` to `+ trcd - 5'd5`. This shortens the ACT-to-column wait. In `mc_waits` the failure locations include line 143 (`ap_trcd`) and exclude line 145 (`ap_trc`). Asking for either label gave `detected` with `ap_trcd`. The existing `bank_trc_lost` control did break `ap_trc`. The short column wait with `Check: ddr_mc_rand` and `Expects: ap_trc` gave `detected  short_top  ap_trcd`. All five variants reached `finish` and none reported line 145.

Replaying the five saved variants through `_design` with only `simulate` replaced by their recorded results exposed a separate cost. With `SIMS_STOP_AT` set to `cycle 258 of 4097`, the first variant contains that text at errors 13–16, yet all five run. `counted` returns just the first five errors and a status. The final matcher can see the later reports. Limit only the displayed summary.

I used copies in `work/` and kirimasim 0.7.4. `python3 -m unittest discover -s tests -p test_mutate.py` and the same with `test_sims.py` reported 14 and 10 tests, both OK. I checked selected simulations. I did not rerun all mutants, the item and formal modes or full CI. For a regression, require the three edge detections above and reject the negative controls, checking the failing variant and simulation stage in each case.

## Fourth look, 2026-12-28

I checked point 11 at `3ab3171` against the [author's record](d3-axi4-mgr.md#after-the-third-look). Case 3 now catches the first read address after timeout. The submitted driver handled the boundary cases below. I found a gap in the opposite direction in the self-test.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 14 | check | `tb_axi4_mgr.sv:511–523` | D3 address wait and timeout | Case 3 checks the cycle only when a read was accepted. Suppressing the last timely AR avoids the comparison. With replies muted the item times out either way. | At wait 8 the changed driver below gets `pass axi4_mgr` with zero reads. | In this single-read case with READY high and `max_silence=10` require exactly one acceptance at waits 7 and 8, zero at 9–13. Retain the first VALID cycle check. Count separately when READY can stall. |

### Evidence for 11 and 14

- `python3 tests/sims/run.py --only axi4_mgr axi4_rules` gave two pass lines. The manager gave `CHECKS 74380` and `CHECKS 76304`. Each of the seven new parts reported its own `AXI4_MGR_STUCK` on each seed.
- `python3 scripts/mutate.py --only mgr_read_after_end mgr_offer_after_end` detected both. For the read patch I checked the unexpected `CHECK` on both seeds at wait 9. The first AR was at 12563 after end 12562 and at 13087 after end 13086. Repeating my earlier read-only reversal of `watch` and `drive` also failed there. The isolated waits 8, 9 and 10 again yielded 1, 0 and 0 reads with the submitted driver. The reversal again gave `end=54 valid=55 reads=1` at 9.
- For 14, in a copy prefix the AR condition at `axi4_mgr_driver.svh:147` with `(cfg.max_silence == 0 || silence + 1 < cfg.max_silence) &&`. This inhibits a fresh offer one cycle early. The self-test gave `CHECKS 74379` and `CHECKS 76303`. Adding the count above in case 3 gave `accepted reads: got 0, expected 1` only at wait 8 on both seeds. With that extra check the submitted driver gave `CHECKS 74387` and `CHECKS 76311`. Its wait-8 handshakes were at 12516 and 13040, each ten cycles before timeout.
- Holding ARREADY low through timeout gave a first VALID at 18 and a single acceptance at 20 after release for wait 8. No read followed at 9 or 10. With READY high and an independent write sent four cycles after the read request, each of the three waits yielded one read and one write. Both seeds gave `CHECKS 34` in this separate probe.

I used copies under `work/` with kirimasim 0.7.4. I did not rerun every manager patch or full CI. To extend this check, vary the silence limit and measure the remaining wait from the last handshake. No approval is recorded.

## Follow-up on 12 and 13, 2026-12-28

I replayed the logs and result files from E, V, L and both manager patches above through `990a398`. I substituted the saved runs for the simulator, supplied a failing process status and a harness explanation, and compared `judge` with `nothing_more_to_learn`. This tests the decision on that evidence. It does not time a new run.

- 12. Neither elaboration error counted. Neither `+PART=0` nor `exit code 1` counted. The three real reports still matched in parts 0, 2 and 4. The first log now also stops the search for `cycle 258 of 4097`, first seen at error 13.
- 13. The short column wait no longer matched `ap_trc` in either simulation. `ap_trcd` still matched it, and `bank_trc_lost` still matched `ap_trc`. Both manager patches matched their unexpected reports on each saved seed. The stop and detection decisions agreed in all 15 comparisons.

`test_mutate.py` and `test_sims.py` gave 14 and 10 tests, both OK. These checks cover the examples above. I did not repeat full CI or validate the item path. For that path, run a measurement failure and an elaboration failure separately and check which one earns credit.

## Live runs of the matcher, 2026-12-28

I rechecked `990a398` with fresh simulations. Points 12 and 13 still have the results above. The shared rule uses word boundaries. It can receive a missing report from an incomplete part or a wrong assertion name from a source location. Both problems precede the comparison of names.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 15 | check | `scripts/evidence.py:32–37`, `scripts/verdict.py:71–88` | D3 mutation contract | End of file closes the last part even when the run broke off before the expected check. A missing report can then earn credit while the assertion is intact. | A below, only 5 of 52 parts. | For missing evidence require the part to have ended, e.g. by a following part marker or a verified completion marker. Treat a truncated last part as incomplete. A normal finish reason alone is insufficient. |
| 16 | check | `scripts/evidence.py:26–29`, `scripts/sim.py:183–194` | Mutation contract, labels | The backward scan for a multiline property can attribute an unlabelled failure to a previous complete assertion. The resulting name matches exactly. | B below, 6,000 failures on line 56, zero on 54. | Resolve the statement containing the failing location. Stop at an intervening statement boundary or another assertion. Leave ambiguous locations unnamed. |

A. With `Check: axi4_rules` and `Expects: ready_known: missing ap_ready_known` add `always @(negedge clk) if (rst_n && $isunknown(wready)) $fatal(1, "STOP: cannot sample WREADY");` before `ap_ready_known` in `axi4_if.sv`. In a separate copy use `$finish;` there. Both gave `detected` after part 5 at 3690 ns, before the unchanged assertion would sample at 3695 ns. The two result files say `fatal` and `finish`. The control reached `PART end:` at the end of the 52 parts. Making only the assertion always true also reached the end and correctly counted as missing.

B. With `Check: mc_map` and `Expects: ap_map2` insert `assert property (@(posedge clk) rst_n |-> mode != 2'd1);` at `rtl/mc_map.sv:56`. Only the new assertion failed. The result was `detected  unlabelled  ap_map2`. Adding `ap_control:` to that line gave `MISSED` with the same 6,000 failures. The existing `map_bank_or` gave 2,824 failures on line 54 and was correctly detected.

I used `python3 scripts/mutate.py --only` in copies under `work/` with kirimasim 0.7.4. For `mgr_read_after_end`, after making the local UVM release available, the clean control ran both seeds. The patch ran only seed 1 and gave the expected address-cycle error at wait 9. I did not rerun the full mutation suite or CI. Add A and B to the regression and check both the result and the stop decision.

## Fifth look, 2026-12-28

I checked point 14 at `1f6fcce`. The new counts catch the lost AR. The submitted driver also restarted its silence count on a handshake at the limit. I found one more gap in the self-test of that boundary.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 17 | check | `tb_axi4_mgr.sv:512–528` | D3, `axi4_mgr_cfg.svh:18–21` | With replies muted, timing out on the very edge that accepts the last timely transfer satisfies both counts and the upper bounds on the cycles. The transfer should restart the wait. | Four cases per seed below. With replies enabled a successful read becomes a timeout in the changed copy. | In these single-burst cases with READY high, check that `t.end_cycle` is `max_silence` cycles after the last observed handshake, including W before AW. Add a read answered one cycle after the boundary handshake. |

### Point 14

I recorded AR, AW and W at the bus, separately from the queues used by the checks. I counted consecutive empty cycles, restarting on any handshake before testing the limit. At `max_silence=10` the first acceptance of the channel without a wait moves the deadline by two cycles in cases 0 and 1. These are the observed acceptances with waits 7–13 on both seeds.

| Case | Waits 7–8 | Waits 9–10 | Waits 11–13 |
| --- | --- | --- | --- |
| 0, AW delayed | W then AW | W then AW | W only |
| 1, W delayed | AW then W | AW then W | AW only |
| 2, both delayed | AW and W together | none | none |
| 3, AR delayed | AR only | none | none |

Each seed gave 13 AW, 13 W and 2 AR across 28 cases. I also varied the limit from 3 through 16 and the wait from three below to three above each limit. All 392 cases per seed matched the channels, handshake cycles and end cycles calculated separately. The extended run gave `CHECKS 1960` on each seed.

`python3 tests/sims/run.py --only axi4_mgr axi4_rules` gave two pass lines, with `CHECKS 74436` and `CHECKS 76360` for the manager. `python3 scripts/mutate.py --only` detected `mgr_read_lost_at_end`, `mgr_offer_after_end`, `mgr_read_after_end`, `mgr_silence_long` and `mgr_offer_frozen`. The first stopped after seed 1. Running it separately on both seeds gave a single unexpected `CHECK` each, case 3 wait 8, zero addresses instead of one. The later runner at `64d3ef8` also detected this patch on seed 1.

### Reproduction for 17

In a copy at `axi4_mgr_driver.svh:186` replace `moved` in the update of `silence` with `(moved && (cfg.max_silence == 0 || silence + 1 < cfg.max_silence))`. This gives expiry priority over a simultaneous handshake. The unchanged self-test still printed `pass axi4_mgr` with the same check counts. In cases 0 and 1 at wait 10 and cases 2 and 3 at wait 8, the end coincided with the last acceptance. Adding the elapsed-cycle check in a copy caught exactly these four per seed. The submitted driver passed with `CHECKS 74454` and `CHECKS 76378`.

In a separate one-beat read with wait 8, READY high, limit 10 and replies enabled, both versions accepted AR at 15 and R at 16 on both seeds. The submitted item completed at 16. The changed one timed out at 15 and returned no data.

I used kirimasim 0.7.4 in copies under `work/`. I did not rerun all manager patches or full CI. For stalled READY, record the first VALID separately and restart the count only on an actual handshake. No approval is recorded.

## Follow-up on 15–17, 2026-12-28

I repeated A and B at `5fef4f8` with the shared matcher renamed to `scripts/detection.py` in `b4ce707`. Both earlier false detections were gone. The tests in `test_mutate.py`, `test_sim.py` and `test_sims.py` gave 14, 19 and 10 tests, all OK.

- 15. Both the fatal exit and the early finish stopped in part 5 of 52. Neither earned credit for `ready_known: missing ap_ready_known`. The reason printed for the early finish can still mention the absence. The detection decision excludes it. With the assertion made silent and the run reaching `PART end:`, it counted.
- 16. The 6,000 failures at line 56 yielded no label in the unlabelled case and only `ap_control` in the labelled control. Neither matched `ap_map2`. The 2,824 failures of `map_bank_or` on line 54 still matched. I also supplied synthetic locations at 220 lines starting with a labelled assert, assume or cover property in the project sources. All returned the declared name for assertions and assumptions, or no name for covers.
- `python3 scripts/mutate.py --only` gave four `MISSED` and two `detected`, exit 1 as expected for this mixture of controls. I called `nothing_more_to_learn` on all six runs. Only the two detections would stop the search. With nine additional synthetic logs the stop decision agreed with `judge` each time. A later part or a final `CHECKS 8` allowed a missing report to count. A count before the last part did not. An actual unexpected fatal report in the unfinished part still counted for its own text.

### Boundary handshake

`17ba240` arrived during this check. The test now measures from the last handshake, including a beat accepted before its address. The clean manager runs gave `CHECKS 74504` and `CHECKS 76428`. Both `mgr_limit_before_move` and `mgr_read_lost_at_end` were detected on seed 1. The first gave zero elapsed cycles instead of ten in exactly the four boundary cases of 17. The second failed the address count in case 3 at wait 8.

I also ran the new read and write with a reset between them, so a bad read could not leave the driver halted for the write. On both seeds the submitted driver completed the read at 16 after AR at 15 and the write at 38 after AW and W at 37. With the first patch the read timed out at 15 and the write at 36, each on its handshake, with the reply one cycle later. This reproduces the distinction in 17.

I used copies in `work/` with kirimasim 0.7.4. I did not rerun full CI or every patch. The location trial covers the labelled property lines scanned. For macro expansions and other source layouts, check the location printed by a real failure in each layout. No approval is recorded.
