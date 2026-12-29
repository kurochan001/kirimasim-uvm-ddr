# Review of the checks for kirimasim 0.7.5

[日本語](review-kirimasim-0.7.5.ja.md) · The English version is the reference.

2026-12-29 · Codex · Independent review of `d1a0805e8c74da98b9baf14752abe28f381a164b` against `8a0a762`. Line numbers refer to the reviewed commit.

I found no relaxation of the prior checks. The revised examples fail on the old version and detect wrong data on the new one. I reproduced the expected results on macOS arm64. Two checks still accept faulty variants, and one sentence of the [release record](kirimasim-0.7.5.md) needs qualification.

## Findings

1. D0 gap 1. [gap_strobe_clock.sv](d0-trials/gap_strobe_clock.sv), lines 7 and 12–17. The [D0 record](d0-trials.md#gaps) says the assertion sees each rise once. The check at 25 ns sees only the total. In a copy I replaced `edges++;` with `if ($time == 5) edges += 2;`. Counting the first rise twice and ignoring the second passed `d0_gaps`. Selecting `dqs[1]` also passed because both bits carry the same pulses. Check the time of each event in the assertion's pass action, in order at 5 and 15 ns, and keep the final count. Drive bit 1 low while retaining both net drivers. This variant passed the original stimulus and rejected both the wrong bit and pulses shifted by 1 ns.
2. M0 G1. [run.py](m0-probes/run.py), lines 71–74 and 172–176. The loop discards the result object. Adding `$stop;` just after the second print in [gap_slice.sv](m0-probes/dpi_arrays/gap_slice.sv) gave exit code 0, both CRCs and `end.reason=stop`. The runner reported `pass dpi_arrays`. Require a simulation result and check its end as well as the exit code and the ordered values. All three unmodified examples end with `quiescent`. A missing result or a stop should fail. This also applies to the dynamic array and queue, which already relied on the exit code and log.
3. [English](kirimasim-0.7.5.md) and [Japanese](kirimasim-0.7.5.ja.md) records, line 17. The claim that only bin names differ is too broad. The top-level `design` identifier in `coverage.json` also differs. Even two fresh builds of `d1a0805` at the same path with 0.7.5 gave different identifiers for `t_reset_values`, seed 1 (`ed683933505f` and `94dda5ef1d08`, prefixes). Describe the added bin names and the equality of counts. The identifier alone cannot establish a change in behaviour.

## Checks on the examples

I ran both revisions of `tests/sims/run.py --only d0_gaps` and `docs/notes/m0-probes/run.py --only dpi_arrays` with each release, using separate output directories under `work/`. I changed only disposable copies for the negative cases.

| Checks | 0.7.4 (`52b90da9e71d`) | 0.7.5 (`632a8c0b9fe9`) |
| --- | --- | --- |
| `8a0a762` | Both runners accepted the expected diagnostics | Both failed. Gaps 1 and 3 exited 0. The old G1 probe omitted the DPI library and exited 2 for an unresolved function, with a different diagnostic |
| `d1a0805` | Both failed. Gap 1 exited 3, gap 3 and the slice exited 2 | Both passed. Gap 2 still required exit 2 and the diagnostic naming `due` |

- [d0_gaps](../../tests/sims/sims_ddr_mc.py), lines 127–137, uses [counted](../../tests/sims/harness.py), lines 61–70. Missing or duplicate check counts, a stop, and zero, one or three pulses failed. The unmodified assertion fired at 5 and 15 ns. With a false property its two assertion failures were at exactly those times. Gap 2 failed the check on success and on a different diagnostic.
- [gap_page_array.sv](d0-trials/gap_page_array.sv), lines 6–10, checks two pages at offset 5, both words with case inequality and the page count. Writing page 3 twice, corrupting either word, writing at the wrong offset or creating a third page failed. The example checks separation between pages. To check separation within one page too, keep a different word at offset 6 on page 3. That additional case ran successfully.
- I calculated CRC-32C independently in Python, shifting left with polynomial `0x1edc6f41`, reversing the bits of each input byte and the final register, with initial and final XOR values of `0xffffffff`. The check string `123456789` gave `e3069283`. Bytes 1, 2, 3 and 2, 3, 4 gave `f130f21e` and `dc76cef1`. Passing the whole array, repeating or swapping the slices, changing byte 4, omitting a result and adding an extra eight-digit hexadecimal result all failed. The dynamic array and queue now reject an extra eight-digit hexadecimal result too. The pattern only counts lines of eight lowercase hexadecimal digits. An additional line of `xxxxxxxx` went unnoticed. The slice runs from source. The separate fixed-array test passed from source and saved SIR.

## Comparison with the release record

- I checked the two 0.7.5 release archives against the published SHA-256 sums and [tools.lock.json](../../tools.lock.json). Both matched. `dv.py vplan check` reported zero errors and warnings for both workbooks. Comparing all populated cells in the plan found one value change, `environment!B3` from 0.7.4 to 0.7.5.
- On 0.7.5 the full simulation runner from `8a0a762` reported 45 passes and just the expected failure of `d0_gaps`. At `d1a0805` all six M0 trials and the selected simulations `gaps`, `d0_pins`, `d0_pages`, `d0_two_clocks`, `d0_gaps` and `ddr_rules_limits` passed. The two-clock read and write failure counts were 209 and 223 at DDR4-1600, 248 and 259 at DDR4-2400 on each version.
- I ran `python3 scripts/dv.py regress --tag functional --jobs 4` with UVM 2020.3.2 and kirimasim-regress `ee3f6af`. I paired the fresh results in `work/review-kirimasim-d1a0805/regression` with `work/review-d5-final` (`de4df7e`) by item, test and seed. The RTL, bench, test sources and exported item table match. Each set covered 48 tests in 107 unique runs. All passed on the first attempt with `finish`. The report lists 37 items passed and 75 not run.
- The 107 log pairs matched after dropping the invocation line and normalising the relative UVM path. After excluding `design` and the 131 added `points[].name` fields, the parsed coverage files matched in full for each pair and the merged pair. Each has 131 bins, 70 directives and 23,244 code points. The merged counts agree with both records, with 898/901 lines, 565/568 branches, 15,866/16,772 toggles, 103/131 bins and 17/70 RTL covers.
- [check_ddr_limits.py](../../tests/sims/bench/check_ddr_limits.py) gave identical output for both regressions with their separate self-tests. LIM-05 passed at both speeds, with 19 integrated paths and 20 exact and 20 one-slot-short TRP_MRS cases per speed.

## Limits

The comparison covers observable outputs. To compare unlogged random choices, trace those choices for the same seeds. I verified the Linux archive only by checksum. Repeat the simulations on Linux x86-64 to check execution there. This review did not rerun the full mutation or formal suites or assess later replay changes. Those results are separate from the functional regression.
