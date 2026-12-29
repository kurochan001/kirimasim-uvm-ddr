# Checking kirimasim-formal-native 597689a

[日本語](native-597689a.ja.md) · The English version is authoritative.

On 2026-12-30 we tried [597689a](https://github.com/kurochan001/kirimasim-formal-native/commit/597689ae274bad1de8a22639be9708ec142f6403) on DDR revision `3f59f81`, on macOS arm64. The [lock file](../../tools.lock.json) gives the revisions. The RTL, models, checker and approved requirements did not change.

## Formal targets

The [block list](../strategy/blocks.toml) now asks both checkers for all eleven targets. The native checker accepts `ddr_mc_regs`, `mc_queue`, `mc_sched` and `mc_sched_reset`. It used to refuse them. All eleven targets passed the combined check. In the first run, only kirimasim-formal answered `u_dut.ap_sound` of `mc_sched_reset` within the limit. The native result for that assertion was inconclusive.

The first run of each target checks all assertions and covers at `formal` samples. Where `formal_covers` asks for a longer run, the second native run uses `--goals cover`. The script checks the list of omissions against the first run and requires the same covers and assumptions. The other checker still checks both kinds of goal at the larger depth. A failure it finds there still counts. With this change the two native runs together on `mc_sched` took 29 s in one run, compared with 215 s when both runs included assertions. The load differed. Neither time is a limit.

The native replay tool reads the version of kirimasim. It takes the messages of 0.7.5 as they are. [replay_sim.py](../../scripts/replay_sim.py) only checks the saved log for ambiguous lines. All 14 [harness cases](../../tests/formal/run.py) gave the expected result on 0.7.4 and 0.7.5. All 22 planted bugs with a formal target produced counterexamples confirmed on 0.7.5.

## Contracts from reset

The [experiment](../../tools/ddr_contracts.py) joins the fourteen files of `ddr_mc` in compilation order. It does not edit properties. It uses `--check-assumptions-below-top --goals assert`, with `--keep-assumption` for each of the seventeen initial conditions and, by default, two external contracts. Four initial conditions require reset. The others allow reset or a consistent initial state.

- `u_axi.am_wlast` requires the AXI manager to mark the last beat correctly.
- `u_axi.am_fill` requires an outstanding read when the PHY returns data.

With the [tools set up](../guide/formal-tools.md), run these commands with fresh output directories.

```sh
python3 scripts/dv.py formal --out work/targets
python3 scripts/mutate.py --formal --out work/bugs
python3 tests/formal/run.py --out work/harness
python3 tools/ddr_contracts.py --out work/contracts
python3 tools/ddr_contracts.py --out work/inputs --check-inputs --replay
```

At depth 5 all 285 assertions held under the two external contracts, including 96 converted assumptions and all seven scheduler contracts. The last command also checks the two external contracts. It exits with 1. The simulator reproduced the failures of `u_axi.am_fill` and `u_axi.u_sent.am_pop` at sample 1 and `u_axi.am_wlast` at sample 3.

This experiment is outside the sign-off targets. A check through five samples says nothing about later samples. With `--depth 8` and a 150 s total limit, one run under the two external contracts settled 231 assertions and left 54 undecided. The result depends on the load. No cover was checked in these whole-controller runs.
