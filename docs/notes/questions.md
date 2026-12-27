# Questions for the maintainer

[日本語](questions.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · Q-01 to Q-10 were answered as recommended. A-01 to A-04 still await the maintainer's review.

The maintainer authorized Codex to record the recommended answer to each question during the absence on 2026-12-28, from 07:32 to 21:32 JST. Add new questions and the recommended answers here in both languages. The answers cover only the choices listed. The maintainer will read the documents and decide on completion separately.

## How to read the specification

These questions came up while the models of the PHY and of the DRAM were written ([record](d4-model.md)). None of the recommended answers changes the RTL. Q-01 to Q-03 add one sentence each to the specification, and Q-04 half a sentence.

| ID | Clause | Question | Recommended | The other way, and what it would change | Answer |
| --- | --- | --- | --- | --- | --- |
| Q-01 | 2.4 | The PHY sends commands and write data with the same delay. Does this delay also hold for `phy_reset_n` and `phy_cke`, which have no phases? | Yes. They change together with phase 0 of their cycle. The waits of section 5.3 are then equal at the PHY interface and at the pins | A delay of their own. The waits at the pins then differ from those at the interface, and software has to add the difference | Yes, with phase 0 |
| Q-02 | 9.1 | A reset of the block also resets the PHY. Do commands that are still on their way reach the pins? | No, they are dropped, and the pins have their reset values at once. The DRAM loses its content in any case | Up to 3 more slots reach the DRAM before its reset falls. A checker at the pins then has to allow for them | Drop pending commands at the reset edge |
| Q-03 | 9.3 | The PHY may return a line 1 cycle after its last data slot. With pins in between, it then has to use the outputs of the block before their cycle ends. May it? | Yes, from the middle of the cycle on. All these outputs come from registers in the RTL. In a real circuit this leaves them half a cycle | No. A delay of 1 cycle is then possible only for a PHY without pins, and the bench with pins starts at 2 | Yes, from mid-cycle |
| Q-04 | 5.3 | Software sends the mode registers "in this order". May it write one of them twice during the start? | Yes, when the waits hold. TDLLK counts from the last write to MR0 that resets the DLL. A register that is missing or comes too early stays an error | No. The checker then reports a second write, and a driver that repeats a step is wrong | Yes, with the waits. Count TDLLK from the last DLL reset by MR0 |

## Decisions

| ID | Question | Recommended | Reason | Answer |
| --- | --- | --- | --- | --- |
| Q-05 | The limits of section 7.2 were estimates, and the RTL [keeps all six](d2-rtl.md#performance). Make them tighter now? | Leave them | The specification needs no change, and the tests of D6 still show a design that has become slower | Keep all six limits |
| Q-06 | D2 has answered the risks R-03 (the limits are estimates) and R-07 (a formal checker does not take a block). Close them? | Leave them open until Codex has looked at the corrections of D2 | A correction of the RTL could change both answers | Keep both open until the second look at D2 |
| Q-07 | [Gap 2 of kirimasim](d0-trials.md#gaps), an argument of a property after `##`, has no issue yet. File it? | Not yet | Whether it is an error depends on clauses 16.8 and 16.10 of the standard, which nobody has read for this | Do not file yet |

## How the work goes on

| ID | Question | Recommended | What speaks against it | Answer |
| --- | --- | --- | --- | --- |
| Q-08 | The plan asks for a go of its own for D5. It has begun on the strength of the approval in advance, before D2 to D4 are accepted. Is that right? | Yes. D5 so far adds the environment, the driver and the scoreboard, and changes no RTL | A fault that the second look at D2 finds may cost a part of this work | Yes, D5 may proceed before acceptance of D2 to D4 |
| Q-09 | D4 needs two sessions that do not see the RTL. They are two agents, started by the session that wrote the RTL. Each works in a copy without the RTL and without the records of D2. D5 has an agent of its own as well. Do they count as separate sessions? | Yes, together with the review of Q-10 | The agent of the models reports that its start showed it `HANDOFF.md`, with the summary of D2 but no RTL. The same is likely for the other one. All of them are the same AI model as the author of the RTL, so they can share a misreading | Count the sessions as separate with the review in Q-10 |
| Q-10 | Who reviews D3 and D4? | Codex, as for D2. This session writes the request | Codex then has the second look at D2 and two more reviews to do | Codex reviews D3 and D4 |

## What waits for somebody to read it

No recommendation can stand in for these. Each row keeps the status `draft` until the maintainer has read it.

| ID | What | Where |
| --- | --- | --- |
| A-01 | The texts of the specification that `9a5051e` has changed, and those for the points 19 and 20 of the review of D2: the row "A request waits" and the last two sentences on TRFC | Sections 1.4 and 5.7 of the [specification](../dut/ddr_mc_spec.docx), and `git show 9a5051e` |
| A-02 | 19 requirements and 35 items | [Item table](../../vplan/ddr_mc_items.xlsx), status `draft` |
| A-03 | 19 rows of strategy, and the tasks T-02 to T-07, T-09 and T-12 | [Plan workbook](../../vplan/ddr_mc_plan.xlsx) |
| A-04 | Whether D2, D3 and D4 are done. For D2, Codex first looks at the corrections ([request](d2-review-request.md#the-second-look)) | Tasks T-08, T-10 and T-13 of the plan workbook |
