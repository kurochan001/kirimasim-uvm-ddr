# Approved open-source tools and uses for kirimasim-uvm-ddr

[日本語](OPEN_SOURCE_TOOLS.ja.md) · [README](../README.md) · [AI policy](../AI_POLICY.md)

Check the controller against the DDR and AXI requirements with an independent scoreboard. Record timing assumptions, the seed and the first failing check before assigning a fault to the DUT or the bench.

The table distinguishes minimum requirements (≥), pinned versions and examples of tested configurations. Use each tool only for the purpose shown.

| Tool | Approved use | Conditions and limits | Evidence |
| --- | --- | --- | --- |
| kirimasim, Accellera UVM | Exercise the DDR4 controller, DRAM and PHY models. | Run `dv.py doctor` to check pins. The manual records kirimasim 0.7.1 and UVM 2020.3.2 as a tested combination. | [User manual](manual/USER_MANUAL.md) |
| kirimasim-regress, openpyxl | Check the verification plan and report attempts. | Keep the plan revision, test name and seed together. A workbook check alone gives no DUT verdict. | [User manual](manual/USER_MANUAL.md) · [requirements.txt](../requirements.txt) |
| kirimasim-formal, kirimasim-formal-native, kirimasim-unr | Check the selected blocks and investigate missed coverage. | Record assumptions and bounds, replay witnesses and verify certificates where required. | [formal.yml](../.github/workflows/formal.yml) |
| Verilator 5.054 | Look for width warnings in the RTL. | The maintainer approved this use alone on 2027-01-02. Lint only, no simulation. It is no part of CI, and its other warnings decide nothing. | [Record of D6](notes/d6.md#width-warnings) |
| Python ≥ 3.12, unittest | Run local checks and validate test infrastructure. | Keep the list of completed and skipped checks with the report. | [local_ci.py](../tools/local_ci.py) |

## Other uses and source access

For an unlisted tool or a different use, [ask the maintainers](https://github.com/kurochan001/kirimasim-uvm-ddr/issues/new/choose) first. Include the name, version, purpose and proposed evidence. Prior use in CI does not qualify a result as an expected value.

Running a tool grants no permission to inspect or port its source. Keep GPL or LGPL source out of implementation sessions. Follow the [commercial EDA restrictions and approval process](../AI_POLICY.md).
