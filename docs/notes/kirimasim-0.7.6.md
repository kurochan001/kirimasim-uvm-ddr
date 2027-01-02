# Checking kirimasim 0.7.6

[日本語](kirimasim-0.7.6.ja.md) · This English text is the main version; where the two differ, this text holds.

Run on 2027-01-02 with kirimasim 0.7.6, UVM 2020.3.2 and kirimasim-regress ee3f6af.

On 2027-01-02 this project moved from 0.7.5 to [0.7.6](https://github.com/kurochan001/kirimasim/releases/tag/v0.7.6), in D6, after the parts of all sessions had been joined and before the review of the coverage. The maintainer approved the move on the same day. The release binary and the source of the coverage merger come from commit `52ed108f77e2`. The complete hashes are in [tools.lock.json](../../tools.lock.json). The [check of 0.7.5](kirimasim-0.7.5.md) is the one before.

## What changed

| Area | What to know |
| --- | --- |
| Tool gaps | G3 and G25 are gone: arrays of queues of unpacked structures, and random variables and `default` bins of more than 64 bits. The simulation `gaps` checks the results of their examples now ([tool gaps](tool-gaps.md)) |
| `include` | The working directory comes first now, then the directories of the command line, then that of the including file |
| `modport` | An imported method of another module needs its full prototype |
| Covergroups | A constant of the instance that a bin uses has to have its value before the covergroup is made |
| Result file | `error_places` lists up to 100 places with the first message, the time and the number of reports |

## Results on macOS arm64

A Mac with 18 processors and Python 3.12, on `bd7ed0e`. Other programs ran at the same time, so the times say nothing about the speed of the versions.

| Check | Result |
| --- | --- |
| Release files | The SHA-256 sums in the lock file are those that the release publishes, for Linux x86-64 and macOS arm64. Only the macOS files have run here |
| `dv.py vplan check` | Both workbooks have no error and no warning. Only the version of the simulator changed in the plan workbook |
| `tests/sims/run.py` | All simulations pass. With 0.7.5 `gaps` fails, as it has to |
| The repaired constructs | The two examples check their results now. Eight variants that are wrong on purpose did not pass: seven ended with an error of the example, and the compiler refused one |
| [M0 trials](m0-probes.md) and [D0 trials](d0-trials.md) | All pass |
| Functional regression | 104 items pass and none fails, with 250 simulations and 19 rows of `evidence.py`. The RTL, the bench, the tests and the seeds were those of the [regression with 0.7.5](d6.md#the-regression-after-the-join) |
| Comparison with 0.7.5, run by run | All 250 logs are the same, but for the version in their first line, and for times and paths. Each bin, each cover and each point of the code has the same count in every run |
| Planted bugs in the simulations | All 285 are found, with `tools/local_ci.py --only mutants` in three parts at the same time. Each part took 26 minutes |
| Formal targets | The 11 targets hold on both checkers, and each planted bug for them breaks its property |
| kirimasim-unr | It answers about the [three covers](d6-unreached.md#the-covers) that the regression had missed, and replays two of them with 0.7.6 |

After these runs the test of ACC-01 got a third part and one planted bug more. Both have run with 0.7.6 alone.

## Not confirmed

| What | How to check it |
| --- | --- |
| 0.7.6 on Linux x86-64 | The run of CI for the commit that brings the move to `main` |
| The whole functional regression on Linux | The nightly regression |

## When changing the pin

The steps are those of the [record of 0.7.5](kirimasim-0.7.5.md#when-changing-the-pin).
