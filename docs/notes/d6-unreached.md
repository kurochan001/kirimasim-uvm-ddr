# Record of step D6: points that no run reached

[日本語](d6-unreached.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.6, UVM 2020.3.2, kirimasim-formal-native `597689a`.

This is the first review of the coverage (task T-25) and the proposal for the exclusions (T-27). The numbers are those of the [whole regression](d6.md#the-regression-after-the-join) in the build `ddr_mc`, and they are the same with kirimasim 0.7.5 and 0.7.6. The session that wrote the RTL has sorted the points. Nobody has reviewed this record. On 2027-01-02 the maintainer [accepted the exclusions](d6.md#coverage-exclusions) below.

## Result

| Kind | Open | A test is missing | Cannot be reached |
| --- | ---: | ---: | ---: |
| Lines of the design | 3 of 901 | 0 | 3 |
| Branches of the design | 3 of 568 | 0 | 3 |
| Toggles of the design | 170 of 16,772 | 0 | 170 |
| Covers of the design | 3 of 285 | 2, written since | 1 |
| Bins of the 11 covergroups of the item table | 0, beside the 50 that are [excluded](d6.md#coverage-exclusions) | 0 | 0 |

Before the last tests 900 toggles were open. The sorting found four cases that no test had tried, and all have one now. The first two came before this regression: long latencies, such as CL 24 with CWL 16 (`t_latencies`), and a request that is passed 128 times or more (`t_most_passes`). The other two are the [covers](#the-covers) below.

## What cannot be reached

| Group | Points | Where | Reason | What shows it |
| --- | ---: | --- | --- | --- |
| 1 | 48 toggles | `passed` of the place 7, in [mc_queue](../../rtl/mc_queue.sv) and [mc_sched](../../rtl/mc_sched.sv) | Nothing stands behind the last place, so nothing passes it (5.6#7) | Proof `queue_place_7` |
| 2 | 80 toggles | `rest_data_q` from bit 96 on, `rest_strb_q` from bit 12 on, `wr_new[0]`, `wr_new[5]`, `rd_new[0]` and `wr_valid_q[5]`, in [mc_dfi](../../rtl/mc_dfi.sv) | At most three quarters of a line stay for the next cycle. With CL from 9 to 24 and CWL from 9 to 20 (4.3) no data begins so early or so late | Proof `dfi_slots` |
| 3 | 10 toggles and the cover `cp_full` | The eighth word of the FIFO `u_cut`, in [mc_axi](../../rtl/mc_axi.sv) | At most eight read bursts are outstanding (2.3#15). One of them is being cut, or the FIFO hands its word on at once | Proof `axi_fifo` |
| 4 | 16 toggles | `own_col[5]`, in [mc_sched](../../rtl/mc_sched.sv) | A value of 5 bits stands in 6 bits | The line itself |
| 5 | 4 toggles | `pready` | It is always 1 (2.2#1) | The line itself. No transfer of the regression had a wait state |
| 6 | 4 toggles | `clear` of the two FIFOs in `mc_axi` | It is tied to 0 | The line itself |
| 7 | 8 toggles | Bit 2 of `arsize` and `awsize` | These are inputs. A beat of 16 bytes or more does not fit on a bus of 64 bits, so no manager that keeps to AXI4 drives it | The sizes 0 to 2 are tried (BAD-01), and the block compares all three bits with 3 |
| 8 | 3 lines and 3 branches | The loops over the earlier places, for the place 0, in `mc_queue` and `mc_sched` | There is no earlier place, so the body of the loop never runs | The bounds of the loops |

For group 7 there was a choice. A test could drive these sizes against the rules of AXI4, and the block would answer SLVERR. The maintainer chose to exclude it with the others.

### The proofs

`python3 docs/notes/d6-unreached/prove.py --out work/unreached` adds properties to copies of the three blocks, and asks the checker for an induction over all their states. It took 49 s on a busy Mac.

| Question | Answer |
| --- | --- |
| `queue_place_7`, `dfi_slots`, `axi_fifo` | Proved |
| The place 6 of the queue in place of 7 | Fails, as it has to |
| CWL up to 21, or CL from 7 on | Both fail, as they have to |
| At most six words in the FIFO | Fails, as it has to. Seven can stand there |
| `axi_fifo` without the assumption below | Fails, as it has to |

- `queue_place_7` and `dfi_slots` need only the assumptions that the blocks have already, and the ranges of section 4.3.
- `axi_fifo` assumes that a read burst never holds 31 places for lines. There are 16. The proof does not show this by itself.
- Only one checker gives these answers. kirimasim-formal has not been asked.

### The covers

The criterion C-09 of the plan wants each missed cover of a formal target hit, shown as not reachable, or accepted. So `python3 scripts/dv.py unr --coverage <regression>` asked about the three (T-26). Every other cover of these blocks was reached by the regression. `mc_sched` and `mc_sched_reset` have other blocks inside, and kirimasim-unr does not take them. No cover of `mc_sched` is open.

| Cover | Answer of kirimasim-unr | What followed |
| --- | --- | --- |
| `cp_int_status_ref_late_both` of `ddr_mc_regs` | `REACHABLE`, replayed | `t_set_and_clear` (ACC-01) had stepped a clear over the events of AXI_ERR and IDLE, and not over that of REF_LATE. Now it has all three. The planted bug `regs_late_clear_wins` is new, and the test finds it |
| `cp_lost` of `mc_refresh` | `REACHABLE`, replayed | The same part of the test loses at most one refresh between two REFRESH commands. So the count is 1 while the debt is 8 |
| `cp_full` of `sync_fifo` | `ERROR`, the known gap [G19](tool-gaps.md) | In the formal target of the FIFO by itself both checkers reach it. In `mc_axi` it is group 3 above. The other FIFO, `u_sent`, was full in the regression |

With the seeds 1 to 6 each run of the extended test matches the first two covers.

## Bins of the agents

26 bins are open in the covergroups that come with the agents for APB and AXI4. No item of the table and no criterion of the plan asks for them, because the agents serve other designs too.

| Bins | Why they are open |
| --- | --- |
| 11: wait states of APB, a transfer that hits the limit of time, and a reset during a wait state | PREADY is always 1 (2.2#1) |
| 7: the values 1 to 7 of PPROT | The block has no such port (2.1#56) |
| 3: EXOKAY | The block never gives it (2.3#9) |
| 2: write data before the address, and both together | WREADY is 0 until the block has the address (2.3#11) |
| 3: an answer in the next cycle, and its cross | The block is never so fast. Nobody has proved this |

## Not confirmed

| What | How to check it |
| --- | --- |
| This sorting, by somebody who did not write the RTL | A review with the [checklists](../ai/REVIEW.md) |
| The builds with the queue depths 4 and 16. They run six simulations each, and their open points are not sorted | The item PAR-01 names what has to run there |
