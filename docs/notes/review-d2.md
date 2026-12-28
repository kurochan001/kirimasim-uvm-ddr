# D2 review of ddr_mc

[日本語](review-d2.ja.md) · This English text is the main version.

2026-12-27 · Codex · Review of `fb188c9` against the [specification](../../vplan/spec.txt), sections 2 to 9. The [request](d2-review-request.md) and the [review checklist](../ai/REVIEW.md) set the scope. The D4 sessions for the DRAM model and `ddr_rules` must skip this record.

## Scope and evidence

I read the specification, the 12 new RTL files, properties, wrapper, block list, patches and simulation changes from `bfc3591` to `fb188c9`. I compared my results with the [D2 record](d2-rtl.md) and 16 rows of the [plan](../../vplan/ddr_mc_plan.xlsx). At `4e692ad`, the reviewed sources, scripts, tests and workbooks matched `fb188c9`. I did not write D2. I saw the author's doubts when opening the request, earlier than requested. I read the D2 record after the RTL and bench experiments.

I did not evaluate the specification itself, the generated register implementation or the template internals. I ran the supplied checks including their dependencies. I changed only disposable copies under `work/` for the experiments. No approval or workbook entry was made.

On macOS arm64, with the [requested tool settings](d2-review-request.md#how-to-run-it), kirimasim 0.7.4 and `R=work/review-d2-fb188c9`, I ran the following. The formal jobs ran separately from the simulations. Use fresh output directories on a repeat.

| Key | Command | Output |
| --- | --- | --- |
| F | `python3 scripts/dv.py formal --out "$R/formal"` | `10 of 10 targets pass`. Only kirimasim-formal answered for `ddr_mc_regs`, `mc_queue`, `mc_sched` and `mc_sched_reset`. |
| S | `python3 tests/sims/run.py --out "$R/sims"` | 22 `pass` lines, including the five `mc_` groups and three `ddr_mc_` groups. |
| M | `python3 scripts/mutate.py --out "$R/mutants"` and, separately, `python3 scripts/mutate.py --formal --out "$R/planted-formal"` | 9 `detected` lines in simulation. `9 of 9 mutants give a counterexample that the simulation confirms`. |
| V | `python3 scripts/dv.py vplan check` | Both workbooks gave `0 error(s), 0 warning(s)`. `items without a test: 110`. This checks the plan's structure. |

In F the native checker timed out on `mc_limits.ap_sound` at the extra cover depth and on `mc_refresh.ap_account` and `ap_sound` there. Those results are inconclusive. The two-sample checks returned `BOUNDED_SAFE` and the longer runs reached their covers. The extra runs count for covers only. For `sync_fifo.ap_order` both answered at depth 16 here.

## Findings

The first item can keep a valid burst from completing indefinitely. The other experiments distinguish a missed fault from a fault in the submitted RTL. Locations refer to `fb188c9`. RTL names mean `rtl/<name>.sv`, and TB means `tests/sims/mc/tb_ddr_mc.sv`. The keys refer to the commands above and the [experiments below](#experiments).

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | design | `mc_axi` 142–146, 187–207, 240–264, 387 | 2.3#1, 5.5#2, 6.2#3 | A stalled last beat frees its descriptor when loaded. A new one-beat DECERR read can reuse that place before the next handshake. The scan starts at the same place again. Two accepted in-range reads never advance if the pattern repeats. All 16 line buffers fill. | A, `R0=4999 R1=0 R2=0 READ=16 FILL=16` | Advance the scan past a completed burst even during a stall. Keep a continuation preference only for the same unfinished burst. Test progress of every ready ID under continuing arrivals. |
| 2 | check | TB 422–445, 700–704, 731 and `tests/sims/sims_ddr_mc.py` 144–146 | 2.3#5–8 | The maximum is sampled before refusal, WRAP adjustment, direction and acceptance. One burst of 200 suffices. Neither direction exercised 256 in the long run. | B, `maxr/w=254/254 256r/w=0/0`. Separate faults at 256 both gave `CHECKS 439788`. | Require accepted 256-beat reads and writes, starting in each half, with 128 and 129 line requests. Count the data and final responses too. |
| 3 | check | TB 481–487, 507–518, 540–550 | 2.3#12, 6.2#4, AXI-05 | AW enters `b_open` before WLAST. A matching ID and response suffice, even before all data has arrived. | C, B at 270 and WLAST at 273 for burst 8, `CHECKS 53998`. | Record the final W handshake by burst in AW order. On the first BVALID require a strictly earlier final W for the oldest pending burst of BID. |
| 4 | check | TB 229–238, 512–513, 534–572 | 2.3#7, 5.5#3–10 | The scoreboard can choose a different writer for each byte of a single full-strobe beat. It also skips unsettled bytes and never compares each outgoing write with its expected mask and data. | D, `TORN rdata=1111111122222222 checked=9 done=1`. B found zero settled bytes in both performance runs. | Match a WRITE to its request and compare enabled data and all mask bits. Require one legal position for the entire READ in the line's write history. Add directed readback. |
| 5 | check | TB 437–444, 522–525 | 9.1#1, 6.2 | The negative tests choose a narrow size but still generate strobes as for eight bytes. A one-byte INCR can assert strobes outside its beat. Section 9 then removes the guarantee until reset. | B, `badstrb=12` in the first random variant alone. | Generate legal lanes from size, type, address and beat index, including for refused writes. Check the driver against the channel rules before counting the test. |
| 6 | check | TB 139–145, 149–168 and `mc_dfi` 73, 83 | 2.4#4, #7 | ACT bit 16 is discarded. A two-state bank argument loses X before `$isunknown`. Both a high ACT bit 16 and an unknown PREA bank group escape. | E, all three groups printed `pass`. | Use four-state inputs through the unknown check and compare the full ACT encoding, including bit 16. |
| 7 | check | TB 326–340, 353–362, 717 and `mc_init` 46 | 5.2#2–4, SW-02 | The compared software commands alternate OP 0 and 3 with waits 0–9. OP 2 is absent. Sending MRS for PRE and truncating WAIT to eight bits escape. The phase and the exact command count are unchecked. | E, `pass`. G exercised all four operations and WAIT 4095 on the original. | Queue one expectation per accepted write. Require phase 0, no extra command, correct first and last BUSY cycles and waits 0, 255, 256 and 4095. |
| 8 | check | `ddr_mc` 106–117, TB 370, 390–393, 664–670, 726–727 | 5.9#1–7, 6.3 | Suppressing AXI_ERR and its IRQ branch escapes. Checking the log and polling IDLE or REF_LATE later cannot establish each interrupt's two-cycle deadline. | E, `pass`. | Score each event, W1C collision and enable bit. Observe status even when masked and compare the IRQ level every cycle. Clear a prior IDLE before testing a new one. |
| 9 | check | `ddr_mc` 240–243, `mc_stats` 21–34, TB 394–397 | 5.10#6–9, STAT-01 | Four command totals are read. Freezing STAT_CYCLES and disconnecting STAT_CLEAR escape. A final total also misses a late increment. | E, `pass`. | Count BUSY independently, read all five, bound command updates to ±3 cycles and check clear 0, clear 1 with an event, and wrap in a small formal target. |
| 10 | check | TB 256–281, 381–401, 706–719 | 5.1#5–8, 5.8#8–10 | On cycle 41 the incoming REF resets the deadline before the comparison. The idle counter also resets. Counting non-REF cycles misses a gap exactly nine intervals long. The mid-run disable resets the reference counts without reconciling that drain. | H, `due_by=40` then `due_by=81 idle_for=0`. Gap and drain by inspection. | Check the old deadline first. Track command slots, requests and intervals from handshakes, PHY and APB. Allow the retirement window, compare debt and reconcile each disable before clearing history. |
| 11 | check | `mc_queue` 68–70, 85–115, 140–156 | 5.5#2, #9, ORD-06 | The watcher starts only on an odd slot. Forcing bit 0 of a stored slot high corrupts even slots at insertion, while the watcher and count still agree. | J, `mc_queue` 7/7 assertions held. The unit simulation reported `ENTRY: place 1`. | Check every enqueue against its next stored entry, including simultaneous pop. Select watched transactions independently of payload or slot. |
| 12 | check | `mc_sched` 140–149, 334–350 | 5.4, 5.5#2, 5.6#3 | Forcing the issued column to zero preserves all phase, open-bank and pass checks. `ap_way_on` asks for some command only when all waits are zero. It gives no per-request progress bound. | J, both scheduler targets held 14/14 assertions. | Tie each pop to the selected request's row, bank, column, direction and slot. Check a pending oldest request through service under explicit progress assumptions. |
| 13 | check | `mc_bank` 42–46, 128–148 and `mc_limits` 45–53, 180–214 | 5.7#3, #13–15, LIM-07 | Local properties can prove the private counter while the scheduler sees zero. The column wait and group-0 write wait can both be broken this way. | J, 11/11 and 8/8 held. `mc_waits` reported `BANK_COL: 0 ... expected 9` and `WR0: 0 ... expected 24`. | Compare the exported waits with command ages. Cover each independent limiting path and phase, including both TRC destinations. |
| 14 | check | `mc_refresh` 36–39, 52–56, 75–79, 103–118 and `tests/sims/mc/tb_mc_refresh.sv` 35–36 | 4.3#15, 5.8#1, REF-08 | The account reuses `tick`. A 12-bit counter never ticks for TREFI 4097–8191. Its value remains below TREFI and the reference agrees. The unit bench chooses only 2–60. | J, 10/10 held and `pass mc_refresh`. E also missed it. | Assert the interval period from enable, increment, freeze and wrap independently. Exercise 4096, 4097 and 8191 as synthetic cases. |
| 15 | check | `mc_map` 43, 56 | 5.4#10 | The saved bits 9–7 are `{ba,bg}` but the comparison uses `{bg,ba}`. Even the same address twice can satisfy the other-bank cover. | K, `same line=1 same bank=1 cp_other_bank=1`. | Compare in the same bit order and require distinct lines. Keep a negative case with the identical input twice. |
| 16 | check | `mc_axi` 298 and TB 507–511 | 2.3#11, 3#8 | WREADY high without an address escapes when WVALID is low. The bench only checks accepted data. | E, adding `!wvalid` by OR to WREADY still gave `pass`. | Assert low WREADY whenever no accepted address owns the next beat, including idle cycles. |
| 17 | check | `mc_dfi` 186–206 and TB 218–220, 684–686 | 3#2–15 | A pending data enable can leak across reset. The original bench only resets before traffic and gates off its monitor during reset. | G, the fault gave `CHECKS 201112` on seed 3 and `fatal: RESET pins` on a single-edge reset. | Reset during data, stalled responses and SW_CMD. Sample outputs after the edge, flush the reference state and start again. |
| 18 | check | TB 370, 605–608, 619–639 | 7.1#2–7, 7.2#6 | INT_ENABLE stays 4. The mixed timer starts at AR alone, so a first AW before AR would be omitted. `limited` tests only SPEED. | P, same measured values after restoring settings. AR and AW coincided in both runs. | Assert the setup and first interval conditions, take the earlier address handshake, and label out-of-profile runs separately. |
| 19 | question | `mc_sched` 83–86, `mc_refresh` 41–42, `ddr_mc` 216–219 | 1.4#12, 5.5#1, 5.8#5–8 | Does waiting begin at the block boundary or on scheduler admission? The latter excludes requests buffered by AXI. An earlier REF alone does not violate the optional postponement. | `read only` | Prefer accepted AR and completed write-line data as observable starts, through the PHY command. Alternatively define admission explicitly. Test a blocked read buffer and positive debt. |
| 20 | question | `mc_limits` 80–91, 104 and TB 97, 146, 213–214 | 4.3#23, 5.1#8, 5.7#20–22, 9.2#3 | Does reprogramming TRFC while idle extend a completed wait? The controller finishes the old wait before handoff. The monitor records the old value. | `read only` | Prefer the value at REF issue, with software responsible for its own commands. Alternatively require a new, longer guard on re-enable. Test both directions in isolation. |
| 21 | other | `docs/notes/d2-rtl.md` 79 | D2 evidence | The record says eight bugs. There are eight new patches and the existing FIFO patch. | M, 9 detected, 9 replayed. | State both counts and associate the scheduler fault with its reset replay target. |

## Experiments

These are local reproductions. The disposable files are outside Git. Use the following inputs to rebuild them from the reviewed tree. For a whole-design probe, `T` below abbreviates the following shell function. Supply the named bench first and then the options.

```sh
review_ddr_top() {
  local bench="$1"
  shift
  "$KIRIMASIM" --timescale=1ns/1ps --top=tb --fail-on-error --max-time=5ms \
    rtl/common/sync_fifo.sv rtl/regs/ddr_mc_regs.sv rtl/mc_*.sv rtl/ddr_mc.sv \
    "$bench" "$@"
}
```

### A. A repeating read stall

`T "$R/live.sv"` used the port connections of TB 64–91. Use a 5 ns clock, the section 5.3 DDR4-1600 start including the 200 and 500 µs waits, reset settings and ENABLE=1. Return a line two cycles after its last data slot. No writes. Number the first offered AR cycle 0. All reads use INCR and size 3. Assert RREADY on odd cycles only. Offer the following ARs for 10,000 cycles. Every offer was accepted.

| Cycle | ID | Address | Beats |
| --- | --- | --- | --- |
| Every even cycle | 0 | `0x40000000` | 1 |
| 1 | 1 | `0` | 256 |
| 3 | 2 | `0x1000` | 1 |

After 100, 1,000 and 10,000 cycles the counts of R handshakes for ID 0 were 49, 499 and 4,999. Both other counts stayed zero. Six refreshes occurred by the last sample. The first two places were ready, `rd_used_q=ffff`. With no further AR and RREADY high for 450 cycles the totals were `R0=5000 R1=256 R2=1 READ=129 FILL=129`.

The loop explains why the delay can be unbounded. On each even cycle the output is held and the freed place 0 is allocated to ID 0. On the odd cycle that place already has its error response ready. It wins, loads the output and becomes free again. Place 1 never wins. The second valid burst cannot get a line buffer. This blocks service even though R handshakes continue. The scheduler's pass counter cannot resolve contention at the R output. No data loss was established.

### B to E. Whole-design checks

- B ran `python3 tests/sims/run.py --only ddr_mc_shapes ddr_mc_rand ddr_mc_perf --out corrected` in a copy. Count accepted OKAY lengths in the existing address process, settled comparisons at TB 570 and one-byte INCR strobes outside lane `(addr + beat) mod 8`. All 11 variants matched S on `DONE`, `CHECKS`, `EXACT` and performance output. An earlier probe adding a process changed the random traffic and was discarded. In the long case (`--seed=3 +SPEED=0 +BURSTS=60 +LONGEST=256 +SPREAD=64`), separately shorten a 256-beat read by one at `mc_axi` 235 or invert the first data beat of a 256-beat write at 307 and 354. Both T runs ended normally. Neither fault was exercised.
- C set `wb_done_q` for a refusal on AW instead of the last W in a copy of `mc_axi` 339–353. Run T with `--seed=5 +SPEED=0 +BURSTS=200 +SPREAD=2 +LONGEST=3 +REFUSED=20`. Logging the B and final W handshakes gave `BEFORE_WLAST n=8 len=7 cycle=270` and `LAST n=8 cycle=273`.
- D ran the response process at TB 534–583 alone (`$R/torn.sv`). For a single beat, write `11` hex to all lanes, accept B at 3 and AR at 4. A second full write of `22` to each lane has no B yet. Supply half of each on R. No single position of the read yields this value. Separately, T with `+PERF --seed=1` and all RDATA forced to zero at `mc_axi` 263 still gave `CHECKS 198200`. The performance runs do not establish data integrity.
- E used one combined copy with the independent changes of rows 2 (read), 6–9, 14 and 16. At `ddr_mc` 106 and 117 tie the AXI error set input low and drop its IRQ term. At `mc_stats` 33 hold the busy count and at `ddr_mc` 241 tie clear low. Run `python3 tests/sims/run.py --only ddr_mc_rand ddr_mc_shapes ddr_mc_perf --out out`. All 11 variants finished. This is a combined survival result. It does not establish coverage of every trigger.

### G to P. Boundaries and properties

- G ran `T "$R/checks.sv"`. Reset for one edge 20 cycles into concurrent 256-beat read and write bursts with both responses held off (`AR/AW counts=1/1`, `phy_wrdata_en=1111`). Check reset outputs and no stale work over 20 cycles. Also interrupt a software wait, exercise OP 0–3 with waits 0, 4095, 255 and 256 in isolation, clear counters and restart. BUSY lasted 2, 4097, 257 and 258 cycles. `RESET x3, SW x4, CLEAR, RESTART R=1`. Replacing the reset value of `phy_wrdata_en` by `wr_en` at line 192 gave row 17 with `--seed=3` on TB and `+SHORT` on the probe. Short runs omit the two long power-up waits.
- H ran TB 258–283 alone (`$R/deadline.sv`). After cycle 0 use POSTPONE=0, no prior hold, debt 1 and no waiting request in cycles 1–40. Retire at the end of 40 and present REF in 41. No error. For D, H and K use the simulator flags of T with just the probe and any named block.
- J ran `python3 scripts/dv.py formal --block mc_bank mc_limits mc_queue mc_refresh mc_sched mc_sched_reset --out review-formal --checker fork` in one copy. Set the two output waits in row 13 to zero, store `push_slot` with bit 0 forced high, issue `col_col=0` and mask the refresh increment with `13'hfff`. `6 of 6 targets pass, with kirimasim-formal alone`. In the same copy `python3 tests/sims/run.py --only mc_queue mc_waits mc_refresh --out sim` reported `FAIL mc_queue`, `FAIL mc_waits`, `pass mc_refresh`. The scheduler targets include the changed queue.
- K ran `rtl/mc_map.sv` with `$R/map.sv`, repeating address `0x1000` in mode 2 after reset. Compare the expression at line 56 with the actual bank. The finding concerns the cover only.
- P ran T on TB with `+PERF --seed=1` and `--seed=2`. The six values in table order were `14 1037 1027 957 728 112` and `14 1037 1027 957 740 111`. In `$R/perf.sv` clear interrupt enables, status and counters before each enable, reset the reference totals and enable IDLE only when stopping. Results were unchanged. The mixed addresses arrived together at cycles 2480 and 2495 respectively. Startup was abbreviated in these tests.

## Remaining subjects and strategy

The comparison covers `strategy!A2:F14` and `A20:F22`. Row numbers are workbook rows. The reasons for simulation of integrated traffic and formal checks of local state agree with the partition. Describe planned UVM, assertion and covergroup work separately from D2 evidence.

| Rows | Comparison and remaining work |
| --- | --- |
| 2–3, FIFO and registers | F agrees on depths 16 and 8. Row 2 already lists both candidates, so “goes beyond” needs an example or removal. Row 3 should separate the bounded W1C checks from future RAL tests. I did not repeat UNR. |
| 4–5, controller and AXI | The port list, clock and reset agree with sections 2–3. The existing simulations miss finding 1. Add control-only properties for the per-ID predecessor mask, descriptor reuse, response eligibility and bounded selection opportunities. The full data buffers need not be in that proof. |
| 6–8 and 21, map, queue and schedulers | No further map or same-line order fault found. Writes enter the queue before B, and a later AR cannot bypass that line. A full queue denies a push. Pop selects one ready entry and stops passing at the oldest count, including 255. These support `am_push`, `am_pop` and `am_passed`. F uses four places. The reset replay is seven samples. Limit the claims to those checks, especially findings 11–12 and 15. |
| 9–10, bank and limits | No timing breach found in the 18 paths of 5.7#3–20. I traced the maximum of the remaining and new waits, the fourth ACT, both groups and phase allocation. One bank cannot have two commands in a cycle. ACT needs a closed bank. A single PRE excludes an eligible hit on that bank, and PREA runs alone. At least four slots separate dependent commands. Three commands occurred in S. Finding 13 limits the formal claim. |
| 11, refresh | No further RTL fault found for the simultaneous tick and payment at 9, saturation or disable. The urgent stop prevents further ACT and column selection. With no TRFC hold, the last choice before urgency leaves at most 126 slots of TRC, or 62 of precharge wait followed by TRP at most 31. Even allowing phase rounding and the output stage, this fits 40 cycles. The separate TRFC hold starts the deadline later. This is a reading of the logic, without an exhaustive integrated proof. Add a joined deadline property and address findings 10 and 14. |
| 12–13, software and PHY | Explain why the candidate proofs were deferred. A small command-to-output property can check the phase, count and BUSY window. A delayed tag can check each data quarter and both enables. No further RTL fault in G or the phase sweep below. |
| 14, 20 and 22, errors and statistics | The independent W1C model and the simultaneous clear and dual-error cover agree with LOG-06. The register contract remains external. No further error-log fault found. The statement about comparing all counters needs qualification per finding 9. Explain why the candidate proof for the counters was skipped, or add the five recurrences, clear priority and wrap. |

### Contracts and further probes

- At `mc_sched` 326–332, the bank model and `mc_bank` clear on reset or stopped run, retain the row on PRE and update on ACT. This supports `am_open` and `am_row`. Outstanding bursts or queued work keep run active through disable, so `am_run` and `am_close` follow if the AXI counts remain consistent. A pending write is queued before B. The definitions of urgent and want give `am_urgent` and `am_want`. Section 4.3 locks configuration until idle, supporting `am_kept` and the range assumptions. These are arguments about the connections. A joined proof remains open.
- I traced reset and the next-state conditions of `sound` for ages and waits, debt accounting, log state, packed entries, watch position, pass counts and unused open rows. No reachable state excluded by the initial condition was identified. The induction depends on those contracts. `am_wlast` and `am_fill` also rely on the environment and correct tracking at the AXI/PHY boundary. The watcher limitation in finding 11 concerns what is observed.
- `T "$R/cross.sv" +SHORT +MAX_PASS=N` offered 350 one-beat writes to 0, inserting a read of `0x4000` at cycle 40. Count writes admitted before the read, then subtract from WRITEs seen before READ. Results were `LIMIT=0 passed=0` and `LIMIT=255 passed=255`, with 350 AW, W, B and WRITE each. A write-only variant reached 15 at 255. Its demand for equality failed. The setting is a ceiling. With `-GQDEPTH=7 --seed=7 +SPEED=0 +BURSTS=200` the two limits also ran in a monitored copy. Depths 3 and 17 gave `QDEPTH is not from 4 to 16`.
- With `rtl/mc_dfi.sv` and `$R/dfi.sv`, drive two reads or two writes in each ordered phase pair, spacing them 4–7 slots. Compare the code, bank, four data slots, two distinct payloads and masks for CL 9–24 and CWL 9–20. Output was `DFI pairs=448 slots=3584`. This is an isolated sweep.

Not confirmed are all schedules at depths 4–16, physical retention through handoff, all PHY return timings under back-pressure, and the other performance seeds. Check these with parameterized proofs, a continuous pin monitor, an independent driver varying delay from 1 to 16 and further profile runs. The short, overload and raw command tests are synthetic. They give no device guarantee under section 9. The full local CI, hosted CI and synthesis were not run. Recheck finding 1 with the same continuing traffic after correction and require both valid reads to complete before ending the stream.

## Second look, 2026-12-28

I compared `292f06b..90f41e0` (the four commits from `b97f3ee` through `90f41e0`) with findings 1–21. I read the changed RTL, properties, benches, patches, block list, the author's account and the 12 changed strategy rows. For 19 and 20 I also checked the definitions in `1fb36a2` and the bench change in `e13b659`. The later PHY clarifications in `54e7106` do not change the read arbiter. I used separate `git archive` copies in `work/recheck-d2-90f41e0/`. Locations below refer to `90f41e0` unless stated. TB still means `tests/sims/mc/tb_ddr_mc.sv`. Edges means `tests/sims/mc/tb_ddr_mc_edges.sv`.

- `python3 scripts/dv.py formal --jobs 2 --out ...` reported `11 of 11 targets pass`. Formal checks ran separately from simulation. Only kirimasim-formal answered for `sync_fifo.ap_order`, the generated register target, the queue and the two scheduler targets. The scheduler still assumes the seven external contracts. The native 2-sample runs answered all assertions for bank, limits and refresh. In the longer runs for covers some assertion queries were inconclusive. I count those runs only for covers, as `scripts/formal.py` does.
- `python3 scripts/mutate.py --formal --jobs 1 --out ...` reported `14 of 14 mutants give a counterexample that the simulation confirms`. I checked the named assertion and replay for each. In particular the corrupted slot broke `ap_new` at sample 1, the lost column broke `u_dut.ap_request` at 3 on the reset target, and the hidden bank wait, short interval and partial clear broke `ap_trcd`, `ap_interval` and `ap_clear` at 1.
- `python3 tests/sims/run.py --only mc_queue mc_map mc_errlog mc_refresh mc_waits ddr_mc_edges ddr_mc_rand ddr_mc_shapes ddr_mc_perf --out ...` reported `pass` for all nine groups. Edges printed `DONE 51854 cycles`, with resets during data 10 times, held responses 16, software waits 8, and outstanding refresh debt 10. Categories can overlap. End-of-run pending assertion attempts are not proof of eventual completion.
- `python3 scripts/mutate.py --out ...` reported 24 detected at `90f41e0`. I checked the expected diagnostic for each, including the pre-existing nine. The 15 additions gave the following evidence.

| Original points | Named checks in simulation |
| --- | --- |
| 1–4, 16 | `TURN: 0 of 256 beats and 0 of 1`, early RLAST at beat 254, B before its last beat, WRITE mask mismatch and WREADY without an address |
| 6–9, 17 | `PHY_A` on ACT, `SW_CMD` BUSY low in cycle 258 of 4097, IRQ low two cycles after the write error, `STAT_CYCLES` 19012 instead of 508, `RESET` on the leaked write enable |
| 10–14 | Urgent REFRESH later than 40, `ENTRY`, `ap_request`, `BANK_COL`, and `DEBT` |

### What still escapes

No new design fault was established. The following are failures of checks under changed inputs or deliberate faults. Numbers continue the first review.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 22 | check | TB 350–382, also 353–386 at `e13b659` | 5.8#2, #8 | An urgent REF is due by cycle 40. Retiring it in 38 is allowed for a command in 41. The debt reads zero in 39, which clears `due` two cycles before the late command. The check of the debt range also accepts this trace. The turnaround of the present RTL is shorter. | H2 below, exit 0 for 41 with early retirement, exit 1 when debt stays high until the end of 40. | Once urgency starts, keep the deadline until an observed REF. Allow for the previous TRFC at the start. Test all four retirement offsets against commands in cycles 40 and 41. |
| 23 | check | TB 153–165, 231–260, 570–600 | 5.5#3–9 | Two reads ask for A then B and two writes for B then A, all overlapping. Serve W(A), R(B), R(A), W(B). A sees new data and B old data. This requires W(B) → W(A) → R(A) → R(B) → W(B). The per-line values and the two separate pass counts accept a cycle in the required order. | O2 below, `owed=0 passes=1`. | Keep edges for each direction, completion before a later address, and observed order within each line. Reject a cycle. Include a case with the same values in opposite write order that really is legal. |
| 24 | check | `mc_queue` 52, 123–149, 181–186 and `mc_sched` 298–310, 367 | 5.5#2, #9 | Invert slot bit 0 only on the queue output. The queue checks its internal copy and the scheduler compares two uses of the already corrupted output. | F2 below, queue 8/8 and scheduler 17/17 assertions still hold. The unit bench reports ENTRY. | Compare all valid exported fields with a separately tracked entry, including after compaction. Retain the unit bench as an independent check. |
| 25 | check | `mc_stats` 21–26, 39–45 and Edges 407–434, 491–493 | 3#7, 4.2#52 | Set STAT_CYCLES to 1 at reset and keep clear correct. The implications skip reset. Edges reads only STAT_RD among the counters on restart and clears before its other checks. | F2, 6/6 assertions and 2/2 covers. T on Edges seed 1 with only this fault finished with `CHECKS 57337`. | Assert all five zeros after a reset edge and read all five before clearing. |
| 26 | check | TB 48, 316–328, 777–793, 865 | 7.1#2, #5 and 7.2#9 | `conditions` compares TREFI with the supplied setting itself. The label depends on SPEED alone. A nondefault interval or a wrong return latency can receive all six limits. | T with `+PERF --seed=1 +TREFI=1800` printed six `PERF` lines, including `longest_latency 117 250`. Changing the performance delay from −2 to −1 with defaults printed `one_read 13 20` and five more limited results. Restoring INT_ENABLE=4 did trigger `REGISTER INT_ENABLE`. | Build the profile from fixed reset values and check each return against its final slot. Reject a changed setup or use `PERF_WITHOUT_LIMIT`. |

### How I challenged the new checks

- A2, point 1. Run T from experiment A with the same start and 10,000 traffic cycles. Keep ARVALID and its payload on a stall, including at eight outstanding. Check each response, RLAST, the maximum outstanding count and both completions before stopping the short bursts. Use an independent beat count local to the checking process. I discarded a probe that raced a blocking increment in another process. With both full waits, `LIVE last1=527 last2=529 stalls=502` (zero-based). At 9999, `AR=4751 R0=4742 R1=256 R2=1 READ=129 FILL=129 REF=6`. After drain R0 was 4749 and busy was zero. Restoring only `look_from_q <= give_burst` gave `R0=4999 R1=0 R2=0` and broke `ap_turn`. Lines 193–208 and 259–266 advance on loading the last beat, so even a replacement in the same place has to wait its turn. This establishes the correction for that stream. It gives no universal latency bound.
- H2, point 10. Extract the TB refresh process with a stub for debt and no requests, TREFI 1560, TRFC 280, no previous hold, POSTPONE 0. With debt one through cycle 40 and REF in 41 the errors include `an urgent refresh waits for more than 40 cycles`. REF in 40 is accepted. With POSTPONE 7 only the idle error remains. Starting at a gap of 9 × TREFI minus one, the next REF triggers the gap error. For 22 set one interval due, enable the range check, hold debt one through 38 then zero, and show the REF in 41. The log has `cycle=41 debt=0 REF=1 due_by=40 idle_for=0` without an error.
- O2, points 4 and 23. Call TB's `owe` and `command` in isolation, mode 0, lines 0 and 16, single-beat writes with strobe FF, both data ready, no response before the addresses. ACT at slot 0 and the four columns of 23 at 40, 80, 120 and 160 produce expected low words `0000000000000011` and `2c15e7f9ffffffbf` (fresh B). This exercises the command model in isolation. I did not observe this order on the RTL. Separately replay D with one settled write, the next still outstanding, and the READ on either side of the second WRITE. The R check rejects `1111111122222222` against both `1111111111111111` and `2222222222222222`.
- F2, points 11–13 and 9. In a copy, XOR the source of the port assignment at `mc_queue` 52 with `W'(1)`, drive `wr_wait0` to zero, and set only the reset value of `busy_count` to one. Run `python3 scripts/dv.py formal --checker fork --block mc_queue mc_sched mc_limits mc_stats --jobs 2 --out ...`. These targets do not share the three changes. Only the queue is inside the scheduler. The write wait breaks `ap_tccd`, `ap_trtw` and `ap_sound` with replays. See 24 for the queue.
- B2, points 2–5. In the long case of B, invert the first W beat when the remaining count is 256, in both the low staging register and the high data path. `WRITE: the byte 1` results. For the early refused response of C the old seed and settings alone produced `CHECKS 57336` without detecting it. With `--seed=5 +SPEED=0 +BURSTS=25 +WRITES=100 +REFUSED=100 +LONGEST=12` the clean copy finished with `CHECKS 34642` and the changed one reported `B: a response with the ID 1 before the last beat`. With LONGEST=3 force all strobes on. `BENCH: the strobes 11111111` also occurs for size 0. I checked the lane calculation separately for FIXED, the first unaligned INCR beat and its aligned successors. Forcing RDATA to zero in the first performance run now gives `DATA: 0000000000000000` at address zero.
- E2, points 6–9. Repeat E one fault at a time. With `--seed=1 +SPEED=0 +MAX_PASS=2`, unknown PREA group gives `PHY_X`. With Edges seed 1, OP 2 changed to MRS gives `SW_CMD: 83d1c for the operation 2`. Removing the IRQ term gives `IRQ: irq is 0`, removing the AXI error set gives `REGISTER INT_STATUS: 00000000, expected 00000001`. Frozen busy count gives both the assertion and `STAT_CYCLES: 0, expected 508`. Disconnected clear gives `STAT REF: 6` and `STAT_CYCLES: 19012, expected 508`. The collision sweep at Edges 337ff uses AXI_ERR. It does not sweep all three interrupt sources.
- For F2, `mc_queue` at depth 4 with seed 1 detects `ENTRY: place 0` in simulation, and `mc_waits` gives `WR0: 0 in the slot 16, expected 24`. For 15, re-evaluating the corrected predicate in K gives `same line=1 same bank=1 cp_other_bank=0`. The formal cover is reached. For 18 the mixed measure uses the earlier handshake now. The reset profile on seed 1 measured 14, 1037, 1027, 957, 729 and 131 cycles in table order.
- 19–21. At `e13b659`, `owe` marks each write line bare until its final beat and counts reads at AR. `python3 scripts/mutate.py --only top_open_write_waits --out ...` detected `REFRESH: none in 40 cycles without a request`. I checked the intended slow-data variant too. Its seed 6 log reports the error at 6495000 ps. For 20 the command comparison uses `trfc_then`, matching the value at issue. The refresh deadline still uses the current `trfc`. I did not change TRFC between runs of the controller in one simulation. Test short to long and long to short around an idle handoff. The count in 21 now reconciles as 9 + 15 + 1. The 14 formal replays are a subset.

### The 12 changes to strategy

I compared the `strategy` sheets at both revisions and checked the exported rows. `python3 scripts/dv.py vplan check` reported 0 errors and 0 warnings for both workbooks. This is a consistency check. The following is my reading against the checklist.

| Rows | Evidence and remaining limits |
| --- | --- |
| 2–3, FIFO and registers | The stated FIFO depth is 16 samples. Keep the qualification about the single answer for `ap_order` in this run. The register target includes W1C, and the register model and coverage remain later work. I did not review the generator. |
| 4–5, top and AXI | Two benches share one author. The WREADY and turn assertions are present. A2 addresses the original stream. Neither these assertions nor testing establishes every ID order. The scoreboard needs the qualification in 23. |
| 7–8, queue and scheduler | The new entry, pop and ACT checks address storage and command selection. The four-place result depends on the contracts. `ap_oldest_on` applies with no outstanding timing wait and no stop. It is insufficient for a service bound. Separate the assurance at the two sides of the queue as in 24. |
| 9–11, bank, limits and refresh | The properties now observe the waits. The short counter breaks the independent age check. These are conditional results for the local contracts, including stable settings. They do not establish the pin deadline in 22. |
| 12–13, software and PHY | Edges 485–490 uses six waits, 0, 1, 7, 255, 256, 4095, with each operation. List the six explicitly. No delay-line proof follows from the simulations. `+DELAY=60` in shapes is stress outside the 1–16 assumption. Keep it separate from conformance evidence. |
| 22, statistics | The recurrences, clear, and wrap cover support the new formal method. The origin of the events and reset need separate evidence. |

I did not rerun CI, evaluate D4, or establish a formal bound for all loads and queue depths as part of this second look. Check the interface properties at depths 8 and 16 and exercise 22–26 with the proposed tests. No approval or workbook status was recorded.

## Third look, 2026-12-28

I reviewed `5955e0d` against the [request](d2-review-request.md#the-third-look). I read the changed properties, benches and five patches, checked the relevant clauses in sections 1–7, compared the two versions of `strategy` and checked the [author's account](d2-rtl.md#after-the-second-look). I used `git archive` under `work/recheck-d2-5955e0d/` to keep this run separate from later work. TB and Edges have the meanings above. All line numbers below refer to `5955e0d`. Point 28 also uses the later answer to [Q-27](questions.md) at `84bc300`.

I found no new fault in the submitted RTL. The two rules in `tests/sims/mc/mc_check_pkg.sv` hold for the inputs described below. The remaining findings concern what the bench supplies to those rules and what it checks separately. I did not run full CI, review D3–D5 here or prove service for every traffic pattern or queue depth. No approval is recorded.

- `python3 tests/sims/run.py --only mc_checks mc_map mc_queue mc_waits mc_refresh mc_errlog ddr_mc_edges ddr_mc_rand ddr_mc_shapes ddr_mc_perf --out ...` reported `pass` for all ten groups. Edges printed `CHECKS 102582`. The clear sweeps printed `1111111110` for AXI_ERR and `1111111111` for both REF_LATE and IDLE.
- `python3 scripts/dv.py formal --jobs 2 --out ...` reported `11 of 11 targets pass`. The runs overlapped with simulations. Only kirimasim-formal answered for `sync_fifo.ap_order` and `mc_limits.ap_sound` within the default time. I repeated `formal --block mc_limits --checker native --seconds 60 --total 400 --jobs 1 --out ...`. The two-sample report then gave `BOUNDED_SAFE` for all eight assertions. The retry also reached 5 of 5 covers at depth 6. The extra assertion result for `ap_sound` at that depth still timed out. I used the deeper runs only for covers.
- `python3 scripts/mutate.py --formal --only queue_slot_port stats_reset_one --jobs 1 --out ...` reported two counterexamples confirmed by replay. The simulation command was `python3 scripts/mutate.py --only axi_write_order queue_slot_port sched_rest_short stats_reset_one top_refresh_after_debt --out ...`. See the results below.

### Findings in the bench

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 27 | check | TB 153–177, 254–276, 596–619 | 5.5#6, 5.6#7 | With MAX_PASS 0, B for W(X) precedes AR for R(Y) on a different line. READ Y before WRITE X passes the write once. The common order has W(X) first, but `leaves` counts only requests of the same direction. | O3 below, `owed=0 pass=0 W-R=1`, exit 0. | Include the pass limit in the same order. Test both directions and a case with a free choice of order. |
| 28 | check | TB 353–379 | 5.8#2, Q-27 | With REF in cycle 40 the debt check accepts the first zero in 38–41. The answer calls for 37–40. This affects both ends of the window, independently of the deadline in 22. | H3 below. A first zero in 37 gives `DEBT: 0, expected 1 to 1`. In 41 it gives no error. | Check the sample three cycles back against the commands through that sample and through the current cycle. Include a simultaneous interval end and payment. |
| 29 | check | TB 811–826, 847–851, 878–889 | 7.1#2, 7.2#8–9 | The register check runs before the first measure. A mistake in the second REFRESH setup can give a limited longest latency at POSTPONE 1. The checked-in setup writes 0 correctly. | P3 below, `PERF longest_latency 108 250`, exit 0. | Read back REFRESH after the second write and before enable. For the limited run require POSTPONE 0 and TREFI 1560 independently of the driver. |
| 30 | other | TB 270, 588–598, 611, 622–629, 645–652, 735–743 | 5.5#6, #8–9 | B and AR for the same line coincide. The new pair check correctly imposes no order. The old `settle` check rejects a legal READ before WRITE if the response process runs first. | O3, exit 0 or 1 for the same edge. | Remove the duplicate `settled_w` check or give it the same previous-cycle snapshot as `ends`. |
| 31 | other | TB 257, 276, 360–392, 609–615, 645–663, 693 | 1.4#12, 5.8#8 | With debt one and POSTPONE 7, AR in cycle 40 ends the idle stretch at 39 cycles. Sampling `owed` before AR can report a late REF in 41. Decrementing `owed` before sampling can also count the last command cycle as idle. | H3 reproduces the AR case. The decrement case is from reading the code. | Sample waiting requests once, including accepted AR and completing write data in this cycle and retaining a request through its command. Test both boundaries. |

### Order and completion

For 23, a contradiction is a cycle. Take the greatest write index i on a cycle. Its next edge must go to a read j. Follow the reads up to the first edge back to a write, from read k to write l. Then j ≤ k and l ≤ i. Conversely, these two edges close a cycle along the two fixed chains. The second edge added to the book therefore detects the first contradiction, including equality. Only the greatest completed opposite request is needed at an address. The latest opposite command to a line suffices because commands of one direction to that line are matched in address order.

`forget` is safe here. A future pair can end only at a new request or a request still awaiting its command. TB adds the pair before `leaves` removes the target. A saved source strictly before the oldest such request of its direction cannot satisfy the reverse inequality. An empty queue uses the next number. This argument requires increasing request numbers without wrap and the two fixed chains.

`mc_checks` printed `ORDERS 2435 with an order, 565 without` and `CHECKS 166921`, including the original four-command example and its legal control. Separately I ran `put_before` on all 19,683 assignments of no edge or either direction to each of nine read/write pairs, with three requests each way. Trying all 20 merges independently gave the same 4,032 possible and 15,651 impossible cases. This enumeration tests the pair rule. The randomized test also exercises deletion.

O3 used T above with `tests/sims/mc/mc_check_pkg.sv` before a copy of TB. I replaced the run with calls to `owe`, `ends`, `settle` for writes and `command`. These are isolated observations of the bench. They do not demonstrate that the RTL emits these traces.

- For 5.5#7, leave read 0 at address 0 pending. Read 1 on another ID has four beats from 16. After ACT at slot 0, issue its two READs at 40 and 80. Accept a write to 0, then issue its WRITE at 120 and the pending READ at 160. Calling `ends` for read 1 on the AW edge in either process order gave exit 0. Moving it one edge earlier gave `ORDER` for read 0 after write 3. The actual call at TB 746–771 requires an accepted last beat. In separate runs with three reads, a same-edge completion kept the earlier completed index 1 in either process order. Completing read 2 then read 1 before AW kept index 2.
- For 30, give a one-beat write at 0 its data. Call `owe` for a read at 0 on the B edge, before or after `settle` and `ends`. Send READ then WRITE at slots 40 and 80. The two runs both stored zero write-to-read pairs. Only the second stored `settled=1` and reported `before a write that had its response`. B one edge earlier correctly gave a pair and a rejection.
- For 27, keep B earlier, move the read to 16 and set MAX_PASS to 0. Allowing one pass or moving B onto the AR edge gave legal controls. One possible check at each command uses the remaining allowance m after passes of the same direction. Sort the k opposite requests already served by their address handshake and part. If k > m, request k − m in this list (counting from 1) must precede the current request. Otherwise more than m would follow it in the order. This one pair also suffices because the list is a chain. Reject a negative m directly. I compared this proposal with direct pass counts for every service permutation, merge and limit from zero to one below the request count, with two and three requests each way. All 576 and 86,400 comparisons agreed. I did not integrate it into the bench.

### Refresh, counters and performance

H3 used `"$KIRIMASIM" --timescale=1ns/1ps --top=tb --fail-on-error tests/sims/mc/mc_check_pkg.sv <probe>`. I extracted TB 353–400, drove the debt, let the first interval end just before cycle 1 and used TREFI 1560, TRFC 280, no previous hold and no requests. With POSTPONE 0 or 7 and the first zero from c − 2 through c + 1, all eight REF commands at c = 40 were accepted. All eight at c = 41 triggered the idle error and the four with POSTPONE 0 also triggered the urgent error. A falling debt no longer erases the deadline. `step` tests lateness before clearing the obligation. It keeps the original deadline through an early payment, using the previous `trfc_then` for a hold.

- For 28, I swept the first zero from c − 4 through c + 2. Comparing `debt_then[2]` with `due_then[2]` less the two command counts, `sent_then[1]` and `refreshes_now + seen_refresh`, gated by `sure_then[2]`, accepted exactly c − 3 through c in a copy. At c = 41 the deadline still fired in all seven cases. This trial covers one payment.
- For 31, set POSTPONE 7, c = 41 and the first zero at 41. Add a separate rising-edge process that increments `owed` and `outstanding_reads` in cycle 40. Putting it before the extracted process gave exit 0. Putting it after gave `REFRESH: none in 40 cycles without a request`. The same edge ends both versions with one outstanding request.
- P3 used T with the package, `+PERF --seed=1`. The six results were 14, 1037, 1027, 957, 717 and 108 cycles. For 26, `+TREFI=1800` now gives `REGISTER REFRESH: 00070708, expected 00070618` and changing delay from −2 to −3 gives `a line comes 3 cycles after its last slot`. Both exit 1 despite printing measures. For 29, change just TB 879–880 so the bench and the APB write both use POSTPONE 1. All six limited results are printed and the longest gap grows to 3,129 cycles.

### The five planted faults

The simulation script reported `detected` for all five. I checked the diagnostics in the individual runs.

| Fault | Observation |
| --- | --- |
| `axi_write_order` | Only shapes seeds 10 and 11 gave the new `ORDER` at TB 176. The first conflicts were write 81 after read 89 and write 732 after read 735. |
| `queue_slot_port` | `ENTRY: place 0`. For 24 the formal replay breaks `ap_new` at sample 1. As a separate test I flipped slot bit 0 only on the shift at `mc_queue` 73 with `^ W'(1)`. `formal --checker fork --block mc_queue --jobs 1 --out ...` broke `ap_kept` and `ap_sound` at sample 1, both replayed. |
| `sched_rest_short` | Changing TRFC from 64 to 300 gave a distance of 56 slots against 64. The reverse gave 54 against 300. Both checks used the earlier limit. |
| `stats_reset_one` | For 25, `mc_stats` 40 and Edges 467–471 check all five counters. I got `REGISTER STAT_CYCLES: 00000001, expected 00000000` and `ap_reset` at sample 1 with both checkers and replay. |
| `top_refresh_after_debt` | The urgent error at TB 391 occurred with random seeds 1 and 2. H3 isolates the boundary of 22. |

### The 11 changes to strategy

I compared cells of `vplan/ddr_mc_plan.xlsx` with the same sheet at the parent commit. `python3 scripts/dv.py vplan check` reported 0 errors and 0 warnings for each workbook. The updated reasons and limits agree with the following evidence and qualifications.

| Rows | What the checks establish |
| --- | --- |
| 2, FIFO | Depth 16. The qualification on `ap_order` applied again. I did not repeat UNR. |
| 4–5, top and AXI | The observed pairs and the remaining gap in per-ID proof are described. Add that the external pass count is per direction only (27). Document the timing scope of the checks in 28–31. |
| 7–8, queue and scheduler | The exported payload is compared on insertion and while watched, including shifts. The formal queue has four places. Only kirimasim-formal takes these blocks. The scheduler depends on seven external assumptions. `ap_oldest_on` requires no wait and no stop and gives no service bound. |
| 9–11, bank, limits and refresh | The two-sample checks cover initialization and preservation of `sound` under the local contracts, including stable settings. This is the basis of the induction argument. The long covers use selected settings. The interval property alone cannot establish a pin deadline. |
| 12–13, software and PHY | Edges 522–527 applies waits 0, 1, 7, 255, 256 and 4095 to all four operations. The shapes run with delay 60 exercises stress outside 1–16. It supplies no in-range guarantee. |
| 22, statistics | The recurrences, clear and reset checks agree with the new text. D2 tests event wiring on the traces run. Verification by the later monitor remains to be checked separately. |

## Fourth look, 2026-12-28

I checked `148f966` and `2ea0886` against 5.1, 5.5–5.8 and 9.2, including the two additions to the [D2 record](d2-rtl.md#after-the-third-look). I found no further violation in the submitted RTL. The argument below depends on the handover conditions. Two experiments found gaps in the checks. All changes for these experiments were in disposable copies under `work/`. TB means `tests/sims/mc/tb_ddr_mc.sv`.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 32 | check | `mc_limits` 47–48, 126–182, 200, 216–218, 241–246 | 5.7#6–8, #23 | After a settings change the ages forget the earlier ACTs. At an ACT, `ap_runs_down` checks the shift into `faw4_q` but compares the next ACT output only with the previous RRD remainder less four. `act_exact` accepts either operand of the maximum. The port can lose the old window while the internal wait survives. | L4 below. The fifth ACT comes 31 slots early in a changed copy. | Assert that each ACT output is at least both its RRD and the fourth window wait, also on a change. Independently check the deadlines of the last four ACTs with their original settings. |
| 33 | other | TB 216–247, 292–308, 916–944 | 4.3#21, 5.1#8, 5.7#5, #23 | Most distances use today's settings for an earlier command. Raising TRC at idle rejects a legal pair. Lowering a limit can hide a short distance. | T4 below reproduces the rejection. | Save deadlines at the source command as for `trfc_then`. Keep each of the four TFAW origins and the maximum of overlapping obligations for the other distances. |
| 34 | other | TB 214–215 | 5.6#9, Q-34 | `shut` treats every PREA with debt as a promise to refresh next. With waiting requests and only used rows, a PREA for a conflict may legally precede an ACT even with debt below urgency. | Code reading against the new answer. I did not observe this choice in the submitted scheduler. | Apply the two observable conditions in Q-34 and allow further PRE commands before REF. Add a legal conflict case and an unused-row case. |

### Distances across handover

- At `ddr_mc` 176–185, 218–228, `mc_refresh` and `mc_sched` 191–208, stopping admission still leaves work, responses and the last command to drain. The end requires closed banks, zero bank ACT waits, zero refresh wait and paid debt. Each open bank must first allow PRE, including for PREA. This accounts for TRAS, TRTP and CWL + 4 + TWR. A used row has already met TRCD. Closing an unused row for refresh entails REF and TRFC of at least 64, longer than the largest TRCD of 31.
- `mc_bank` 51–77, 119–125 holds the later of TRC and TRP for ACT. Together with TRFC these have expired before software takes over, including before MRS or ZQCL. Clearing bank state and the scheduler's copy of row use at rest therefore has a reason. The refresh interval starts again under 5.1 and 5.8. Section 9.2#3–4 leaves software responsible for its waits and partial intervals for retention.
- No such argument retires all TRRD, TFAW, column spacing or turnaround waits. `mc_limits` now subtracts four down to zero even at rest, keeps the longer remainder when a fresh distance starts, and shifts the four individual ACT waits only on ACT. A new setting does not reprice an old command. I found no second case of all three implementations assuming that disable cancels an obligation.

### Counterexamples and controls

L4. At the block interface, issue group 1 ACTs in slots 0, 4, 8 with both TRRD values 4 and TFAW 63. Stop for cycle 12–15, set TFAW to 16 and TRRD_L to 15, then issue group 0 ACT in slot 17. At slot 20 both ports report 43. In a copy, add `logic skip0_q = 1'b0;`, clear it on reset, load `tfaw == 6'd16 && rrd0_new >= 4'd12` on ACT and otherwise hold it. While set, select RRD at port 0. No property changed. The two ports and fourth wait now read 12, 43, 43. ACT in slot 32 goes unreported by the properties on this trace. Only the independent comparison complains.

With `--checker fork --jobs 1` the two-sample run reports 9/9 assertions and 5/5 covers for this copy. The initializer excludes a set flag in the first sample. Without it the tool finds a different failure of `ap_trrd` and `ap_sound` from an arbitrary state. A variant masking both outputs also failed (`ap_exact` and `ap_sound`). The initialized example demonstrates a gap in the bounded run and on the reachable trace. It does not establish induction for the changed copy. The existing `mc_waits` seed 1 prints `CHECKS 321540` even with the initialized fault.

Vary the first TFAW from 16 through 63, the next over 16 and 63, the stop over 1–6 cycles and the fourth phase over 0–3. Compare both ports for up to 13 cycles from absolute deadlines at the first slot plus old TFAW and the fourth slot plus 15 or 4. Of 2,304 cases, 0 differed for the submitted block and 360 for the initialized copy. This is a block stimulus, not a claim that all these stops are reachable at the top.

T4. In round 0 of `+AGAIN=150`, seed 1, insert `until_idle(); trc=127; put_tim1();` before `enable_soon()` and restore 20 through TIM1 before the next ordinary enable at idle. Result `LIMIT TRC: 80 slots, at least 127`, exit 1. The earlier ACT used 20. Saving TRC per bank on ACT and using it for ACT and REF gives `AGAIN 63` and `CHECKS 108451` without the error on the same stimulus.

### Points 27–31 and reruns

For 27, subtract same-direction passes from the limit and reject a negative remainder. With k opposite requests already served and f places free, at most the last f of those k in number order may follow this request. If k exceeds f, one edge from number rank k − f (one-based) suffices by transitivity. The rank from the end is f + 1, within the greatest `limit + 1` retained by `serve`. Later services cannot pass this request. `forget` drops a pair only when a future opposite edge cannot end early enough to contradict it. This uses increasing numbers without wrap and a fixed limit over the work. For three writes and three reads with W1 before R0 before W2, I compared `serve` and `forget` against enumeration of the legal merges for all 720 service orders and limits 0–5. Both rejected 2,403 of 4,320, with zero differences.

The earlier O3 probes now reject the different-line reversal at zero and accept it at one or with simultaneous B and AR. The same-line simultaneous case works in both process orders and an earlier B forces order (30). The delayed debt comparison includes payment through the current command (28). Setting POSTPONE to 1 in both driver and write gives `REGISTER REFRESH: 00010618, expected 00000618` (29). The settled waiting count includes arrivals and retains requests through the command cycle (31).

At `2ea0886` with kirimasim 0.7.4 and separate output directories, I ran the following. Some simulation and formal runs overlapped.

- `python3 tests/sims/run.py --only mc_checks mc_waits mc_refresh ddr_mc_again ddr_mc_rand ddr_mc_perf ddr_mc_shapes` reported seven pass lines. Both restart seeds printed `AGAIN 63`. The checks of order, debt and idle boundaries printed `CHECKS 289425`.
- `python3 scripts/mutate.py --only limits_lost_at_rest sched_pass_one_way refresh_debt_after_command` detected all three by TFAW 62 against 63, no common order at limit 2, and debt 1 against 0. With `--formal --jobs 1` on the first and third, both engines and replay found `ap_runs_down` and `ap_falls` respectively at sample 1.
- `python3 scripts/dv.py formal --block mc_limits mc_bank mc_refresh mc_sched --jobs 2` reported `4 of 4 targets pass` with 9, 11, 11 and 17 assertions at two samples. Only kirimasim-formal answered for `mc_limits.ap_sound` and the scheduler. The native engine timed out on the former and refused operand widths on the latter. The scheduler still assumes seven outside contracts.

The strategy workbook did not change in these two commits. I did not repeat full CI or prove all top-level histories. To check those boundaries, drive legal APB changes between busy stretches in both directions, compare against absolute pin deadlines and add the port inequalities of 32 to the induction check. No approval is recorded.

## Fifth look, 2026-12-28

I checked `d0c1372` and `eb14229` and the [record after the fourth look](d2-rtl.md#after-the-fourth-look). I found no short wait in the submitted design. At the boundary of `mc_limits` I found no way to shorten a wait while satisfying all the properties under their stated assumptions. Before that boundary, a wrong input can escape every scheduled D2 simulation of the top (36). Both findings concern the checks.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 35 | check | `tb_ddr_mc.sv:225–229,335–342,393–397,423`, `mc_check_pkg.sv:80–96` | 1.4#12, 5.6#4, #9, Q-34 | The PRE of cycle c uses the waiting count for c−1. This misses a required REF immediately after the last service and can reject a legal conflict when a request arrives with PRE. | P below, both process orders. | Queue that cycle's command events in phase order, including the unused-row and enable flags. Apply them after `waits.settle()`, with the arrivals through c and completions through c−1. Flush the queue before the end check. |
| 36 | check | `ddr_mc.sv:171–173`, `sims_ddr_mc.py:151–169` | 4.3#29, 5.7#17 | A wrong same-group write-to-read distance can enter the block as an in-range input. The local properties then enforce the shorter value. | W below, five top groups pass with the fault, 25 errors with one extra seed. | Add the seed and require an exact distance at TWTR_L 15. Check all three derived waits at the integration boundary against the register fields with wide arithmetic. |

### Evidence

P. I drove the existing `owe`, `command` and `settle` in a copy, with ENABLE high, TRTP 4, TRP 11 and a previously requested READ. Use bank 0, ACT of row 0 at slot 0 and READ at 40. Settle at each cycle boundary around PRE. With no request waiting at PRE 44, accept a request for row 1 in the next cycle and issue ACT 64. Result `due=0` and exit 0. Moving PRE to 48 with one more settled empty cycle gives `SHUT`. Now accept the new AR in the cycle of PRE 48. The row was used and a conflict justifies PRE. Both orders of acceptance and PRE give `due=1` and `SHUT`. The delayed count at line 423 is correct because that call explicitly judges c−1. The class tests alone do not exercise this alignment.

I also replayed each cycle’s queued events after the falling-edge count in the sparse seed 21 simulation. The submitted design gave zero reports either way. With `sched_opens_before_refresh` the existing check gave 18 and the aligned check gave 13. The fault remains observable. These are counts, not a classification of each difference.

W. In a copy only, replace the last term of `wr_to_rd_l` with `6'(twtr_l == 4'd15 ? 4'd14 : twtr_l)`. The local proof has no register input against which to check the conversion. `python3 tests/sims/run.py --only ddr_mc_again ddr_mc_rand ddr_mc_shapes ddr_mc_perf ddr_mc_edges` reported five pass lines with 25 variant logs and zero errors. With the same top bench and `--seed=16 +SPEED=0 +BURSTS=60`, CWL 18 and TWTR_L 15 require 37. The submitted design gave `CHECKS 62806`, exit 0. The copy gave 25 occurrences of `LIMIT TWTR_L: 36 slots, at least 37`, exit 1. This is a programmed-limit test under 4.3.

### Points 32–34

- 32. The ages after a command first see its sampled settings. An intervening edit cannot prevent that comparison. Then `ap_runs_down` preserves the remaining RRD, column and turnaround distances and shifts the individual ACT waits on ACT. `act_exact` now requires the larger operand on both ports. TRFC has a separate age check. The contract requires zero refresh wait at rest and unchanged settings across consecutive running cycles. The upper bound `old_left_q` alone would not establish any minimum.
- I drove 45,000 block cycles from an independent absolute-slot calculation (Python random seed 707). It compared all seven ports, with 11,759 settings draws, 7,735 stopped cycles, 9,086 ACTs, 1,142 reads, 13,241 writes and 80 refreshes. Result `SAMPLES 45000`, exit 0. One pending property at finish. In a separate copy, allowing rest with up to five bank slots left broke `mc_bank.am_rest` in both restart seeds.
- 33. `distances` retains the latest absolute deadline by kind and source bank, and the four TFAW origins keep separate limits. Repeating T4 with TRC 20 to 127 and back gave `AGAIN 63` and `CHECKS 112513` without the old rejection.
- 34. `promise_check` preserves the obligation through further PREs and accepts a used-row conflict. The outstanding issue is 35.

At `eb14229` with kirimasim 0.7.4, `python3 tests/sims/run.py --only mc_waits mc_checks ddr_mc_again ddr_mc_rand` reported four pass lines. The first two printed `CHECKS 849324` and `CHECKS 484964`. Both restart seeds reached `AGAIN 63`. `python3 scripts/mutate.py --only limits_window_hidden limits_lost_at_rest sched_opens_before_refresh` detected all three by ACT0, TFAW and SHUT respectively. With `--formal --jobs 1` on the first two, both engines and replay found `ap_exact` and `ap_runs_down` at sample 1.

`python3 scripts/dv.py formal --block mc_limits --jobs 1` reported 9/9 assertions at two samples and 5/5 covers. Only kirimasim-formal answered `ap_sound`. The native query timed out. I used disposable copies in `work/`, with some simulations overlapping formal runs. I did not repeat full CI or prove all top histories. To check the remaining interface assumptions, bind the register equations and the handover conditions at the top and exercise the boundary cases above. No approval is recorded.

## Follow-up on 35 and 36, 2026-12-28

`62fcc63` arrived during the review. I repeated the cases for 35 and 36 in a separate copy under `work/` with kirimasim 0.7.4. Both gaps were addressed in these runs.

- 35. The bench now saves command order and flags at the rising edge and calls `judge` after `waits.settle()` at the falling edge. I repeated P with PRE at 44 and at 48. When AR came one cycle later, both cases gave `due=1` and `SHUT` on ACT 64. With AR in the PRE cycle, both process orders at both slots gave `due=0` and exit 0. `python3 tests/sims/run.py --only mc_checks` printed `pass` and `CHECKS 485120`. The sparse seed 21 gave `CHECKS 311211` with no report.
- 36. The new `ap_sums` compares all three derived inputs with nine-bit sums. The new run `--seed=16 +SPEED=0 +SUMS=1 +BURSTS=100` requires an exact observation of each maximum. It gave `CHECKS 89093` and exit 0. With `top_twtr_short` the same run gave exit 1, failures of `ap_sums` and 35 reports of `LIMIT TWTR_L: 38 slots, at least 39`. CWL is now forced to 20 in this run.

I ran the two selected variants through the simulation harness. I did not rerun the other variants, full CI or a formal proof at the top. To check the remaining integration assumption, prove the sums at the register boundary for every legal configuration.

## Same-cycle PRE and the next command, 2026-12-28

I rechecked `62fcc63` as requested. The results for 35 and 36 above stand. The answer to [Q-38](questions.md) exposes a separate assumption in the bench at the end of work.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 37 | other | `tb_ddr_mc.sv:570–578`, `mc_check_pkg.sv:151–155` | 5.1#7, 5.6#9, 5.8#1–2, Q-38 | With no debt, a disable can finish while the next command is still constrained. `end_of_work` calls `other(1'b0)` even though no command came. It reports a violation immediately and clears the obligation. | Probe below, one REFRESH as the only command after re-enable. | Keep the queue-empty check. Preserve the obligation through the idle interval and decide it on an actual command. Test both possible next commands. |

I injected a PRE event into the bench only. With TREFI 100, four clocks after `start()`, I called `refresh_next.saw(1,0,1,0)` for a used row with no request waiting. The falling edge set `due=1`. I disabled over APB before any interval elapsed, called `end_of_work` and enabled again. With debt 0 the bench gave `END: a PRECHARGE was for a REFRESH that has not come` and cleared the flag. After 104 clocks the only command had been REFRESH. Omitting just the call at line 578 in a copy preserved the flag and the same run exited 0. Injecting a non-PRE, non-REF command event after re-enable instead gave `SHUT`. This tests the bench state. I did not observe the submitted design issuing that early PRE.

I also isolated lines 171–176 of `rtl/ddr_mc.sv` with the declared widths. An integer reference checked all 64,800 legal tuples of CWL, TWR, TWTR_S and TWTR_L from 4.3. The run printed `CHECKS 64800`, exit 0. Shortening each sum separately by one only at `(20,31,14,15)` broke both the reference check and `ap_sums` in each of three runs. These tests used kirimasim 0.7.4 in `work/`. They cover the arithmetic. A top-level proof of the paths from the registers to the consumers remains open.

## Follow-up on 37, 2026-12-28

At `a0dee74` the bench keeps the duty of [Q-38](questions.md) across the end of work. Only a command of the block can discharge it. The original example now ends work with `due=1` and debt zero. The first automatic REFRESH clears the flag without a report. An ACTIVATE first gives one `SHUT`. The check on the queue of commands at the end of work remains in place.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 38 | check | `tb_mc_checks.sv:310–321`, `tb_ddr_mc.sv:226–230,570–578` | 5.6#9, Q-38 | The new cases call `promise_check` directly. Empty cycles do not exercise the end of work or the distinction between software and the block. The new tests still pass if the fault in 37 is restored. | Restoring just the previous `tb_ddr_mc.sv` below. | Keep the class cases. Add a bench test that passes through `end_of_work`, a software REFRESH and re-enable with the duty set. Check the flag before and after the software command, then try an automatic REFRESH and an ACTIVATE separately. |

### Evidence

- I repeated the injected event above, including a further PRE before the first non-PRE command. I also tried a software REFRESH, MRS or PRECHARGE ALL and 201 clocks at idle. No software command cleared the flag. With the old unconditional observation of non-PRE commands alone restored, a software REFRESH cleared it and the next ACTIVATE escaped.
- To test the actual command path, set TREFI to 100 and, four clocks after `start()`, set bank 0 open and used in the bench. With no waiting request, call `command(4*cycle,0,1,17'h08000)` just after the rising edge. After the falling edge disable over APB, end work and set `own=0`. Try no software command, a REFRESH or an MRS. After software is idle, wait 201 clocks and enable. Waiting 104 clocks gave one automatic REFRESH and no error in all three runs. In three separate runs, queuing a single read at zero instead gave one `SHUT` on ACTIVATE, followed by READ. Without the injected PRE the read gave no error.
- `python3 tests/sims/run.py --only mc_checks ddr_mc_again` and a separate `ddr_mc_rand` gave three pass lines. The first gave `CHECKS 485140`. Both restart runs reached `AGAIN 63`. With only `tb_ddr_mc.sv` restored from the parent, the same suites still passed, including all six random variants with identical check counts. The six directed command runs with that older file all gave the premature `END`, cleared the flag and gave no `SHUT`.

I used kirimasim 0.7.4 in copies under `work/`. The initial row and PRE were synthetic bench history. I did not observe the submitted RTL issuing such an early PRE. The short probes ended with 20 pending property attempts each. I did not run full CI or formal proofs. To check reachability, cover a refresh PRE with no debt through disable and handover. No approval is recorded.

## Follow-up on 38, 2026-12-28

At `ea303da` the third run of `ddr_mc_again` exercises the handover in the bench. It detects both regressions from 38. The submitted bench judged ACTIVATE in its own cycle in all three cases. The new test can also accept a later judgment.

| # | Kind | Place | Clause | What happens | Shown by | Proposal |
| --- | --- | --- | --- | --- | --- | --- |
| 39 | check | `tb_ddr_mc.sv:231,397–400,989–1001` | 5.6#9, Q-38 | `shut_wanted` stays armed until the read finishes or a violation consumes it. If ACTIVATE is missed, the following READ can satisfy the expectation instead. | The change below passes `+DUTY=1` with `CHECKS 52424`. | Mark the first command of the block other than PRE in the command decoder. In the ACT cases require ACT there and exactly one violation at that cycle's falling edge. Check that the duty has cleared then. Continue to reject later violations. |

### Evidence

- `python3 tests/sims/run.py --only mc_checks ddr_mc_again` gave two pass lines. The class test gave `CHECKS 485140` and both restart seeds reached `AGAIN 63`. The third run gave `CHECKS 52424`. With no software command, a software REFRESH or an MRS, the flag survived both handovers. An automatic REFRESH cleared it silently. ACTIVATE caused the expected violation each time. Instrumented runs with seed 2 at 1600 and seed 1 at 2400 gave `CHECKS 52471` and `CHECKS 73405`.
- I restored the two old faults separately. Calling `refresh_next.other(1'b0)` at the end of work gave six premature `END` reports. Removing the ownership guard at line 231 lost the flag in all four cases with a software command. Both runs failed.
- For 39, change only `else if (own)` at line 231 to `else if (own && act_n)`. With seed 1 at 1600 the three ACTs came at cycles 2377, 4683 and 6863, phase 0. In the copy the flag remained set until READ two cycles later in phase 3. All three late reports counted. In a separate synthetic call sequence to `command` with bank 0 open and used, PRE bank 0, ACT bank 1, PREA and REF at slots 64, 128, 192 and 256 gave one `SHUT` on ACT in the submitted bench and none in the copy.
- I tried the proposed check in a copy. The submitted logic gave `CHECKS 52427` and `CHECKS 73408` at 1600 and 2400. Skipping ACT at 1600 failed exactly the three ACT cycles above, each with zero violations and the flag still set.

I used kirimasim 0.7.4 under `work/`. The default duty run ended with 19 property attempts pending. The first PRE is synthetic. These tests cover the bench. I did not establish RTL reachability, run formal proofs or repeat full CI. The reachability check proposed for 38 still applies. No approval is recorded.

## Follow-up on 39, 2026-12-28

I rechecked `7a81e51`. Point 39 is addressed. In `tb_ddr_mc.sv:229–235,400–409,996–1005` the first command of the block other than PRE marks the cycle to judge. At the falling edge the bench checks the command type, the exact number of violations and the cleared duty. A later READ can no longer satisfy the test in place of ACTIVATE.

- With `--seed=1 +DUTY=1` at 1600, the first automatic REFRESH came at cycles 2084, 4316 and 6563 in the three REF cases. Each gave zero violations. ACTIVATE came at 2377, 4683 and 6863 in the other cases. Each gave one. The duty was clear at the falling edge in all six cases.
- Where the fault is inserted matters. Applying `own && act_n` to the whole branch at line 233 skips both the ACT and its marker. All three cases failed with `DUTY` on the READ at 2379, 4685 and 6865 because it was the wrong command. Skipping only `refresh_next.saw` for ACT at line 234 kept the marker. Each ACT then failed in its own cycle with zero violations and the duty still set. Each later READ also gave `SHUT`.
- I separately forced the count to zero, forced it to two and left the duty set with the correct count of one. Each change failed on all three ACT cycles. Both old faults of 38 still failed separately.

I used kirimasim 0.7.4 in copies under `work/`. `python3 tests/sims/run.py --only mc_checks ddr_mc_again` gave two pass lines, `CHECKS 485140` for the class test, `AGAIN 63` twice and `CHECKS 52424` for the duty run. I also traced all six cases at 1600 with seed 2 and 2400 with seed 1. The default duty run ended with 19 property attempts pending. This checks the bench with a synthetic PRE. I did not repeat full CI or formal proofs. The RTL reachability check described under 38 remains open. No approval is recorded.

## Reachability for 38 and 39, 2026-12-28

I checked `ed5ffbe`. I found no new fault. The scheduler cannot issue the idle PRE of the Q-38 example with zero debt while enabled. An all-bank PRE at zero debt can still be part of ending work (5.1#6). The synthetic history in the bench remains useful for checking 5.6#9.

- `mc_sched.sv:179–207,364`. `ap_why` requires a waiting request for a one-bank PRE and either `want` or `close` for PREA. The first test alone does not identify the waiting bank or row. I added a check in a copy for a valid request to a different row of that same bank. It held in the two-sample scheduler target. `mc_refresh.sv:33–43,109` gives `close` only while draining without work, and `ap_due` needs current debt for `want`. The tick ending the first interval cannot stand in for current debt.
- `mc_sched.sv:210–217,227–242,334–347`. The new term of `sound` is inductive. Reset clears both `closing_q` and the open mask. Entry needs PREA for a wanted refresh. PREA clears the mask and excludes a simultaneous ACT. While the latch stays set, `stop` prevents reopening. Thus the latch alone cannot cause another PREA through `shut`. The standalone proof uses `am_open` for the actual mask. `am_first` constrains the initial non-reset state and `ap_sound` checks the successor. In separate copies, closing all banks just because no request waited broke `ap_why` at sample 0. Setting the latch on ACT broke `ap_sound` at sample 1.

### Runs

I ran `python3 scripts/dv.py formal` with `--jobs 1` in copies under `work/`. The counts include three queue contracts checked as assertions in each scheduler target. The scheduler targets keep the seven external assumptions listed in the block record.

| Target | Assertion samples | Assertions | Covers | Checkers |
| --- | --- | --- | --- | --- |
| `mc_refresh` | 2 | 12/12 | 3/3 | Both |
| `mc_sched` | 2 | 18/18 | 7/7 | kirimasim-formal |
| `mc_sched_reset` | 7 | 18/18 | 7/7 | kirimasim-formal |

`refresh_wanted_early` failed `ap_due` in simulation, with both formal checkers at sample 0 and in replay.

### Connection check

In a separate temporary harness I connected the implementations of `mc_queue`, `mc_sched`, `mc_refresh` and eight `mc_bank` instances as in `ddr_mc`, including `work` and the delayed column indication. Request, register and timing inputs were free. No block assumptions were imported. A separate bit records PREA with `want` until REF or reset. For a two-sample induction check the first sample was reset or satisfied all of these conditions, which were checked again on the successor.

- Debt is at most 9 and is zero outside `run`.
- The bit equals `closing_q`. While set, `run` holds, debt is positive and no bank is open.

Without the bound of 9 my initial state admitted debt 15 wrapping to zero. I included the bound in the invariant checked on the next sample. With it, kirimasim-formal checked the invariant and six consequences for each queue depth from 4 to 16. They exclude the idle zero-debt PRE, an intervening command and handover with the bit set. At queue depth 4, forgetting the latch or leaving bank 1 out of PREA broke the invariant. From reset the covers reached PREA for a debt, REF while disabled with the bit set, and PREA at zero debt for shutdown. Those covers use unconstrained timings.

This checks safety at command selection. It does not prove eventual service, all register and AXI contracts or delivery through the registered PHY interface. To check delivery, follow the selected slot through `mc_dfi` with reset and software handover. I did not run full CI. No approval is recorded.
