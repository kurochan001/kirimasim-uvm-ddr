# A proposal for mixed-signal verification of DDR4

[日本語](ams-plan.ja.md) · This English text is the main version. Where the two differ, this text holds. | [Back to the project plan](PLAN.md#optional-mixed-signal-work-proposal)

Proposed on 2026-12-29. None of AMS0–AMS8 has started. The cases below describe the experiment and its predictions. There are no results yet.

With the same data and load, the receiver may see a 1 at DDR4-1600 and miss it at DDR4-2400. The first example follows one bit of an AXI4 write. Where did it change? Look at the voltage, the strobe, the report of the DRAM and the byte read back, in that order.

## Scope and order

Use the [models of D4](../notes/d4-model.md) and the [bench of D5](../notes/d5-bench.md). Ordinary runs stay digital. Only a run that selects AMS uses a circuit and a bridge. Characterising a physical PHY, qualifying the signal integrity of a board and claiming compliance with JEDEC or DFI are out of scope.

The first goal ends at AMS3. After each step, report the conditions, results, what remains unconfirmed and how to check it. Wait for the maintainer's go for the next step. Before adding a dependency, check the version and licence at the official source and obtain approval. The [current status](../../HANDOFF.md), the acceptance criteria of D0–D10, the specification, the item table and the plan workbook stay as they are.

| Step | Starting point and work | Evidence for the decision to proceed |
| --- | --- | --- |
| AMS0 | Run a small RC circuit with the version of kirimasim used for DDR. Then add UVM and the existing DPI-C driver | Check VPI in both directions, the recorded voltage, start-up through DPI-C and completion of the test. An ordinary run with the bridge removed still passes |
| AMS1 | After AMS0, observe a branch of DQ[0] during WRITE | The receiver agrees with the predictions below in each case. Every digital readback stays correct as the load changes |
| AMS2 | After AMS1, give the DRAM the receiver's value on DQ[0] only during WRITE | Distinguish good data, X, a known wrong bit and a masked byte. The other bits and the READ path stay unchanged |
| AMS3 | Examine the results of AMS2 from kirimasim-vscode | A terminal run and a VS Code task reproduce the verdict, address, bit and sampling time. The saved result opens the corresponding waveform |

## Where to sample

At the [top](../../tb/top/tb_ddr_mc.sv) the PHY and the DRAM share the same `pins` today. In AMS1 the receiver only observes. In AMS2 separate the sending and receiving ends and select the path through the A/D for a WRITE. Drive only one path at a time. Equal-strength drivers at 0 and 1 on the same net would create an X in the connection itself.

```mermaid
flowchart TD
    AXI["AXI4 write"] --> MC["ddr_mc and PHY"]
    MC --> TX["Sent DQ[0]"]
    TX -->|Ordinary run and AMS1| MEM["DRAM write input"]
    TX --> DAC["D/A in kirimasim-ams"]
    DAC --> RC["RC circuit in kirimaspice"]
    RC --> ADC["A/D decision 0, X or 1"]
    ADC -->|AMS1 and AMS2| OBS["Record at each DQS edge"]
    ADC -->|WRITE in AMS2| MEM
    MC -->|Lower DQS and DM| MEM
    MC -->|Lower DQS and DM| OBS
    MEM --> RD["Digital READ and AXI4 response"]
    RD --> SCB["UVM scoreboard"]
    AXI -->|Original expectation| SCB
```

- The [PHY](../../tb/ddr/ddr_phy.sv) changes DQ a quarter of a CK period before each WRITE strobe. Sample both transitions of the lower DQS pair, from `01` to `10` and from `10` to `01`. Exclude the preamble from Z, bus release and READ. Report a missing expected edge separately.
- Following the [bridge reference](https://github.com/kurochan001/kirimasim-ams/blob/main/docs/REFERENCE_MANUAL.md#L54-L103), put a one-bit drive, a writable four-state variable for the receiver and a `real` voltage probe directly inside one module. Give the D/A a Z outside WRITE. On READ, return digital data from the DRAM to the PHY.
- Derive the expectation from the data and strobes accepted on AXI4. Using the A/D result to update it would hide a wrong bit. Keep both instances of `ddr_rules` active, at the PHY interface and at the pins.

## First experiment and predictions

Write two 64-bit AXI4 beats at a 16-byte boundary, then read the same range. Enable all bytes. Numbering from zero, set byte 14 to `0x01` and all others to `0x00`. Under [section 2.4 of the specification](../../vplan/spec.txt), DQ[0] carries bit 0 of bytes 0, 2, …, 14 in order. Only the last falling edge of the BL8 burst should see a 1. It returns on bit 48 of the second AXI4 beat.

For this example use a step from 0 V to 1.2 V, a series resistance of 50 Ω and a capacitance C at the receiver. Set both D/A ramp times and both A/D propagation delays explicitly to zero. The receiver gives 0 at or below 0.48 V, 1 at or above 0.72 V and X in between. These values are teaching assumptions.

Starting at 0 V, the predicted voltage is $V(t)=1.2(1-\exp(-t/(RC)))$. The table uses the nominal time from the final DQ change to DQS. Voltages are rounded to three decimal places.

| Case | Rate | C | Time to sample | Prediction | Expected observation in AMS2 |
| --- | --- | --- | --- | --- | --- |
| Digital reference | Both | Disconnected | — | 1 | Byte 14 is `0x01` |
| Light load | 1600 MT/s | 2 pF | 312.5 ps | 1.147 V → 1 | Readback matches |
| Light load | 2400 MT/s | 2 pF | About 208.3 ps | 1.051 V → 1 | Readback matches |
| Intermediate load | 1600 MT/s | 5.6 pF | 312.5 ps | 0.807 V → 1 | Readback matches |
| Intermediate load | 2400 MT/s | 5.6 pF | About 208.3 ps | 0.630 V → X | `DRAM_DATA` at the end of the WRITE |
| Heavy load | 2400 MT/s | 10 pF | About 208.3 ps | 0.409 V → 0 | Byte 14 is `0x00`. The READ gives `SCB_DATA` |

For the RC cases in the table, initialise the load to 0 V and check that the first seven samples all give 0. Use the voltage $V_0$ just before the transition and the actual elapsed time $t$ to compare against $1.2+(V_0-1.2)\exp(-t/(RC))$. The proposed tolerance is 5 mV. Halve the time step and check the decision and error again. If a threshold crossing and a sample share a tick, examine time rounding and event order. Leave the case undecided until that is resolved.

## How to judge a fault

1. At each rate, keep the input and seed fixed. Compare the digital reference, observation in AMS1 and delivery to the DRAM in AMS2. Check the WRITE address, eight strobes, the mask and the other 15 bits. The AXI4 write response alone does not tell when the DRAM stored the line.
2. For X, check the full `DRAM_DATA` report of the [DRAM model](../../tb/ddr/ddr_dram.sv). Require an X on data, a known mask and valid strobes. A missing strobe gives the same identifier. Record any subsequent readback reports separately if execution reaches the read.
3. For a known 0, require a WRITE without an unknown-data report. The [scoreboard](../../tb/env/ddr_mc_scoreboard.svh) must report `SCB_DATA` on the second beat of the corresponding READ (`beat 1` in the log). Stopping before the comparison leaves detection unconfirmed.
4. For the mask control at light load, first store `0xA4` in byte 14 and `0x00` in byte 15. Then request `0x01` and `0x5A` respectively, clearing only `WSTRB[6]` of the second beat. Check that the last `dm_n[0]` is 0, that byte 14 still holds `0xA4` and that byte 15 changes to `0x5A`. Reading both also catches a missing WRITE. The value of the masked DQ does not matter.

Record the outcome of the original simulation and that of the fault injection test separately. Before the run, specify the expected reports, their counts, their targets, the time windows and the required end point. Have a script check them. Preserve all existing errors. Unrelated errors, timeouts, missing evidence or missing tools cannot earn a pass.

## Tracing the cause from VS Code

1. The proposed terminal command and VS Code task call the same DDR run procedure. kirimasim loads kirimasim-ams with `--vpi`. The circuit and scope come from `+ams_netlist` and `+ams_scope`. A circuit with bridge elements cannot run in the standalone kirimaspice program. For a separate schematic and circuit trial, drive the same RC section with a pulse source.
2. Record the received voltage with a [voltage probe](https://github.com/kurochan001/kirimasim-ams/blob/main/README.md#L86-L97). Give each run its own directory. Write `result.json` with `--result` and `waves.fst` with `--wave`. Use `--wave-digest=sha256` to check the association. Log the conditions and link the WRITE to the READ by address and byte position, with the DQS time and unit. On one FST time axis keep the sent DQ, received voltage, A/D decision, both DQS wires, mask and AXI4 readback.
3. In kirimasim-vscode use Open Results and then [Open Waveform in Surfer](https://github.com/kurochan001/kirimasim-vscode/blob/main/README.md#L324-L345) in Runs. From the mismatched read, go back to the final DQS edge of the corresponding WRITE and check the voltage and decision there. Start on local macOS or Linux with Surfer installed.
4. Launching a mixed-signal run directly from the extension is a [future item of S6](https://github.com/kurochan001/kirimasim-vscode/blob/main/docs/spice.md#L348). Record what existing features reproduce and what is missing in AMS3. Use that record for a separate proposal for a dedicated command and navigation to the first failure.

## Run time and reproduction

The bridge uses one fixed-step `.tran` per run. At 1 ps the 200 µs and 500 µs start-up waits alone take 700 million steps. Even the two shortened 1 µs waits that D5 uses by default take 2 million. This exceeds the default of 100,000 in the [bridge reference](https://github.com/kurochan001/kirimasim-ams/blob/main/docs/REFERENCE_MANUAL.md#L54-L61). In AMS0 check the step limit `ITL5` in the chosen version, the stop time and any extra subdivisions. Measure elapsed time and waveform size. A run that hits the limit or a short circuit-only trial gives no evidence of DDR readback.

Start with one DQ line, one WRITE and one READ, separate from the ordinary regression. Add a preliminary WRITE for the mask control only. Keep the versions and commits, test, seed, rate, circuit, initial values, thresholds, delays, step, HDL time precision, wait settings, arguments and reason for termination for each run. Keep waveforms and run outputs out of Git. Consider running only a selected interval once the circuit state at its start can be reproduced.

## Candidates from AMS4 on

| Step | Question | How to check |
| --- | --- | --- |
| AMS4 | Bidirectional DQ, DQS skew and the change between READ and WRITE | On READ the PHY samples a quarter of a CK period after DQS. Trace drive and release in both directions to distinguish contention from delay |
| AMS5 | Constrained random tests and functional coverage | Cross rate with load, direction with skew and data pattern with receiver decision. Record missing combinations and seeds for replay |
| AMS6 | Output resistance, simple termination, VREF, VDDQ and coupling to a neighbouring DQ | Check model availability, then change one condition at a time and measure the difference from the reference |
| AMS7 | Eye diagram, sampling sweep and variation | Overlay waveforms on a common bit interval. Show the time and voltage ranges that give correct reads. Decide separately on use for training |
| AMS8 | Failure analysis with kirima-db and AI | Link the run, address, byte and DQS time to find the first discrepancy. Keep suggested causes separate from the script verdict |

## Open checks and when to decide

- At the time of this proposal the DDR project uses kirimasim 0.7.4 and the [AMS comparison](https://github.com/kurochan001/kirimasim-ams/blob/main/README.md) uses 0.5.0. Repeat the comparison on the DDR version in use at the time. Check VPI with DPI-C and read back four-state and `real` signals from the FST.
- The voltage probe updates at committed points. Compare the sample time with the last probe update so that a stale value cannot stand for the voltage at the edge. Decide in AMS0 how to align the times and what tolerance to use.
- Decide which cases to schedule after measuring AMS0–AMS3. Keep their run times and coverage separate from D6.
