# Record of step D3: the agent axi4_mgr

[日本語](d3-axi4-mgr.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.4, UVM 2020.3.2.

The agent plays the masters in front of a design with an AXI4 port, as step D3 of the [plan](../ddr/PLAN.md#steps) asks. It knows nothing of `ddr_mc` and is meant for the template. It stands in [tb/agents/axi4_mgr/](../../tb/agents/axi4_mgr/axi4_mgr_agent_pkg.sv).

## How it works

| Part | What it does |
| --- | --- |
| `axi4_mgr_item` | One burst. A sequence fills in the request with `set()` and `choose_data()`, and the driver the answer |
| `axi4_mgr_driver` | Drives the five channels in one process, at each clock edge |
| `axi4_mgr_burst_seq` | One burst, to its end |
| `axi4_mgr_random_seq` | Any number of random legal bursts, with weights |
| `axi4_mgr_coverage` | Sizes, bursts at a time, and data before or after its address |

The rules of the bus are the assertions of `axi4_if`, and the monitor and the coverage of the bursts are those of `axi4_mem_agent`. So the listeners of both agents get the same items.

To connect it, put an `axi4_mgr_cfg` with its virtual interface into `uvm_config_db` as `cfg`, as with the other agents. The files are those of `axi4_mem`, then `axi4_mgr_agent_pkg.sv`. The [guide](../guide/environment.md#the-settings) has the settings.

## Choices

- `finish_item()` returns when the driver has taken the burst, and `wait_end()` when the burst has ended. A sequence can so keep up to `max_reads` and `max_writes` bursts open.
- A burst costs no call of the constraint solver. A trial with constraints for the shape of a burst and its 4 KiB page took about 20 ms for each one, as much as half of the time that the whole bench of the first trial needed for a burst. The random sequence chooses legal values itself, with weights that a test sets.
- `set()` takes every value. A test can so send what the protocol forbids, and the interface reports it.
- `address_wait` and `data_wait` count cycles. No channel waits for the READY of another one, because a design may wait for the VALID of both.
- A reset ends every open burst with `was_reset`. A burst that a sequence offers during a reset, or that still waits for room when a reset comes, starts after the reset.
- When the bus stands still for `max_silence` cycles, the driver reports it and ends every burst with `timed_out`. What it offers stays until it is taken, since to take back a VALID would break the protocol. Nothing new follows until the next reset.

## What was run

On a Mac with Apple silicon, on 2026-12-28. The simulations also run in the check `sims`, and the faults in the check `mutants`.

| What | Result |
| --- | --- |
| The self-test `axi4_mgr`, seeds 1 and 2 | Pass, about 75,000 comparisons for each seed. The test compares what the sequence asked and got, what a small subordinate saw and sent, and what the monitor reports |
| The same with the seeds 1 to 24 | Pass |
| Forbidden bursts, sent on purpose | Six kinds, each reported by its assertion: over a page as a write and as a read, a wrong length of WRAP and FIXED, AxCACHE, strobes outside the beat |
| Faults of the subordinate while the agent drives | Seven kinds, each reported |
| `axi4_rules`, which breaks each of the assertions of the interface without an agent | Pass. It is as in the template |
| 24 planted faults, `mutants/mgr_*.patch` | All found, each by the part of the self-test that is aimed at it |

The first form of the self-test had two weak places. A burst that a reset ended could look as if it had its answer, and nobody would have seen it. And two of the planted faults counted as found by a report that the self-test provokes itself. `scripts/mutate.py` now also takes the reports of UVM and the name of the part.

## After the review

Codex [reviewed](review-d3.md) the agent on 2026-12-28 and had six findings about the bench. This is what became of them.

| # | What was changed |
| --- | --- |
| 1 | After giving up, the driver offers an address or a beat only until it is taken. Before, it went out again in each cycle once READY came back. The self-test releases the bus after the end, for a single beat and in the middle of a write |
| 2 | `scripts/mutate.py` counts for a self-test only what a part did not announce, with the seed and the part. A report that did not come is `missing`, and it counts only when the patch says so. The two examples of the review are unit tests. The lines `Expects` of 14 patches name the report exactly now, and all planted faults of the self-tests with parts were run again |
| 3 | A burst that waits for room goes out after the reset, and once. The driver looks at the room and at the reset in one condition. The self-test has resets of 1 to 3 edges, for reads and writes |
| 4 | `longest` holds for a WRAP burst that becomes INCR, and `max_wait` 0 means no wait. The self-test checks both limits for 45 combinations of settings |
| 5 | The strobes of `choose_data()` are compared with a walk through the bytes, for each type, size and first lane, and one write has fixed strobes. `worst()` is tried with each response in each place |
| 6 | No change of the agent. An unknown bit of the bus is a 0 in the item, which says so now. The interface and the monitor report it, so the checks have to stay on. Step D5 tracks the written bytes and the lanes in use |

The last part of the review has advice for the bench of D5, which its session has.

### After the second look

Codex [looked at the corrections](review-d3.md#second-look-2026-12-28) on the same day and had four more findings.

| # | What was changed |
| --- | --- |
| 7 | The driver decides whether to give up before it makes the next offers. An offer that fell due at this edge went out after the end of its burst. The self-test has 21 cases with an address, data or both due around the edge |
| 8 | `scripts/mutate.py` counts for a self-test only the reports of its parts, now with the seed. What the harness says beyond them, such as that no part breaks a property, explains a failure and detects nothing |
| 9 | Each case after giving up is a part with an expected report of its own |
| 10 | The self-test sends 64 aligned writes with `with_holes` at 0 and 64 with 100, and counts the strobes on the bus |

Three planted faults came with this: `mgr_offer_after_end`, `mgr_stuck_once` and `mgr_holes_ignored`.

### After the third look

Codex [looked once more](review-d3.md#third-look-2026-12-28) and had one more finding about the self-test, and none about the agent. All the offers around the edge of giving up were writes (11). The self-test now has seven more cases with the address of a read, and `mgr_read_after_end` is the planted fault.

### After the fourth look

Codex [looked at that correction](review-d3.md#fourth-look-2026-12-28) and had one finding about the self-test, and none about the agent. The cases only looked at offers that did come, so an agent that left out the last one before it gives up went through (14). Each of the 28 cases now requires the exact number of addresses and beats: all that is due in time, and nothing later. `mgr_read_lost_at_end` is the planted fault.

Codex also looked at how `scripts/mutate.py` judges a planted fault, and found four ways to a wrong detection. They concern every planted bug of the project, not only those of this agent.

| # | What was changed |
| --- | --- |
| 12 | Only a run that got to the simulation has reports. An error of the build, an argument of a run and a word about its end do not count |
| 13 | A name at an end of `Expects` has to be whole: `ap_trc` is not `ap_trcd` |
| 15 | A report that is missing counts only when its part went to its end. The next line `PART`, or the last line `CHECKS`, shows that |
| 16 | The name of a failed assertion comes from the statement at the place that the simulator names. An assertion without a label has no name. Before, it could get the name of the one above it |

The judge and the early end of the runs share these rules, in `scripts/detection.py`.

### After the fifth look

Codex [checked the exact numbers](review-d3.md#fifth-look-2026-12-28) with limits from 3 to 16 and found them right. One gap of the self-test was left: an agent that gives up in the very cycle of the last handshake went through (17). The self-test now requires the exact time from the last handshake to the end, and lets a read and a write whose offer comes at the last moment get their answers. `mgr_limit_before_move` is the planted fault.

## Not confirmed

| What | How to check it |
| --- | --- |
| The agent with a real design | The bench of step D5 |
| The rules against the text of the AXI4 specification. They come from knowledge of the protocol, as those of the template | Somebody reads the clauses |
| The corrections after the review, by somebody who did not write them | Codex looks at them |
| Other widths than 4 bits of ID, 32 of address and 64 of data | Change `axi4_pkg.sv` and run the self-tests |
