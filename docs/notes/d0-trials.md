# Trials of step D0

[日本語](d0-trials.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.5.

Three small trials before the design begins, as step D0 of the [plan](../ddr/PLAN.md#steps) asks: the pins with a real pattern of commands, the content of the DRAM in pages, and assertions with two clocks. Their sources are in [d0-trials/](d0-trials/tb_pins.sv).

## Environment

- Linux x86-64, Ubuntu 24.04, 2 virtual CPUs of a Xeon at 2.1 GHz with 8 GB of memory. Run on 2026-12-27.
- The release archives of kirimasim 0.7.1 (`e7a1e0c8ec14`, the pinned one on that day) and 0.7.3 (`3776daf69ea6`), and an executable built from `main` at `52b90da9e71d`. That build calls itself 0.7.4, and the release of 0.7.4 came from this commit later on the same day.
- No UVM: the trials use none.
- A time is the user time of one run: the median of three runs, with the shortest and the longest one in brackets. Other light work ran on the machine at the same time.

Short forms of all trials run in the check `sims` of `tools/local_ci.py`, on Linux and on macOS in CI. By themselves:

```sh
python3 tests/sims/run.py --out work/sims --only d0_pins d0_pages d0_two_clocks d0_gaps
```

## Results at a glance

| Question | Result |
| --- | --- |
| Do the pins carry a real pattern of commands? | Yes. 20,000 bursts in a random order, with refreshes, at the limits of two speeds. All 10,018 reads came back right |
| What do the pins cost? | 0.06 to 0.09 ms for each burst. The UVM bench of the [first trial](../ddr/PLAN.md#what-a-trial-has-shown) took 44 ms for one |
| How can a model hold 1 GiB? | In pages that exist once they are written. Three forms grow in proportion to the words, and one of them needs 77 MB for 16 MiB of pages |
| Do assertions from CK to DQS work? | Not in 0.7.1 and 0.7.3, which refuse them. On `main` they run, and each of two planted bugs is named by the right one. 0.7.4 is the release of that `main` |

## Trial 1: the pins

A behavioural source fills the four command slots of each cycle and keeps the limits of a table. It starts the DRAM with its mode registers, opens rows ahead for the next eight bursts, refreshes, and compares each read with what it wrote. A model of the PHY turns the slots into pins, and a model of the DRAM answers at the pins with the latencies of its own mode registers. DQ and DQS change on both edges. The limits are those of DDR4-1600 and DDR4-2400 in section 5.3 of the [specification](../dut/ddr_mc_spec.docx).

The times below are the original measurements. That trial left MR0 A[11:9] at zero and used 834 ps at DDR4-2400. The small DRAM ignores WR/RTP, so the read comparisons missed the MR0 error. The current test checks the period (1250 or 833 ps), the order and values of all seven MRS commands at the pins, and the number of write beats received before the run ends. The source now sends MR0 = 0x0310 or 0x0964 and waits for the PHY to finish the last write. The reset waits are still shortened for D0.

With kirimasim 0.7.4, seed 1 and `TWO_CLOCKS`, a repeat at each speed after the corrections gave 10,018 read comparisons and 79,856 write beats in 20,000 bursts. The short run of 2,000 bursts ends with a write and now delivers all 8,664 write beats.

| Limits | DRAM clocks for 20,000 bursts | Version | With the pins | Without them |
| --- | ---: | --- | ---: | ---: |
| DDR4-1600 | 126,476 | 0.7.1 | 3.6 s (3.1 to 4.4) | 1.9 s (1.7 to 2.0) |
| DDR4-1600 | 126,476 | 0.7.3 | 3.1 s (2.9 to 3.3) | 2.2 s (2.0 to 3.1) |
| DDR4-2400 | 154,832 | 0.7.1 | 3.4 s (3.2 to 4.0) | 2.2 s (2.1 to 2.2) |
| DDR4-2400 | 154,832 | 0.7.3 | 3.3 s (3.3 to 4.2) | 2.9 s (2.3 to 2.9) |

- Without the pins, a memory answers in the slots. The difference is the cost of the pins, the PHY and the DRAM together.
- The bursts were 9,982 writes and 10,018 reads, with 19 and 16 refreshes. Of the bytes that were read, 90% had been written before. The others were X on both sides.
- A run needed 35 MB of memory.

## Trial 2: the content of the DRAM

A DRAM of 8 Gbit has 512 Mi words of 16 bits. The plainest model, one associative array of words, takes a time that grows with the square of its content ([kirimasim #396](https://github.com/kurochan001/kirimasim/issues/396)): 100,000 words took 2.4 s. The forms below needed 1.6 to 2.9 s for four times as many words in 512 pages. The forms keep a page for each row of a bank, 1,024 words. Each run writes all words, burst by burst in changing pages, and reads them back. With 0.7.1:

| Form of a page | 400,000 words, 512 pages | 1,600,000 words, 512 pages | 400,000 words, 8,192 pages | 1,600,000 words, 8,192 pages |
| --- | ---: | ---: | ---: | ---: |
| 1: an associative array of words | 2.0 s, 102 MB | 8.9 s, 150 MB | 1.6 s, 102 MB | 7.2 s, 252 MB |
| 2: an object with an array of a fixed size | 2.9 s, 39 MB | 9.3 s, 39 MB | 2.4 s, 167 MB | 9.1 s, 167 MB |
| 3: a dynamic array | 1.6 s, 150 MB | 6.1 s, 150 MB | 3.8 s, 1,468 MB | 10.3 s, 1,468 MB |
| 4: one packed vector of 16,384 bits | 2.6 s, 37 MB | 8.9 s, 36 MB | 2.3 s, 77 MB | 10.4 s, 77 MB |
| 5: a number that leads into one large array | 1.9 s, 438 MB | 6.6 s, 438 MB | 7.7 s, 5,726 MB | 13.7 s, 5,726 MB |

- The forms 1, 2 and 4 grow in proportion to the words, with many pages as with few. The times with 0.7.3 were of the same size.
- The forms 3 and 5 copy whole pages or the whole array when they grow, and need far more memory with many pages.
- Form 4 needs the least memory: 77 MB for 8,192 pages, which are 16 MiB of the DRAM. A word that nobody has written is X. The model of trial 1 uses it, and it is the recommendation for `ddr_dram`.

## Trial 3: two clocks

[trial_rules.sv](d0-trials/trial_rules.sv) checks for a write strobe CWL clocks after WRITE and a read strobe CL clocks after READ. The trial allows a delay of less than floor(tCK / 4) in ps. The command is sampled with CK and the strobe with DQS.

0.7.1 and 0.7.3 stop with `unsupported: a multiply clocked property (not implemented yet)`. The table gives the results on 0.7.4 with 2,000 bursts after the corrections. The PHY now advances the phase and schedules the read response in one process. Previously the two processes could see different phases and return one extra response when a write was late. The check now rejects any such response even during fault injection.

| Run | DDR4-1600 | DDR4-2400 |
| --- | --- | --- |
| Correct | No error | No error |
| The mode register of the DRAM has a read latency that is one clock too long | `ap_read_strobe` 209 times, and 421 reads with wrong data | `ap_read_strobe` 248 times, and 418 reads |
| The write data comes one clock too late | `ap_write_strobe` 223 times, and 377 reads with wrong data | `ap_write_strobe` 259 times, and 377 reads |

- No other assertion reported either bug. An assertion says at once what is wrong, where wrong data only says that something is.
- Not every late burst is reported: when bursts follow each other, a strobe of the neighbour comes at the right time.
- With 20,000 bursts, the two assertions made the runs on `main` 0.6 and 0.8 s longer, from 3.4 to 3.9 s and from 3.9 to 4.7 s. The ranges of the runs overlap.

On 2026-12-27 kirimasim 0.7.4 was released from this same commit, `52b90da9e71d`. The check `d0_two_clocks` passes with its archive for Linux x86-64: each planted bug is named by the right assertion alone. It passes on macOS arm64 too, in [CI](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52041857281) on macos-26 and by hand on a Mac, where the two assertions reported the bugs 209 and 223 times, as in the table for DDR4-1600. The project has moved to 0.7.4 on that day, so a refusal of two clocks is a failure of the check now. With 0.7.5 on macOS arm64 the check reports each bug as often as the table says, at both speeds.

## Gaps

Each has a small example, which the check `d0_gaps` runs. 0.7.4 gives the same three results as the versions of the table. When this session looked on 2026-12-27, kirimasim already had an issue for gap 1 and one for gap 3, so it filed none.

With 0.7.5, which the project uses since 2026-12-29 ([check](kirimasim-0.7.5.md)), the examples of the gaps 1 and 3 run. They check their results now: the assertion sees each rising edge of the strobe once and at its time, and two pages keep their own words. Gap 2 is as before. The check expects this, and fails with 0.7.4.

| Gap | What happens in 0.7.1, 0.7.3 and `main` at `52b90da9e71d` | Way around | Issue |
| --- | --- | --- | --- |
| [1](d0-trials/gap_strobe_clock.sv): a port takes one bit of a net with two drivers, and an assertion uses it as its clock | An internal error, exit code 3: `a strength net operand must be read-only` | A variable that follows the net | [#409](https://github.com/kurochan001/kirimasim/issues/409), closed. Corrected in 0.7.5 |
| [2](d0-trials/gap_property_delay.sv): an argument of a property after `##`, with a local variable that is set behind it | `cannot reference local variable 'due' because it is unassigned at this point in the sequence` | A parameter in the place of the argument | Not filed |
| [3](d0-trials/gap_page_array.sv): an associative array whose elements are arrays of a fixed size | `unsupported: type 'logic[15:0]$[0:1023]' (not implemented yet)` | One of the forms of trial 2 | [#412](https://github.com/kurochan001/kirimasim/issues/412), open. The example runs with 0.7.5 |

## What follows for the project

- The bench runs with the pins. They cost less than 1% of a run with UVM.
- `ddr_dram` holds its content as form 4.
- `ddr_rules` can assert the strobes with two clocks, because kirimasim has them from 0.7.4 on.
- The files of the trials are no base for the design or its models. The session that wrote them had read the RTL that LiteDRAM generates, and the [plan](../ddr/PLAN.md#the-bench) has the RTL, the DRAM and the rules written by sessions that do not see each other's work.

## Not confirmed

| What | How to check it |
| --- | --- |
| The trials with UVM 2020.3.2 | They use no UVM. The tests of the agents use this version in CI, and [pass there](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52024700983) |
| Whether gap 2 is an error of kirimasim. The standard lets an argument stand after `##`, but nobody has compared the case of the local variable with its text | Read IEEE 1800-2023, 16.8 and 16.10, before filing it |
