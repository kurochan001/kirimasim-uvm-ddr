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

The comparison covers observable outputs. To compare unlogged random choices, trace those choices for the same seeds. I verified the Linux archive only by checksum. Repeat the simulations on Linux x86-64 to check execution there. The initial review of `d1a0805` did not rerun the full mutation or formal suites. The additional review below covers the later replay changes. Those results are separate from the functional regression.

## Additional review of counterexample replay on 2026-12-29

Codex · `72c48d7e137763982e0f6e1505c87eba75b6e248` · [replay_sim.py](../../scripts/replay_sim.py), [replay.py](../../scripts/replay.py), [test_formal.py](../../tests/test_formal.py) and the [label section](kirimasim-0.7.5.md#the-label-in-the-messages).

### 4. A failure in a pass action can confirm the wrong assertion on 0.7.5

I reproduced a false confirmation with a real counterexample from kirimasim-formal `5cca453`. In a two-file target, a child drives `q` with `always_ff @(posedge clk) q <= rst_n;`. The top has this single line.

```systemverilog
ap_order: assert property (@(posedge clk) rst_n || (q !== 1'b0)) assume (rst_n);
```

I used `formal.targets` and `formal.run` with the fork checker, depth 2, reset `rst_n` and one job. At sample 0 the checker gave `rst_n=0, q=0`. For a joined target beginning in reset, replay.py lines 105–115 retain just the inputs. In the waveform just before 5 ns, `q` was X. The case inequality was true, so the property passed and its immediate `assume` failed. The simulator reported the line of the property and scope `kf_tb.dut.ap_order`.

| With the same input | Outcome |
| --- | --- |
| Pinned native replay tool `1cecfc1`, directly on 0.7.5 | Unconfirmed |
| Through replay_sim.py lines 33–41 | Reported `ap_order` confirmed at sample 0. The two waveforms differed only in the date |
| Move only `assume (rst_n);` to the next line, or remove the action | Unconfirmed in both cases |

The line contains one literal `assert`, which is insufficient to identify the failing statement. Removing the label lets the native tool accept the action's failure. Its waveform check compares only the retained signals. The native checker itself refused this pass action. The fork checker accepted it. The direct 0.7.4 replay already has this ambiguity. A separate unlabelled `assume property` on the same line can also fool the direct tool.

Require a plain concurrent assertion with an empty action before converting a message. Match the closing parenthesis of the property, allow whitespace and comments, and require the terminating semicolon. Refuse ambiguous lines, including additional checks or macro actions, before the tool can count them. Add this example and the two controls to the integration tests. A false confirmation can set `replayed` in [formal.py](../../scripts/formal.py) lines 534–537 and count a planted bug in [mutate.py](../../scripts/mutate.py) lines 231–240. The formal violation itself remains a violation.

### 5. An instance name can be removed on 0.7.4

The wrapper does not check the simulator version. In a second design an instance `ap_order` contains a property also called `ap_order`. The native checker produced the genuine target `ap_order.ap_order`. On 0.7.4 the diagnostic already ended in the instance name `kf_tb.dut.ap_order`. The direct tool confirmed the genuine report. The wrapper stripped the instance and rejected it. Changing only the report ID and requested target to `ap_order` reversed the results. The wrapper confirmed a nonexistent top-level assertion. This shortened report was a negative control. On 0.7.5 the wrapper handled both reports correctly.

Keep the 0.7.4 scope intact. Use the version in the simulation result to select the message format. Test both reports on both versions through the native replay tool. Preserve the original diagnostic for inspection.

### Evidence and scope

- I found neither pattern in the current 11 targets. I checked the label, line and end of the property in 109 concurrent assertion occurrences, counting reused blocks in each target. I applied each of the 20 formal patches in a disposable copy. The extracted assertion statements of each target matched the originals.
- `python3 tests/test_formal.py -v` passed all 40 tests. The four tests at lines 433–479 cover the text conversion and process handling. The nine cases of [the small harness](../../tests/formal/run.py) gave the expected results on each version, run serially with at most two checker jobs. Unmodified concurrent and immediate assertions replayed correctly. Other labels, another generate index, wrong or repeated failure times and a mismatching retained register were rejected.
- The saved `d1a0805` log reports 11/11 targets, 0/20 confirmed mutants and 5/9 harness cases. The saved `72c48d7` summary reports the formal check passed. I did not repeat full CI or the 20 formal searches. The reproduction files are under `work/review-replay-72c48d7/`, in particular `together`, `separate`, `alone` and `same`.

### The label section in both languages

The two message forms in line 40 match a direct run at 15 ns. Changelog entry #402 discusses labels in action blocks. Cite the direct run for the default failure message. Narrow line 44 to the affected labelled concurrent assertions. The instance comparison is present in the pinned tool at lines 145–166 and in [ea9a90e](https://github.com/kurochan001/kirimasim-formal-native/blob/ea9a90e/tools/replay.py#L630-L668), which I checked by reading the source. A labelled immediate assertion replayed successfully on 0.7.5 even without the wrapper.

I reproduced the prediction in line 45 with the pinned kirimasim-unr `c29566a`. I called `replay_witness` directly on a small module with `ap_order` asserting `a` and `cp_seen` covering `!a` on the rising clock edge. I supplied samples 1 then 0 for `a`. Both versions counted one cover hit in two attempts. On 0.7.4 replay completed. On 0.7.5, `_classify_failures` at lines 347–373 appended the label to the reported scope, looked up `ap_order.ap_order` and returned the finding `ERROR / REPLAY_FAILED` (exit code 3). The record can now distinguish this isolated reproduction from a full `dv.py unr` run on a project coverage point, which remains untested.

## Second look on 2026-12-29

Codex · `3ad4bc8`, `2adbf06` and `693b1ce97813640d38441d2aef91c29b9fd738af` · macOS arm64, kirimasim 0.7.4 and 0.7.5

The original five examples now behave as requested. I found one way to confirm the wrong failure and one way to reject a valid counterexample, both involving escaped identifiers. I also found a timing limit in the D0 check.

### 6. Punctuation inside an escaped identifier changes the replay verdict

[replay_sim.py](../../scripts/replay_sim.py) lines 51–88 use [joined.bare](../../scripts/joined.py) to hide comments and then count parentheses. In an escaped identifier the characters from the backslash through the last character before whitespace belong to the name. Both steps can mistake part of that name for syntax.

I repeated point 4 with the same child, reset, two samples of search depth and fork checker. These two lines in the parent name the result of the original expression.

```systemverilog
wire \ok);// = rst_n || (q !== 1'b0);
ap_order: assert property (@(posedge clk) \ok);// ) assume (rst_n);
```

At sample 0 the witness had `rst_n=0, q=0`. Immediately before 5 ns the replay waveform had `rst_n=0, q=X` and the named wire was 1. Only the action failed. The two slashes in the name hide the action from `bare`. The apparent `);` lets `end_of` and `label_alone` accept the line. On 0.7.5 the wrapper returned 1 instead of 125, removed the label and the native replay tool confirmed `ap_order`. Both releases falsely confirmed the supplied trace through the wrapper. Renaming the wire to `ok` produced 125. Removing the action left no failure to confirm.

The opposite case needs only `wire \ok( = rst_n;` and `ap_order: assert property (@(posedge clk) \ok( );`. The genuine violation at the first edge was refused with 125. Direct 0.7.4 replay confirmed it. The extra opening parenthesis belongs to the name. An ordinary name or `\ok[0]` worked through the wrapper.

Recognise escaped identifiers as single tokens during the same scan as strings and comments, before interpreting their contents. Preserve line positions. A local test of this change to the scan rejected the action and accepted the plain property with either parenthesis in the name. Include both cases in the joined replay trials. The general statement in line 47 of the two release records needs this qualification.

### 7. D0 gap 1 rounds the time to nanoseconds

[gap_strobe_clock.sv](d0-trials/gap_strobe_clock.sv) line 9 detects a repeated first edge, a missing pulse, the other bit and a shift of 1 ns. With the harness timescale of 1 ns / 1 ps, `$time` rounded rises at 5,001 and 15,001 ps to 5 and 15. Moving both rises 1 ps earlier also passed. In a disposable copy, setting the time unit and precision of `strobe_rules` alone to 1 ps and comparing with `10000 * edges - 5000` kept the original case passing and caught both shifts.

### Checks on the corrections

- The 42 unit tests in [test_formal.py](../../tests/test_formal.py) passed. I ran the 13 [harness cases](../../tests/formal/run.py) serially with one checker job on each release. All gave the expected answers, including the original action and same-name cases. The saved diagnostics retained the original scope.
- Multiline parentheses, comments and one or two trailing covers without actions replayed correctly. A cover action, a following assumption, an action on the next line and a macro action were refused. I checked the recognition of all 109 assertion occurrences across 11 assembled targets and the requested labels in 20 separately patched copies. All were recognised. This was a source check. I did not repeat the 20 searches, the functional regression or full CI.
- On 0.7.5, `d0_gaps` and `dpi_arrays` passed and both failed on 0.7.4 as expected. Corrupting each of the three words or aliasing the two offsets failed. Each G1 example rejected `$stop`, `$finish` and an extra `xxxxxxxx` after the correct values. Repeating the first slice also failed.
- The coverage correction in line 17 of both records matches the earlier comparison. The [native issue](https://github.com/kurochan001/kirimasim-formal-native/issues/93) and the isolated kirimasim-unr result are correctly identified. Reproductions are under `work/review-kirim-693b1ce/`, especially `escaped`, `positive`, `safename`, `without` and `probes`.

## Third look on 2026-12-29

Codex · `8d122337ba893399c532e9209050c741b7970dd8` · I ran the checks in a copy of `7d0a20a`, which adds only documentation to that commit. The reproductions of points 6 and 7 now give the expected results.

- [replay_sim.py](../../scripts/replay_sim.py) lines 27–30 and 53–55 treat the escaped identifier as one token. The same joined fork example as in point 6 gave no confirmation of the action behind `\ok);//`. The genuine violation using `\ok(` was confirmed. I replayed the traces on both 0.7.4 and 0.7.5 and checked the saved diagnostics against the direct runs. Both releases also gave the expected answers for all 14 [harness trials](../../tests/formal/run.py), run one at a time with one checker job. All 42 tests of [test_formal.py](../../tests/test_formal.py) passed.
- [gap_strobe_clock.sv](d0-trials/gap_strobe_clock.sv) now measures in ps. On 0.7.5 `d0_gaps` passed with the original stimulus. Keeping the period constant and moving the rises by 1 ps made it fail at 4,999 and 14,999 ps in one copy and 5,001 and 15,001 ps in another.

Two limits outside the corrected parser remain in small examples. Neither caused a false confirmation in these trials.

- With `wire \assert.flag = rst_n;` and a plain concurrent assertion on that wire, the genuine first-edge failure remained unconfirmed on both releases. The wrapper preserved the intended scope. The pinned native tool `1cecfc1` counts the word `assert` in the raw line at lines 157–159 of `tools/replay.py`, including the occurrence inside this name. Keep such names out of the property line until that tool recognises them.
- With `wire \ok);// = rst_n;` and no action, the same failure was confirmed. The statement shown in `counterexample.txt` stops at `\ok);`. [joined.py](../../scripts/joined.py) still treats the slashes as a comment when it extracts the text. The fork witness also names the wire `ok)`, while the simulator waveform names it `ok);//`. Check the original line and both waveforms for such a report. The replay here used inputs alone.

The copies and logs are under `work/review-7d0a20a/`, including `positive_word` and `positive_slash`. I did not repeat full CI or the 20 formal searches.
