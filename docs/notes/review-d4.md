# D4 review of the PHY, DRAM and ddr_rules

[日本語](review-d4.ja.md) · This English text is the main version.

2026-12-28 · Codex · [Request](d3-d4-review-request.md) · [Model record](d4-model.md) · [Checker record](d4-rules.md)

## Scope and runs

I reviewed `57b555f` through `9a7bab7` in a copy of `9a7bab7` under `work/`. I used the [plan](../ddr/PLAN.md#steps), [specification](../../vplan/spec.txt) 2.4, 3, 5.1–5.3, 5.6–5.8, 9.1–9.3 and the sources below. I wrote down my expectations before opening the D4 implementations. I had already reviewed D2 and answered the questions. I read the shared interfaces, both models, both monitors, checker, test drivers, tests, harness and patches. I compared the command, bank, timing, data and refresh paths in `rtl/mc_*.sv` and `rtl/ddr_mc.sv`. Clause numbers below use `8864f91`. Its 5.7#11 and the wider rule in #23 postdate the reviewed code. Findings 1 and 2 describe the pending Q-13 and Q-11 work.

| Run with kirimasim 0.7.4 | Result |
| --- | --- |
| `python3 tests/sims/run.py --only ddr_dram ddr_dram_2400 ddr_dram_reports ddr_phy ddr_phy_2400 ddr_phy_reports` | Six `pass`. The two DRAM speed runs printed 346911 and 346659 checks. The PHY also ran at 3333 ps. The negative tests include CL and CWL off by one in either direction |
| Same command with `ddr_mon ddr_rules_limits ddr_rules_state ddr_rules_start ddr_rules_refresh ddr_rules_random` | Six `pass`. In order, 172983, 3044, 400, 241, 152 and 22 checks |
| `python3 scripts/mutate.py --only` with the 35 patch names added between `e13b659` and `9a7bab7` | 35 `detected`. For each I also found the requested string in an actual error line of the mutant log. `python3 -m unittest discover -s tests -p test_mutate.py` gave 13 tests, `OK` in this copy |
| Review variants, seed 1, using `slot_driver.sv` or `tb_ddr_phy.sv` under `tests/sims/ddr/`, `--timescale=1ns/1ps --top=tb --max-time=1ms` | Results below. I joined both monitors and checkers to the actual D4 PHY and DRAM with a synthetic command source. I held the control inputs at disabled and busy in this connection. No RTL or UVM integration claim |

I did not run D5, Linux, a second simulator, physical training or electrical timing tests. Use D5 for the checks across interfaces below and a separately sourced device model in D7 for pin timing. I did not inspect session transcripts or the files of the D0 trials.

## Findings

Places are relative to `tb/ddr/` at `9a7bab7`. None establishes a new RTL `design` fault. Rows 3 and 4 affect ordinary use of the checker even with all the default checks enabled.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | check | `ddr_rules.sv:272–292,326–340` | 5.7#11 | PRE starts no TRP check on MRS or ZQCL. Checking that banks are closed does not enforce recovery time | With TRP 11 and just the limit rules on, PRE of bank 1 to MR3 or ZQCL at distances 8 and 12, both phase 0, gave zero reports at both places. So did 10 and 11 | Check both commands against every applicable PRE, including PREA on open banks. Test the exact limit and one short, and the phase-0 cases |
| 2 | check | `ddr_rules.sv:215–279,369` | 5.7#23 | Except for TRFC the second command supplies the limit. A shorter new TRP hides an early REF. A longer one rejects a legal distance | PRE then REF 24 slots later. Change TRP from 31 to 11 between them, zero reports. Reverse the change, `TRP_REF` at both places. Both instances had synthetic variable limits. Only the register side normally changes | Save the deadline from the source command. Retain the strongest outstanding constraint across banks and edits. Test both directions and enable, including an older, longer constraint |
| 3 | check | `pin_mon.sv:12–17,25–38`, `ddr_phy.sv:187–198,202–215,253–261` | 3#2, 9.1#2 | At the block reset edge the PHY flushes the pending phase-1 ACT, but the pin monitor publishes the pre-edge command. This can leave an extra command in the D5 stream | After start, put an ACT in phase p and assert a one-edge reset at the next clk edge. The monitor counts for p=0,1,2,3 were 1,1,0,0. For p=1 the slot has `reset_n=1` while the pins have RESET_n=0, CS_n=1 and the DRAM ACT count is 0. Phase 0 arrived before the edge | Apply the reset exception to the sample coincident with the flush. Preserve normal pre-edge sampling. Compare actual DRAM commands and the stream for all phases with the real PHY |
| 4 | other | `ddr_rules.sv:472–481,496–506,544–552` | 5.8#10, Q-16, Q-17 | At the eight-credit cap a REF exactly on the due edge is discarded before that edge is counted. Moving the REF one clock later gives one more credit. The earlier stream gets a false alarm | DDR4-1600, ACT at 0, READ 12, PRE 28. REF at 60 + 280k for k=0…7, then at 6240, 59280 and 113880. Debt after the ninth REF was −7 and `DEV_POSTPONED` fired at interval 18. Moving 6240 to 6241 gave −8 and no alarm. At interval 18 ten refreshes have served 18 dues, leaving eight | Combine a coincident tick and REF before applying the cap. Test one clock either side, the exact tick and the later debt. Keep the separate gap and 16-command window checks |
| 5 | check | `ddr_dram.sv:85–100,219–264,312–322`, `ddr_rules.sv:249–270` | 2.4#16–23, 5.4 | Invert BG consistently on ACT, PRE, WRITE and READ. The selected bank is legal and the readback agrees with the write. A data-only AXI comparison can miss the wrong address | At both speeds, `right=4 wrong=0 unwritten=3`, no PHY, DRAM or checker report. Direct inspection found the masked result in bank 5 and all X in intended bank 1 | Independently map each AXI line to bank, row and column. Compare decoded commands, preload asymmetric data by physical address, and read back affected and untouched bytes through the back door |
| 6 | check | `ddr_phy.sv:85–96,259–265`, `dfi_mon.sv:16–29` | 2.4#4 | Two equal samples do not guarantee a stable second half of clk. A CS pulse wholly between them disappears | During DES set `phy_cs_n[1]` low at 65% of the period and restore it at 75%. Both speeds gave `GLITCH PHY=0 dram=0 regs=0 pins=0` | Watch changes of meaningful fields from the midpoint to the end, including after the last sample. Retain the exceptions for unused fields |
| 7 | check | `ddr_rules.sv:309–349,375–397,442–468` | 5.1#8, 5.2#3, 5.8#7–8 | A legal command stream alone cannot establish the time of handover, the software command phase or the refresh deadline | With only startup checks off, separate tests gave zero reports for ACT 0, READ 12, disable 24, PRE 28, idle 32 with TRC 39 and TRP 11, for a software REF in phase 1, and for a first REF 43 cycles after a tick with ENABLE=1, BUSY=0, TREFI=128 and TRFC=280 | In D5 observe APB acceptance, outstanding work, debt and issued commands together. Check the handover before the next command, WAIT and phase 0, the third cycle, and the 40-cycle deadline even after retirement |
| 8 | other | `ddr_rules.sv:268,398–419` | 9.3#2–3 | Turning off only LINE_LATE stops enqueueing all READs. LINE_NONE then rejects a valid return | One ACT, a READ 13 slots later and a line one cycle after its last data slot gave `LINE_NONE`. With default line checks it was silent | Track lines when any line check is on. Gate only the corresponding diagnostics and try all eight switch combinations |

## Cross-checks

- The [device data sheet, revision 1.5](https://download.semiconductor.samsung.com/resources/user-manual/x16%20only_8G_C_DDR4_Samsung_Spec_Rev1.5_Apr.17.pdf) sections 3–4 and 14.5 and Tables 31, 34, 52 and 53 support the mask polarity and the two profiles. I recalculated 16 fields per speed using 1250 and 833 ps, including the minimum clock counts and rounding. No difference from 5.3. In particular TRFC is 280 and 421, TXPR 288 and 433. Programmed TREFI counts controller cycles. Device intervals count elapsed time across changes of ownership.
- The [manufacturer link for document 2](https://download.semiconductor.samsung.com/resources/device-operation-timing-diagram/DDR4_Device_Operations_Rev11_Oct_14-0.pdf) returned HTTP 404. I read the [public reproduction of Device Operations, revision 1.1](https://www.slideshare.net/slideshow/ddr4deviceoperationsrev11oct140pdf/252494558) sections 1.3.1, 1.4–1.5, 2.1, 2.12, 2.25.6 and 2.26. Sections 1.4 and 2.12 support TRP for both Q-13 paths. Section 2.26 supports eight advance credits at 1× for Q-17. The treatment of an exact endpoint follows the project answers. I could not authenticate the reproduction against the original PDF. Check the original before treating the transcription as authoritative.
- I found no shared error in the first-write order, the two CL/CWL profiles, the MR0 reset bit, the mask inversion or the BL8 turnaround arithmetic. I compared the mode codes for CL 9–24 and the eight CWL codes with 1.5. Being able to decode one does not establish that the device supports the chosen speed and combination. The project extends the turnaround formula to 2400. Do not infer validation of every `FOREIGN` bit or speed from that. D5 should compare LAT and the last effective mode values at enable, even if no data moves.
- For 5.7 I used `4 × cycle + phase` and checked each bank, group, fourth preceding ACT and relevant column direction. I extended `tb_ddr_limits.sv` with four residues for each variable limit and all eight successors to REF, isolating the rule under test. The run printed `pass ddr_rules_limits`, 1392 parts and `CHECKS 2736`. For 17 variable rules the exact and one-short cases each span all 16 phase pairs at both sites. For the two fixed four-clock rules equality requires equal phases. I also tried distances 1–7. Only 1–3 violated the rule, covering all 12 possible short pairs. Each site logged 696 expected violations, with no `WRONG`. This checks the original 19 rule labels under fixed settings per case. It excludes findings 1 and 2.
- In the joined bench I used the full 200 and 500 µs waits at both speeds for the control runs. Two writes to row 0x8123, bank 1, column 0x2D0 used byte sequences 00–0F and F0–FF with preserve masks 0000 and 5AA5. The result was `ff0efd0c0bfa09f807f605f4f302f100`. A different line, row and bank each returned X. The permutation runs used shortened startup waits. The model uses the addressed page and samples both strobe edges. A wrong but legal READ can return the same data wherever bytes coincide or remain unwritten. The direct physical comparison in `tb_ddr_phy.sv:365–374` is worth carrying into D5.
- `mc_bank` and `mc_limits` count down source-side waits. `mc_dfi` packs four phases and maps strobes to preserve masks. `mc_refresh` tracks controller debt separately from the device. I found no common off-by-one in those paths under the fixed profiles. D4 does not establish request eligibility, MAX_PASS, exact retirement, REF_LATE or gap coverage through the end of disable. Use a request history and status reads, including final outstanding obligations, alongside the D2 checks.

## Independence under Q-09

Both records list their initial context and opened files. Both saw summaries of D2 and commit titles. The model author read the D0 trial record and took the packed page representation from it. This is a specific influence on storage. The record reports no access to trial files. The checker author saw some model commit titles and notes that an earlier context was summarized. Neither list reports reading the other implementations. I found no evidence in these records of shared implementation source. Self-reports cannot prove isolation. The common model, summary and specification still permit correlated mistakes. The source checks and independent probes above address that risk. The maintainer retains the decision on the sufficiency of the records and on completion.

## Second look, 2026-12-28

I reviewed `36b3b86` through `01204e2` and `b71c2e5` through `bf9c312`, using the combined snapshot at `bf9c312`. The results below are for the two tips. I did not require the intermediate `b2023e5` to pass. I applied the answers to Q-32–37 separately from what these commits implemented. The follow-up probes at `0a8e21e` are identified below. No finding here establishes a new RTL defect.

### Findings

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 9 | check | `ddr_rules.sv:463–490,550–562` | 5.8#8, Q-33 | A request arriving just after 40 quiet cycles can erase the missed REF deadline. The first late cycle clears `quiet_since` before testing the completed interval. | R below, even with both extra margins removed. | Check at the end of phase 3 of the last allowed cycle, or judge the previous window before clearing it. Test BUSY rising and ENABLE falling there. |
| 10 | other | `ddr_rules.sv:479–488,564–586` | 5.8#2, #6–7, Q-27 | `URGENT_CMD` uses issued commands to infer that debt is still urgent. Earlier retirement can invalidate the inference for short programmed waits. | U below, limited to the register interface. Neither device profile permits this short pair. | Use actual debt where available. Otherwise defer judgment until all permitted retirements are known and report only a necessary violation. |
| 11 | check | `ddr_rules.sv:272–279,468–476` | 5.6#4, #9, Q-34 | An enabled, idle PRE sets `for_refresh`. Handover silently cancels it. The next command of the block can be ACT without an intervening REF or reset. | N below. | Preserve the obligation across handover until the next command of the block or reset, or flag an outstanding obligation when it can no longer be fulfilled. Keep software commands separate. |
| 12 | check | `dfi_mon.sv:23–30`, `ddr_phy.sv:92–115` | 1.4#5, 2.4#4, Q-36 | A change at the midpoint can escape both checks. The monitor also equates the falling edge with the midpoint. Neither 2.4 nor 3 requires a 50% duty cycle. | S below. The model correction at `6b4ebf0` addresses the midpoint. | Measure half the period between rising edges. Save the value strictly before the midpoint and include changes at the midpoint. |
| 13 | other | `dfi_mon.sv:39–47`, `ddr_phy.sv:85–89` | 2.4#5, #11–15, Q-35 | A change between known values of an unspecified command bit raises a stability error at both places. | S, phase-0 REF. The later model masks these bits. | Apply the command-specific mask for stability and retain the separate known-bit check. |
| 14 | other | `dfi_mon.sv:24–30` | 2.4#4, Q-37 | The monitor retains an intermediate value even when the output returns in the same simulation instant. | S, blocking change followed by nonblocking restoration. | Accumulate changes of the settled value at each distinct time. Retain even a one-ps pulse. |
| 15 | check | `scripts/mutate.py`, `scripts/verdict.py`, `tests/sims/sims_ddr_rules.py:55–78` | D4 planted faults | The generic part parser does not reconcile the announced place with the suffix of a rule report. A diagnostic present in the good run can get credit for a different failure. | M below. | Use the same comparison of place, rule, count and part as the D4 harness, including `WANT`. Match only the differences. |

### Reproductions

R. At the PHY interface set TREFI to 128 and TRFC to 280. Let T be the first tick with ENABLE high throughout and no prior REF. With POSTPONE 7 and BUSY low, the submitted `REF_IDLE` first reports at T+43. With BUSY high and POSTPONE 0, `REF_URGENT` first reports at T+41 and `URGENT_CMD` first rejects ACT at T+3. These are the author's declared allowances. With `LATE_EDGE` and `RETIRED` both zero in a copy the boundaries become T+40, T+40 and T+2, as Q-32/33 require. The last legal REF is at T+39. Raising BUSY at T+40 and issuing REF then, in phase 0 or 3, gives zero reports in the tightened copy. The previous 40 cycles were quiet. With the original margins the same loss occurs at T+43. Omitting the `postpone` connection gave 7, and ACT at T+3 with one unit owed was silent. Connect the actual field to test lower thresholds.

U. Set POSTPONE 0 and TRTP and TRP to four slots. With a waiting request, ACT at T−20, READ at T+4, PRE at T+5 and REF at T+6, all in phase 0, produced only `URGENT_CMD` on READ. Retirement at T+3 is permitted and would clear urgency before READ. The command stream alone cannot tell. The example uses the ranges in 4.3. It is not a device test under 9.2#2.

N. Relative slots from a running interval with no debt yet. ACT 8, READ 20, BUSY low from 64, PRE 80, then ACT 132 with work waiting. Continuous enable gives `REF_NEXT`. Insert disable with BUSY high at 88, idle at 100 and enable with BUSY high at 120. No reset, software command or REF intervenes. Result zero reports. With requests waiting at the PRE, a used-row conflict is legal. With a REF as the next command after restart at the first tick there was also no report. BUSY high by itself does not prove that a request waits (5.1#10–14). Where that distinction matters, D5 needs the request stream.

S. In a joined bench at 5000 ps, change a read enable 1 ps before the middle, exactly there and 1 ps later. On this run the counts of `STABLE` and of `PHY_LATE` were each 0, 0, 1. I counted these labels separately from data-slot errors. With a 2000 ps high time, the monitor reports a legal 10 ps pulse starting at 2300 ps. With 3000 ps high it misses one starting at 2700 ps. With equal halves it detects 1 ps pulses starting at 2700 and 4998 ps. At 2700 ps, a blocking rise followed by a nonblocking fall in the same instant gives one `STABLE`, two blocking assignments give zero. During phase-0 REF, changing BG and A0 from 0 to 1 at 2700 ps gives both stability reports. Unused DES code and disabled write data were silent.

At `0a8e21e` the three PHY suites passed with the later model. The midpoint counts of `PHY_LATE` became 0, 1, 1 and the same-time restoration gave zero. The model record describes the additional command masks. This spot check does not cover all simulator event orders.

### Earlier findings and coverage

- 1–2. `TRP_MRS` follows 5.7#11 and Q-12/13. With TRP 11, phase-0 MRS and ZQCL at distances 8 and 12 respectively broke and met the limit for each command. Isolated distances 10 and 11 gave the same distinction. PRE to REF at 24 with TRP 31 then 11 reported at both instances, and 11 then 31 was silent. In a synthetic restart test I issued ACTs at 0, 4, 8, reads at 12, 16, 20, disable at 24, PREA at 40, idle at 44, changed TFAW at 48 and resumed with ACT at 56. For 63 to 16, both instances rejected the fifth ACT at 62 and accepted 63. For 16 to 63 both allowed 62. Both limits inputs were varied for this probe.
- 3–4. With the actual PHY, one reset edge and ACT in each of the four phases, the pin stream counted 1, 0, 0, 0 (Q-25). Repeating the credit test at slots 6240 and 6241 gave −8 for both and no late alarm through 113880.
- 5–6. At periods 5000 and 3332 ps the joined test returned the original masked pattern and three unwritten lines. A consistent bank-group inversion still moved the result from bank 1 to 5 with `right=4 wrong=0 unwritten=3`. The command is legal. D5 needs an independent physical address comparison. The 65–75% CS pulse now gives one report from each stability check. The joined probes shortened startup and disabled the software phase check for synthetic traffic.
- 7–8. `HANDOVER` follows 5.1#8, #13. The old early handover now reported both the ACT and PRE distances. `SW_PHASE` follows 5.2#3 and caught the phase-1 software REF. The two checks do not establish APB acceptance or WAIT. With `LINE_LATE` alone off the legal return is silent. The state suite tries all eight switch combinations.
- The records still describe shared summaries and the D0 influence on storage. I found no new evidence of exchanged source. I used the specification and prior source checks for device values. I did not reread the external publications or independently verify the sessions' histories.

### Runs and limits

I used kirimasim 0.7.4 in disposable snapshots under `work/`. The twelve simulations in the [request](d3-d4-review-request.md#how-to-run-it-1) and `ddr_rules_deadlines`, `ddr_rules_full_1600`, `ddr_rules_full_2400` and `ddr_rules_full_refresh` gave 16 pass lines. An expanded `ddr_rules_limits` swept four residues of variable limits across four source phases and distances 1–7 for the fixed four-slot cases. It reported 1,552 parts, `CHECKS 3056` and pass. These are isolated distance tests with other constraints relaxed. They do not demonstrate that every pair is reachable in a complete system.

M. At `bf9c312` I ran `python3 scripts/mutate.py --only` with the 55 patches for D4 and two D2 patches matched by the same prefix (`dfi_act_bit16` and `dfi_enable_after_reset`). The tool printed 57 detected lines. For each exact check and its numbered logs I found the expected diagnostic in the changed run and none in its control.

At `0a8e21e` I copied `ddr_rules_trp_zqcl` as `unrelated` and changed only the expected diagnostic to `TRCD: READ`. The tool printed `detected  unrelated`. Both logs contained the same 56 TRCD READ reports by count. The first was announced as `phy/TRCD pins/TRCD`, but the parser treated all 56 as unexpected. The actual difference was 180 `WRONG` lines in the changed run and zero in the control. The patch as submitted asks for the missing TRP check. It does not rely on this false match.

I did not rerun full CI or review D5. To check the remaining boundaries, compare against the actual request and debt history, include a final check for obligations still open, and rerun the midpoint cases with different event orders. No approval is recorded.

## Third look, 2026-12-28

I checked `8d672cf` through `4811417` and the model changes `464403b` and `4199273`. The combined snapshot at `4811417` contains those model changes. I used [Q-32–38](questions.md), including the later answer to Q-38. The earlier reproductions for 9–15 now give the intended results. I found three further gaps in the checks. None demonstrates a fault in the submitted controller.

### Findings

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 16 | check | `ddr_rules.sv:186–192,491–492,554–565,604–609,714–720` | 5.8#2, #7–8, Q-32/33 | Reset forgets the debt and queued commands before the checker judges the completed window. An overdue REF or a forbidden ACT can escape. | A below | Decide at the end of phase 3 of the last allowed cycle, or settle completed windows before clearing history. Keep the full retirement allowance for pending commands. |
| 17 | check | `dfi_mon.sv:42–60,70–79`, `ddr_rules.sv:366–368` | 2.4#4–5, #13, Q-35–37 | On a command, an open bit can become X or Z in the second half and recover before the final sample. The monitor masks the change and the sampled command is known. | B below | Track unknown bits in the settled command values from the midpoint, including the value in use there. Keep the mask for changes between known values. Exclude DES and zero-width changes. |
| 18 | check | `tb_ddr_phy.sv:817–818,845–861` | 2.4#5, #11–15 | The 44 late-unknown trials cover 11 representative command and bit combinations. A defect confined to A0 of REFRESH passes the PHY suites. | C below | Sweep all 62 open command and bit combinations by phase, including both BA bits and every open A bit. Keep the persistent and midpoint cases. |

### Reproductions

A. Use `slot_driver` at 1600 with startup rules off, TREFI 128, TRFC 280, enabled and no prior REF. T starts the first cycle with debt. Assert RESET_n low at phase 0, with CKE, enable and BUSY low for six cycles.

- With no commands, try POSTPONE 7 with BUSY low before reset, then POSTPONE 0 with BUSY high. At T+39 reset interrupts the window. At T+40 the 40 cycles have already elapsed without REF. Both settings were silent at both reset times. At T+41 the first gave one `REF_IDLE` and the second one `REF_URGENT`.
- With POSTPONE 0 and BUSY high, send ACT at T+2 in phase 0 and no REF. Reset four cycles after ACT gives zero `URGENT_CMD`. At five it gives one. By the earlier reset all three possible later REF cycles have passed. ACT at T+1 gave zero for reset offsets 1–5. The finding uses completed windows only.

B. Start with closed banks at a 5000 ps period. Put REF in phase 0 or 3. Change A0 from zero to X or Z at 2700 ps and restore zero after 1 ps. In all four cases both rule instances were silent. The PHY model gave `PHY_LATE` each time. The transient did not reach the pins. A0 held at X until sampling gave `phy/CMD_X`. Changing A14 for 1 ps at 2501 ps gave `phy/STABLE`. A known change on A0 and same-time restoration were silent. The A0 miss also occurred with X at 2500 and 4998 ps, and after the midpoint at periods 3332 and 3333 ps.

C. In a copy of `ddr_phy.sv`, keep the XOR in the REFRESH arm of `meaning` for BG, BA and A[13:1] but set A0 to zero. `ddr_phy`, `ddr_phy_2400` and `ddr_phy_reports` still printed `pass`. The two report runs gave `CHECKS 913059` and `CHECKS 993213`. In a separate sweep I varied each of 13 open bits for PRE, 16 for PREA, 17 for REF and 16 for ZQCL. In each phase at 65% of the period I changed zero to 1, X or Z for 1 ps. The submitted model gave 744 trials, 496 late reports, no DRAM reports and no differences at each of 5000, 3332 and 3333 ps. At 5000 ps the copy missed eight reports, X and Z on A0 in every phase of REF.

### Earlier cases and runs

- 9–11. In all phases the last legal REF was T+39. With BUSY rising at T+40 the idle miss now reports. At POSTPONE 0 an unexcused ACT at T+1 was silent and T+2 reported. In U with TRTP and TRP 4, READ at T+4 and PRE at T+5, REF two or three cycles after READ excused it, four did not. These are register limits. With the input omitted, `postpone` read 7. In N, ACT after the idle PRE now gives `REF_NEXT` both continuously enabled and after handover. A used-row conflict with requests waiting and a first REF at the next tick after restart were silent.
- 12–14. The counts of `STABLE` and `PHY_LATE` at 2499, 2500 and 2501 ps were each 0, 1, 1, excluding data-slot diagnostics. A 10 ps pulse at 2300 ps with a high time of 2000 ps gave zero. At 2700 ps with a high time of 3000 ps it gave one. Both same-time restorations were silent. The 1 ps pulses at 2700 and 4998 ps each reported once.
- 15. Repeating M, `TRCD: READ` occurred 56 times in each log. The unrelated expectation received no credit despite 180 `WRONG` lines in the changed run. `ddr_rules_trp_zqcl` still matched its own report.

I used kirimasim 0.7.4 under `work/`. The same 16 simulations as in the second look gave 16 pass lines. The expanded limit test again gave 1,552 parts and `CHECKS 3056`. I used the passing controls and called `mutate.judge` serially on the new patches. All ten from `40ebae6` and both from `464403b` matched their requested failures. The joined masked data and three unwritten neighbours matched at both speeds, including when a consistent bank-group inversion moved the data. The need for an independent physical address check remains.

I used shortened startup in directed probes and the full waits in the dedicated suites. I disabled the software phase check for synthetic traffic in the joined tests. I did not repeat full CI, audit D5, verify every simulator event ordering or reread external publications. Repeat A varying the phase of the last command before reset, B with all command masks, and C with the single-bit fault. The earlier limits on verifying session independence still apply. No approval is recorded.

## Fourth look at the models, 2026-12-28

I checked `4a6174b`, `47e757d`, `9a3f89e` and `ab8669c` in a copy of `ab8669c`. This part covers the DRAM, the PHY and their tests. Point 18 is addressed. The two further findings below concern model behaviour. The first already produces a diagnostic. The second requires a much later simulation time than the supplied tests reach.

### Findings

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 19 | check | `ddr_dram.sv:219–220,448–464`, `tb_ddr_dram.sv:921–924` | 5.3#4–9, [model record](d4-model.md#a-bench-without-the-dram) | Reconnecting with RESET_n high reports the missing reset. Sending all mode words and ZQCL then lets WRITE store and READ return data without ever taking RESET_n low. This contradicts the stated behaviour after reconnection. | A below | Require `was_reset` in `started`. Exercise the missing reset alone and verify storage, DQ and DQS, including recovery after a real reset. |
| 20 | check | `ddr_phy.sv:48–52,304–319` | 2.4#3–4, Q-36 | At a large absolute time, adding `HALF_UP` can leave the target unchanged. At 3333 ps the PHY can again read a legal last change too early, report it as late and drive the old value. | B below | Round the measured period to whole ps. Compute each offset in integer ps from the cycle origin, then delay by differences of successive offsets. Add a short test with a delayed first edge. |

### Reproductions

A. After normal operation, disconnect away from CK, hold RESET_n high and CKE low while absent, then reconnect. Observe one immediate `DRAM_START`. Raise CKE with DES, write all seven registers in order with DLL reset, send ZQCL, ACT, WRITE and READ to bank 1, row 3, column 8. With the short waits of the model bench at both 1250 and 833 ps, `was_reset` stayed zero. The back door and all eight transfers returned the new line. The current reconnect test omits the mode writes too, which independently prevents the access. In a copy with the extra condition, the first attempted access gave a second `DRAM_START`, the line stayed X and DQ and DQS stayed Z. Reconnecting low and then starting gave eight correct transfers without reports in both versions.

B. Use a 1 ps test clock resolution, a time limit of 2 s and an initial delay of 1.1 s before the first rising edge. No clock runs during that delay. Give three reset cycles, then 32 cycles of DES with both data enables low. Toggle `phy_cke` at 1666 ps in each 3333 ps cycle. Count the rising edges of `watching` relative to the cycle start and sample CKE at the phase 0 CK rise plus 1 ps. In 16 cycles the read was at 1666 ps, the pin was wrong and `PHY_LATE` came. At 1 ns initial delay all three counts were zero. Moving the toggle to 1667 ps correctly gave 32 reports and kept the previous value on the pin at both offsets.

In 20,003 cycles each, the 1666 ps case gave zero early samples at initial delays of 1 ns, 700 µs, 50 ms and 500 ms, and 10,081 at 1.1 s and 2 s. At 1.1 s the spacing of adjacent double values in ns exceeds twice the bias of 0.0000001 ns. In a copy I used `(period_ps * i + 8) / 16` with integer division for the 16 target offsets. This removed the early samples at all six offsets and retained the 1667 ps reports. The ordinary model runs have a 1 ms limit.

### Tests and limits

- At each of 5000, 3332 and 3333 ps, the five single-bit parts gave 0, 496, 1,272, 492 and 0 reports for 3,192 changes. Repeating the independent sweep from point 18 gave 744 changes, 496 late reports and no DRAM report or difference at each period. `phy_open_a0` now fails on A0 of REFRESH in phase 0.
- The SW-01 walks over all 12 transitions gave 8, 0 and 8 reports with the DRAM present, absent and back. I also disconnected 1 ps after each of the eight WRITE transfers in separate runs. At both speeds the partial write was discarded, the old line was unknown after restart and a fresh write and read agreed. Each speed gave 19,740 checks and zero reports.
- With kirimasim 0.7.4 under `work/` the six model suites listed in the request printed six `pass` lines across nine runs, both on the submitted files and on the copy with the two trial changes. The DRAM report run had 104 parts and each PHY report run had 123. On the submitted files `mutate.py` detected `dram_back_after_reset`, `dram_back_with_state`, `phy_late_one_byte`, `phy_open_a0` and `phy_middle_early`. The last one failed at 3333 ps.

I did not test a switch at a CK edge, exhaust simultaneous signal changes or determine the first affected absolute time. To narrow that boundary, repeat B around 2³⁰ ns. The checker, D5 and full CI were outside this run. No approval is recorded.

## Fourth look at the monitors and checker, 2026-12-28

I checked `8bade15`, `52e4bc0`, `55d1466`, `77bc344`, `eac3ab9` and `313c902` in a copy of `313c902`. The original cases for 16 and 17 now give the expected results. Two further cases need attention. These are findings about the checks on synthetic inputs. Neither establishes a controller fault.

### Findings

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 21 | check | `ddr_rules.sv:400,485–492,543–546,562–571,624–634,758` | 5.1#5–7, 5.8#8 and #10, Q-20, Q-32–33 | After disable a late REF can clear the debt and restart the gap measurement before a later ACT proves that automatic refresh was still running. The checker then misses `REF_URGENT` or `REF_GAP`. | A and B below | Keep any conditional violation with its original deadline and REF slot. Resolve it when a later request command proves continued service. Retain the two bounds when the stop time is genuinely unknown. |
| 22 | check | `ddr_cmd_if.sv:23,45`, `ddr_rules.sv:702–709,738–744` | 3#16, 5.8#10, 9.1#2 | Two falls of RESET_n between CK edges leave only the last time. The checker can charge the old row and refresh history for time after the first reset and give three false reports. | C below | For the history being closed, preserve the first fall since the preceding sample. Keep the latest transition information needed for startup and the reset at an edge under Q-25. Test both levels at the next CK edge. |

### Reproductions

A. Use `slot_driver` with startup rules off, TREFI 200, POSTPONE 0 and BUSY high. Let T begin the first cycle with debt. Disable at T−10. Send the first REF at T+39, T+40 or T+41 and ACT to bank 1 at TRFC + 8 slots after REF. There is no handover before ACT. Finish with reset. The ACT proves that request service continued across T. Under Q-33 the REF command itself must arrive by T+39.

- At 1600 and 2400 in all four phases, `REF_URGENT` counts were 0, 0, 0. Keeping enable high or disabling at T+1 gave 0, 1, 1. With TREFI 1560 and 2340 respectively, phase 3 also missed T+40 after the earlier disable.
- For a necessary control use POSTPONE 1, T at the second tick and REF at T+40 in phase 0. Without ACT, let BUSY fall after TRFC + 8 slots. The REF could pay just the first unit. Silence is correct. Inserting ACT instead proves the second tick counted. The checker remained silent at both speeds. On this path `owed_sure` omits the tick, then `programmed_refresh` consumes the unit before `still_running` can establish the earlier debt.

B. Isolate `REF_GAP` with TREFI 200. Disable at the eighth tick with BUSY high and no previous REF. Let G be the first slot of the ninth tick. Send REF at G−1, G or G+1, then ACT as in A. At both speeds the three counts were 0, 0, 0. With enable held high they were 0, 1, 1. At ACT the saved `gap_from` already refers to the late REF. This isolates the gap rule from the other consequences of waiting nine intervals.

C. At the pins use CK of 1250 ps and tREFI of 7.8 µs. Enable only `DEV_POSTPONED`, `DEV_GAP` and `DEV_ROW`. From the first ACT to bank 1, row 3, run CK through 70,198,750 ps. Drop RESET_n and CKE at 70,199,999 ps, 1 ps before the limit. Leave CK stopped. After 201 µs raise RESET_n alone. Without another reset the next CK gives no reports. Instead, 50 µs after that rise, lower RESET_n again for 201 µs. At the next CK, whether RESET_n stays low or has risen again, each rule reports once. The reported row age is 321,199,999 ps. The second fall has overwritten the first. A single fall 1 ps after the limit correctly gives all three reports. With CK stopped earlier, single falls at limit − 1 ps, at the limit and at limit + 1 ps gave 0, 0 and 3 reports.

### Earlier points and runs

- 16. Repeating the original idle and urgent probes with reset at T+39, T+40 and T+41 gave 0, 1 and 1 reports respectively for each rule. For ACT at T+2, reset three, four or five cycles later gave 0, 1 and 1 `URGENT_CMD` reports. ACT at T+1 remained legal. Three overdue intervals on separate enables gave three `REF_URGENT` reports with reset between runs and also with disable alone, isolating this rule at both speeds.
- With two consecutive READs to different bank groups, omit zero, one or both replies due at delay 16. Reset 16, 17 or 18 cycles after the first line's last data slot. All 72 combinations of phase, speed, replies and reset time gave exactly one `LINE_LATE` per expired missing line and no other report.
- 17. At each of 5000, 3332 and 3333 ps I varied the 62 open command and bit combinations in all phases. Twelve trials per combination and phase gave 2,976 trials, 1,736 `CMD_X`, zero `STABLE` and no differences. These included X already present at the midpoint, returning to a known value exactly there, 1 ps pulses, Z, a persistent X, DES, known changes and two ways to restore in the same time step.
- With kirimasim 0.7.4 under `work/`, all ten suites printed `pass`, including the full waits at both speeds and full refresh. The monitor had 194,438 comparisons, the limit suite 2,077 parts and the deadline suite 232 parts. With those controls I ran `mutate.judge` serially. All eight new patches from `eac3ab9` and both updated expectations from `8bade15` matched their own failures. `ddr_rules_handover_trp` found one HANDOVER where two were expected. `ddr_rules_window` found zero DEV_WINDOW where one was expected.

The directed probes shorten startup. I did not test every reset ordering, D5 or full CI. For further checks vary the number of uncertain ticks before REF and the phase of the first reset fall relative to CK. No approval is recorded.

## Fifth look at the models, 2026-12-28

I reviewed `4b4399b`, `201d216` and `967f13a`, including the limit argument in `tests/sims/harness.py`. The original reproductions for 19 and 20 now give the expected results. I found one more startup case and a precision limit far beyond the time reached by these tests. Both concern the PHY model.

### Findings

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 23 | check | `ddr_phy.sv:52,314–328` | 2.4#3–4, 3#1–2, 9.3#1 | A first rising edge at time zero counts as a reset but leaves `start` equal to the initial value. The second edge gives no period. With one reset edge the first active cycle has no CK edges or midpoint check. | A below | Keep an explicit first-edge flag or start at −1 and accept a previous time of zero. Test the first two edges with one cycle of reset. |
| 24 | other | `ddr_phy.sv:34–35,54–60,314–319` | 2.4#3–4 | The steps use integers, but `now_ps` still converts absolute ns from `$realtime`. At a synthetic offset of 4,500 seconds it can mismeasure a fixed 3333 ps period as 3332 ps. This is outside all supplied runs. | B below | For long runs use a 1 ps local time unit and read `$time` directly. Keep the integer step differences. |

### Reproductions

A. Start clk at 0 and schedule its first rise with a nonblocking assignment at time zero. Hold reset for that edge alone. Keep the interface deselected and data enables low. The model records the first edge and reset. At the second edge it still has period 0. At each of 3332, 3333 and 5000 ps the first active cycle gave zero rising CK edges and no rise of `watching`. Delaying the first edge by just 1 ps gave four CK edges and one sample. Inserting a 1 ps pulse on `phy_cke` at half a period plus an eighth of a period gave zero and one `PHY_LATE` respectively. A separate early change of `phy_reset_n` also failed to reach the pin in that cycle with the zero start. The guard predates `201d216`. In a copy, using `start = -1` and `start >= 0` restored the four edges, the sample and the report at both offsets. The six suites still passed.

B. Repeat the point 20 probe with a single initial wait of 4,500 s, a simulation limit of 4,501 s, three reset cycles and 256 active cycles. No clocks run during the initial wait. Toggle CKE 1666 ps after each rising edge of clk. On cycles 61 and 186 the measured period was 3332 ps. Both samples came at 1666 ps, both gave `PHY_LATE` and both drove stale CKE. With a 1 ps local time unit and integer timestamps the counts were zero. Changing at 1667 ps still gave the expected 256 reports. This stress case does not affect the 1.1 s regression. I did not determine the first affected time.

### Earlier points and runs

- 19. At 1250 and 833 ps, reconnecting high with CKE low, then programming all modes and sending ZQCL without a reset gave two `DRAM_START` reports, X in storage and no driven beat. Reconnecting low and starting gave all eight correct beats with no reports. Missing reset at power-up and an X or Z in place of reset after a good start also blocked the accesses. A fresh reset and start restored read and write in all six cases. Disconnecting during each WRITE beat still gave 19,740 checks and zero reports per speed.
- 20. At 3333 ps, 20,003 cycles per initial delay of 1 ns, 700 µs, 50 ms, 500 ms, 1.1 s and 2 s gave no early or late samples. At 1 ns, 1.1 s and 2 s, changing CKE at 1666 and 1667 ps gave 0 and 20,003 reports respectively, with the correct pin values. A period change of ±2 ps remained silent and ±3 ps gave one `PHY_CLOCK`.
- The six suites on `967f13a` printed six `pass` lines across ten simulations under `work/` with kirimasim 0.7.4. Nine used `1ms` and only `ddr_phy_reports_3333_late` used `1101ms`. The DRAM report run had 106 parts and each PHY report run had 123. A probe that printed a part and a check count before finishing at 1001 µs stopped with exit 4 and `time_limit` at 1 ms by default and at 500 µs when requested. Extending the limit let it finish. A subsequent default run again stopped at 1 ms. `announced` rejected both default runs despite the early check count.
- Using those controls I ran `mutate.judge` for all 35 DRAM and PHY patches. Each produced its named failure. These included `dram_no_reset_needed` and `dram_x_is_a_reset`. The first three PHY report runs had no bench error for `phy_real_time`. Only `3333_late` exposed it. Both 3333 ps runs detected `phy_middle_early`. All three PHY suites passed in a copy with both trial changes from A and B.

The directed DRAM probes used short startup waits. I did not repeat D5, the scoreboard, the checker or full CI. No approval is recorded.

## Sixth look at the models, 2026-12-28

I reviewed `b216321` and `257a45a`. Points 23 and 24 are addressed. I also tested the remaining use of real time that the record mentions. One low-priority case remains under synthetic conditions far beyond the supplied runs.

### Finding

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 25 | other | `ddr_dram.sv:401–420`, `d4-model.md`, fifth look | 2.4#20, model's strobe check | At a large absolute time two different instants can compare equal as `$realtime` in ns. A DQS pair that goes through Z between low and high can then count as a valid strobe. The model stores and returns a known byte without reporting the missing edge. | A below | Use a 1 ps local unit with integer `$time` for the loss of a level, as in the PHY, or document the limit. |

A. In `tb_ddr_dram.sv` wait 8800 s with CK stopped before the usual 10 ns delay. Use a limit of 8801 s, TCK 833 ps, CL 17 and CWL 12. Run `start()`, activate bank 1 row 3, write column 8 with `beef` on the first transfer and read it 40 CK later. Put the lower DQS pair at Z for the last 1 ps of the preamble. A separate observer with a 1 ps unit saw Z and high at 141613 and 141614 ps after the wait. Both gave the same real time in ns. The first read transfer was `beef` with no report. With no initial wait or with 4500 s the same gap gave one `DRAM_DATA` and `bexx`.

I ran both speeds with four start shifts (0 to 3 ps) at each of 0, 4500, 8800 and 9100 s. All 32 intact writes were clean. Of the eight 1 ps gaps at each offset, the model missed 0, 0, 3 and 4 respectively. For 2 ps the counts were 0, 0, 0 and 2. Each miss gave all eight expected transfers on the pins despite the gap. In a copy, using integer ps and −1 for no loss gave one report and an unknown low byte in all 64 broken cases. All 32 controls stayed clean. All six suites passed with this change in the copy.

### Earlier points and runs

- 23. For each of 3332, 3333 and 5000 ps, start clk at 0 and schedule the first rise by nonblocking assignment at 0 or 1 ps. Hold reset for just that edge. With no change, a late 1 ps pulse on `phy_cke` or an early rise of `phy_reset_n`, all 18 cases had four CK rises and one sample in the first active cycle. Only the pulse gave `PHY_LATE`. The reset output reached the pin in that cycle.
- 24. At 3333 ps the original 256 cycles after a 4500 s wait now sample at 1667 ps throughout. Over 20,003 cycles after each of 4500 and 9100 s, CKE changes at 1666 and 1667 ps gave 0 and 20,003 reports respectively. No pin value or sample time differed from the expectation. I also checked 3332 and 5000 ps after 4500 s, the 3333 ps midpoint after 1 ns, 1.1 s and 2 s, and period changes from −3 to +3 ps. Only ±3 ps gave `PHY_CLOCK`.
- On the PHY read path, 396 trials covered all three periods and the same four offsets as A. The 12 clean lines came back intact. A 1 ps gap through X or Z on either byte at any of the eight transfers gave one `PHY_STROBE` and X in just that byte in all 384 trials.
- With kirimasim 0.7.4 under `work/`, six suites printed `pass` across ten simulations. Each of the four PHY report runs had 124 parts. With the previous PHY each time-zero run had seven bench errors and a missing `PHY_LATE`. The 3332 ps run had no bench errors and the late run had 493.
- I ran `mutate.judge` on all 37 model patches at `257a45a` and found each expected error in a finished simulation log. Both time-zero runs detected `phy_edge_at_zero`. Only `3333_late` detected `phy_time_from_ns` and `phy_real_time`. Applying the 37 patches again with `--fuzz=0` at `3125808` gave byte-for-byte identical models.

The directed DRAM tests shorten startup. I did not seek the earliest offset for 25. To narrow it, vary the initial delay around 8800 s with the same 1 ps gap and shifts. I did not repeat D5, the checker or full CI. No approval is recorded.

## Fifth look at the monitors and checker, 2026-12-28

I reviewed `8e97f1f`, `c6a23db`, `7f6f3de`, `c6a392d` and `49c2e04`. I used a copy of `b6afeef` under `work/` with kirimasim 0.7.4. The monitors, checker, their benches and patches were unchanged since `49c2e04`. The original cases for 21 and 22 are addressed. I reproduced the failure behind Q-40 and checked its correction.

### Finding

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 26 | other | `pin_mon.sv:12,21,27`, `dfi_mon.sv:9,38,78` | 2.4#4, 5.8#10, 9.1#2 | At large synthetic offsets, converting `$realtime` in ns to integer ps can shift a timestamp. The first reset fall is selected correctly but the measured age can be short. The midpoint check can both miss and invent changes. This is outside the supplied runs. | A and B below | Use a 1 ps local time unit and `longint'($time)` at all four timestamp reads, or document the limit. |

A. Wait 4500 s without clocks. Use CK of 1250 ps and tREFI of 7.8 µs. Put ACT to bank 1 row 3 at 4780 ps after the wait. Give one more deselect and stop CK. Drop RESET_n and CKE 70,200,001 ps after ACT. Raise RESET_n alone after 201 µs. Lower it 50 µs later for another 201 µs, raise it and resume CK. Relative to the wait, the ACT slot has 4781 ps and `reset_ps` has 70,204,781 ps. This gives exactly 70,200,000 ps. There was no `DEV_POSTPONED`, `DEV_GAP` or `DEV_ROW`. Each should report once.

With ACT at 4750 ps after the wait and the start shifted by successive whole ps from 0, this missed one of 48 late resets after 4500 s and six of 12 after 8800 s. All 12 without the wait were detected. At the limit and 1 ps before it all three rules stayed silent. Integer timestamps in a copy gave the expected counts in all 216 trials.

B. Start clk 1000 ps after the same 4500 s wait. Use a 3333 ps period. Hold reset for three rising edges. From the fourth edge, keep DES with data enables low and toggle CKE once per cycle. In 256 cycles per setting, changes 1666 and 1667 ps after the rising edge gave 4 and 254 `STABLE` reports instead of 0 and 256. At 3332 ps, changes at 1665 and 1666 ps gave 3 and 248. With integer timestamps, all 18 combinations of waits (0, 4500 and 8800 s), periods (3332, 3333 and 5000 ps) and the two sides of the midpoint matched. All ten suites passed in the copy with both monitors changed.

### Earlier points and runs

- 21. Here T starts the first cycle with the debt in question and G is the first slot nine intervals after enable. The 72 combinations of speed, phase, disable time and first REF at T+39, T+40 or T+41 gave 0, 1 and 1 `REF_URGENT` respectively. I repeated the late case at both device intervals. With POSTPONE 1, the second tick counted when a later ACT proved continued service. Handing control to software instead gave no report. All 12 gap cases gave 0, 1 and 1 `REF_GAP` at G−1, G and G+1.
- In 96 further trials two successive deadlines fell during the drain. I varied POSTPONE, the number of further REFRESH commands, evidence from ACT, READ or WRITE and the state of RESET_n and CKE. Only the proven violations were reported. A further 100 cases varied the phase of a previous REFRESH, evidence from ACT or from eight or nine payments, and re-enable without proof. The counts for `REF_GAP` and `REF_DEBT` matched throughout.
- 22. All 24 pin cases matched. They included a first fall 1 ps before, at and 1 ps after the limit, a second fall before CK resumed, and CK running through 70,198,750 ps after ACT in the original reproduction. A READ coincident with reset was dropped. At 1 or 2 ps before reset it kept row 3 with blocking and nonblocking reset drives.
- Q-40. In 96 cases I enabled `START_ORDER` and `CMD_CKE` independently. I used both speeds, all four phases, RESET_n and CKE both low, CKE alone low or both high, and no start. With POSTPONE 0 and BUSY low, REF at T and T+39 gave no deadline report. At T+40 both `REF_IDLE` and `REF_URGENT` reported once. REF at T−1 gave `REF_EARLY` and did not pay for T. Both deadlines then ran after TRFC. The switches affected only their own reports. Section 9#1 still applies.
- `t_registers` seed 5 at `b6afeef` failed with exactly one `REF_IDLE` at slot 7459 when I substituted just the checker from `c6a23db`. The unmodified copy printed `pass`, as did `eb25e28` with the start added to the test.
- All ten suites printed `pass`. The monitor made 194,441 comparisons, the state suite had 603 parts and the deadline suite had 368. For each of the ten new patches from `c6a392d`, `mutate.judge` returned 0 and I found the expected error in a finished simulation log.

I did not determine the earliest offset affected by 26. To narrow it, vary the initial wait and shift in A and B. I did not review D5, run other D5 tests or run full CI. No approval is recorded.

## Seventh look at the models, 2026-12-28

I reviewed `cdc4bb7` and `90af20b`. Point 25 is addressed. I found no further issue in these changes. In `ddr_dram.sv`, the time when a DQS pair loses its level and the time of its return are now compared as whole ps. The value −1 for no loss is distinct from time zero.

### Evidence for 25

- I repeated the first-transfer WRITE and READ of the sixth look on both versions. Each had 96 cases at 833 and 1250 ps, with initial waits of 0, 4500, 8800 and 9100 s, four start shifts and gaps of 0, 1 and 2 ps. The old version missed three gaps at 8800 s and six at 9100 s. The new version gave one `DRAM_DATA` and the unknown low byte in all 64 damaged writes. The other 15 bytes and all 32 intact writes read back correctly.
- I ran the new `tb_ddr_dram.sv` with each version at both periods, with no initial wait and after 9000 s. The old version failed only at 833 ps after the wait. Its 18 missed gaps gave 18 read mismatches, 18 failed checks of the report count and stored line, and one failed total, accounting for all 37 bench errors. The new version gave 64 expected reports and no bench errors in each run.
- In a copy with an independent pin observer, I repeated the four combinations with `--seed=17` and `--race-seed=19`. From each WRITE time and CWL 11 I calculated the edge for each transfer. All 256 writes had the requested 1 or 2 ps of X or Z on just the selected pair before that edge. All eight transfers and both lanes were exercised.

### Runs and limits

Under `work/` with kirimasim 0.7.4, six suites printed `pass` across 11 simulations. Each `ddr_dram_reports` run had 107 parts and 184,653 checks. The late run used `9001s`. All 39 model patches applied with `--fuzz=0`. I ran `mutate.judge` for the 18 `dram_` patches and found each expected error in a finished simulation. Both runs detected `dram_gap_ignored`. Only the late run detected `dram_time_from_ns`.

I did not repeat the 21 PHY fault simulations, the checker, D5 or full CI. To repeat the remaining fault simulations use `scripts/mutate.py` with the `phy_` patch names. No approval is recorded.

## Sixth look at the monitors and checker, 2026-12-28

I reviewed `f78beb2`, `e3c7e75` and `5d09fef`. Point 26 is addressed. I found no further issue in these changes. Both monitors now read `$time` in ps at changes and rising edges. I restored the old conversion at each of the four sites separately in copies. The new tests caught all four.

### Evidence for 26

- I repeated A and B from the fifth look with the old and new monitors. In A, each version had 216 cases. The first reset fall was 1 ps before, at or 1 ps after the limit of 70,200,000 ps. The old version missed one of 48 late falls after 4500 s and six of 12 after 8800 s. The new version recorded both timestamps exactly. Each of `DEV_POSTPONED`, `DEV_GAP` and `DEV_ROW` reported once in every late case and never otherwise.
- In B, I varied the wait (0, 4500 or 8800 s) and period (3332, 3333 or 5000 ps). For each pair I moved CKE on the last ps before the midpoint and on the first ps at or after it, for 256 cycles each. At 4500 s and 3333 ps the old counts of `STABLE` were 4 and 254. All nine new pairs gave 0 and 256.
- In a copy I timed ACT and the first reset fall independently at the pins for `+BY_PS` with `--seed=17` and `+AFTER` set to 0, 4500, 8800 and 9100 s. Each run had eight pairs. The ages were 242,820 ps at a limit of 242,820 ps and 244,486 ps at a limit of 244,485 ps. Only the latter gave the three reports.

### Runs and limits

Under `work/` with kirimasim 0.7.4, all 12 monitor and checker suites printed `pass` and ended with `finish`. Only `ddr_mon_late` and `ddr_rules_late` used `4501s`. They printed `CHECKS 213643` and `CHECKS 16`. With the default 1 ms both timed out and were rejected. A separate test printed `CHECKS 1` early and finished at 1001 µs. `counted` rejected it with the default limit and with 500 µs, accepted it with 2 ms, then rejected it again with the default.

I ran `mutate.judge` on all 13 monitor patches. Each produced the expected error in a finished simulation. The two late suites caught `dfi_mon_real_time` and `pin_mon_real_time` respectively. I did not rerun other patches, D5 or full CI. To check another delay, set `+AFTER` in seconds and raise the simulation limit above the wait. No approval is recorded.
