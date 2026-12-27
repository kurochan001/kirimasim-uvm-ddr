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
- A reset ends every open burst with `was_reset`. A burst that a sequence offers during a reset waits for its end.
- When the bus stands still for `max_silence` cycles, the driver reports it, ends every burst with `timed_out` and keeps its signals until the next reset. To take back a VALID would break the protocol.

## What was run

On a Mac with Apple silicon, on 2026-12-28. The simulations also run in the check `sims`, and the faults in the check `mutants`.

| What | Result |
| --- | --- |
| The self-test `axi4_mgr`, seeds 1 and 2 | Pass, about 35,000 comparisons for each seed. The test compares what the sequence asked and got, what a small subordinate saw and sent, and what the monitor reports |
| The same with the seeds 1 to 24 | Pass |
| Forbidden bursts, sent on purpose | Six kinds, each reported by its assertion: over a page as a write and as a read, a wrong length of WRAP and FIXED, AxCACHE, strobes outside the beat |
| Faults of the subordinate while the agent drives | Seven kinds, each reported |
| `axi4_rules`, which breaks each of the assertions of the interface without an agent | Pass. It is as in the template |
| 12 planted faults, `mutants/mgr_*.patch` | All found, each by the part of the self-test that is aimed at it |

The first form of the self-test had two weak places. A burst that a reset ended could look as if it had its answer, and nobody would have seen it. And two of the planted faults counted as found by a report that the self-test provokes itself. `scripts/mutate.py` now also takes the reports of UVM and the name of the part.

## Not confirmed

| What | How to check it |
| --- | --- |
| The agent with a real design | The bench of step D5 |
| The rules against the text of the AXI4 specification. They come from knowledge of the protocol, as those of the template | Somebody reads the clauses |
| The agent in the eyes of others. The session that wrote it also wrote its self-test | A review with the [checklist](../ai/REVIEW.md) |
| Other widths than 4 bits of ID, 32 of address and 64 of data | Change `axi4_pkg.sv` and run the self-tests |
