# Questions for the maintainer

[日本語](questions.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · Q-01 to Q-38 were answered as recommended. A-01 to A-04 still await the maintainer's review.

The maintainer authorized Codex to record the recommended answer to each question during the absence on 2026-12-28, from 07:32 to 21:32 JST. Add new questions and the recommended answers here in both languages. The answers cover only the choices listed. The maintainer will read the documents and decide on completion separately.

## How to read the specification

These questions came up while the models of the PHY and of the DRAM were written ([record](d4-model.md)). None of the recommended answers changes the RTL. The specification has them now, in the sections 2.4, 5.3, 9.1 and 9.3, with the requirements RQ-PHY-13 and RQ-INIT-05 and changes of the items PHY-01 and INIT-04.

| ID | Clause | Question | Recommended | The other way, and what it would change | Answer |
| --- | --- | --- | --- | --- | --- |
| Q-01 | 2.4 | The PHY sends commands and write data with the same delay. Does this delay also hold for `phy_reset_n` and `phy_cke`, which have no phases? | Yes. They change together with phase 0 of their cycle. The waits of section 5.3 are then equal at the PHY interface and at the pins | A delay of their own. The waits at the pins then differ from those at the interface, and software has to add the difference | Yes, with phase 0 |
| Q-02 | 9.1 | A reset of the block also resets the PHY. Do commands that are still on their way reach the pins? | No, they are dropped, and the pins have their reset values at once. The DRAM loses its content in any case | Up to 3 more slots reach the DRAM before its reset falls. A checker at the pins then has to allow for them | Drop pending commands at the reset edge |
| Q-03 | 9.3 | The PHY may return a line 1 cycle after its last data slot. With pins in between, it then has to use the outputs of the block before their cycle ends. May it? | Yes, from the middle of the cycle on. All these outputs come from registers in the RTL. In a real circuit this leaves them half a cycle | No. A delay of 1 cycle is then possible only for a PHY without pins, and the bench with pins starts at 2 | Yes, from mid-cycle |
| Q-04 | 5.3 | Software sends the mode registers "in this order". May it write one of them twice during the start? | Yes, when the waits hold. TDLLK counts from the last write to MR0 that resets the DLL. A register that is missing or comes too early stays an error | No. The checker then reports a second write, and a driver that repeats a step is wrong | Yes, with the waits. Count TDLLK from the last DLL reset by MR0 |

### From the checker ddr_rules

These came up while the checker was written ([record](d4-rules.md#answers-to-the-questions)). None of the recommended answers changes the RTL. Q-11 and Q-13 change the checker, and the others keep its reading. The section 5.7 of the specification has the texts for Q-11 and Q-13 now, with RQ-LIM-18 in new words, the new RQ-LIM-19, and changes of the items LIM-03, LIM-04 and LIM-06.

For Q-13 and Q-17 I read the [public copy of Device Operations, Rev. 1.1](https://www.slideshare.net/slideshow/ddr4deviceoperationsrev11oct140pdf/252494558), document [2] in section 5.3. The manufacturer's PDF link in the [source list](d1-sources.md) returned HTTP 404. I could not verify the copy against the original PDF.

| ID | Clause | Question | Recommended | The other way, and what it would change | Answer |
| --- | --- | --- | --- | --- | --- |
| Q-11 | 5.7#23, 5.1#8 | A limit other than TRFC changes while the block is idle. Which value holds between a command from before and one from after the change? | The value at the time of the first of the two commands, as for TRFC. The RTL counts this way, and one rule then covers the whole table. | The new value. The checker does so now. The RTL would have to remember the time of each command, and not only what is left of its limit | For every limit, use the register value when the first command was sent, even if software changes it before the second command (5.7#23) |
| Q-12 | 5.7#9, 5.7#22 | Does a PRECHARGE of one bank that is closed already start TRP? | Yes. It is the safer reading, and the block never sends one. A PRECHARGE of all banks counts for the open ones alone, as 5.7#22 says | It counts for nothing. Only commands of software would show the difference | Yes for single-bank PRE. Count only open banks for PREA |
| Q-13 | 5.7#11 | The table has no distance from PRECHARGE to MRS or ZQCL. Is one missing? | Yes: TRP, from any bank. The block waits for it before it hands over control (5.1#8), but software that sends its own PRECHARGE finds no rule. Text: the row PRECHARGE to REFRESH also names MRS and ZQCL. | None is missing. The checker then stays silent about an MRS right after a PRECHARGE of software | Require TRP from any bank before MRS or ZQCL (5.7#11). In [2], section 1.4.1 requires all banks to be precharged and tRP to have elapsed before MRS during normal operation. Section 2.12.1 requires both conditions before ZQCL |
| Q-14 | 5.8#2 | When does the REFRESH for an interval stand at the PHY interface at the earliest? | In the cycle that begins with the edge that ends the interval. In the RTL it comes later | In the cycle before, since a unit may retire on this edge | The cycle starting at the interval end edge |
| Q-15 | 5.8#10 | From when on do the refresh limits of the device count? | From the first ACTIVATE after a reset of the DRAM. Nothing is stored before it | From the end of the start. A test that waits long before the enable would then have to refresh by software | From the first ACTIVATE after DRAM reset |
| Q-16 | 5.8#10 | At most 16 REFRESH in any 2 × tREFI: may the 17th come exactly 2 × tREFI after the first? | Yes. The window does not include its end | No. The difference is one DRAM clock | Yes, exclude the end of the window |
| Q-17 | 5.8#10 | How many refreshes sent ahead of time count for later ones? | 8, as a setting of the checker, and no number in the specification. The block never sends one ahead, only software can. | Another number, or none. It only matters for a test in which software refreshes ahead | Keep 8 as a checker setting only. Under [2], section 2.26, at 1× each advance REFRESH offsets one later refresh, up to eight. Further commands earn no extra credit |
| Q-18 | 5.8#10, 5.8#2 | The gap of less than 9 intervals is a few cycles stricter than a debt below 9. Do both hold? | Yes, each as it is written. The RTL sends a REFRESH at most 40 cycles after the debt has reached 8, so it keeps both | Only the debt. The checker would allow a slightly longer gap | Apply both limits independently |
| Q-19 | 5.6#6 | A row that had no READ or WRITE is closed for a REFRESH. May a READ to another bank come before this REFRESH? | No. The REFRESH is the next command, as the item CMD-03 says. The RTL does it this way | Yes. The exception of 5.6#6 would then be hard to check | No intervening command before REFRESH |
| Q-20 | 5.1#6 | When does the debt stop growing after a disable? | The checker keeps its bounds and accepts every moment until the block is idle. The pins do not show it. In the RTL the debt stops when no burst is outstanding and no request waits | An exact moment in the text, which only STATUS.REF_DEBT could show | Keep the bounds and allow the stop time up to idle |
| Q-21 | 5.3#2 | Does CK have to be stable up to the edge of CK that sees CKE at 1, or up to the change of CKE? | Up to the edge. The DRAM takes CKE at an edge of CK | Up to the change, which is less than one DRAM clock stricter. Software waits far longer in either case | Up to the CK edge that samples CKE high |
| Q-22 | 5.3#18 | May a later write to MR0 leave out the reset of the DLL? | Yes. The clause counts TDLLK from the last write that resets the DLL, so there may be writes that do not. All other bits have to be those of the table | No. A repeated write to MR0 then always starts TDLLK again | Yes. Keep the other bits as specified and count TDLLK from the last DLL reset |
| Q-23 | 5.3#18 | May software write a mode register after step 6, before or between the times when the block is enabled? | The document does not describe it, so the tests do not do it, and the checker stays silent | Allow it with its waits. TDLLK, the banks and a change of CL would then need rules of their own | Out of scope. Omit from tests and leave the checker silent |
| Q-24 | 5.3#17 | Does TDLLK hold for every command but MRS and ZQCL and for the enable, or for READ alone? | For all of them. Step 6 has TDLLK as the wait before step 7 | For READ alone. Software could then enable the block earlier | Apply to enable and all commands except MRS and ZQCL |

### Reset at a DRAM clock edge

| ID | Clause | Question | Recommended | The other way, and what it would change | Answer |
| --- | --- | --- | --- | --- | --- |
| Q-25 | 3#2, 9.1#2, Q-02 | A rising edge of CK for a slot coincides with the rising edge of clk that samples rst_n low. Does the DRAM accept the command that was on the pins just before that instant? | No. Reset takes effect at that instant. Count a command from before reset only if the DRAM sampled it strictly earlier. Drop the coincident slot and all slots still in flight | Count the coincident command before applying reset. This would allow one more command whenever the two edges coincide | Apply Q-02 to the coincident slot. Reset takes priority |

### From the bench of D5

These came up while the scoreboard was written ([record](d5-bench.md#questions-to-the-specification)). The RTL keeps every recommended answer already. The sections 5.6, 5.8, 5.9 and 5.10 of the specification have the texts for Q-27, Q-28, Q-30 and Q-31 now, with the new RQ-CMD-06 and a change of the item CMD-03.

| ID | Clause | Question | Recommended | The other way, and what it would change | Answer |
| --- | --- | --- | --- | --- | --- |
| Q-26 | 1.4#12, 5.1#9 | A request waits from the cycle of its handshake to the cycle of its command, both included. Is `STATUS.BUSY` 1 in these two cycles too? | At the latest from the cycle after the handshake on, since the block sees the handshake only at the end of its cycle. In the cycle of the command both values are right. No text | Also in the cycle of the handshake. `BUSY` would then depend on the inputs of the same cycle | As recommended for Q-26 |
| Q-27 | 5.8#2, 5.10#7 | A REFRESH retires its unit of debt "in its issue cycle or up to 3 cycles earlier", and a counter changes "at most 3 cycles before or after". Which cycle is meant, the one whose last edge changes the value, or the first one that shows the new value? | The first one that shows it. With the command in the cycle c this is c - 3 to c for the debt, and c - 3 to c + 3 for a counter. Text: one sentence in each clause | The cycle whose last edge changes the value. The new value may then be visible one cycle later. The scoreboard accepts both today, and would become stricter with the recommended answer | As recommended for Q-27 |
| Q-28 | 5.9#7 | "At most 2 cycles after the edge of the event." The events of `REF_LATE` and `IDLE` are changes of a value. From which edge do the 2 cycles count? | From the edge at which the debt or `BUSY` changes. The bit is 1 in the second cycle after this edge at the latest, so one cycle after the first one that shows the new value. This is the same rule as for a handshake. Text: one sentence | From the first cycle that shows the new value. This gives one cycle more, and the scoreboard takes it so today | As recommended for Q-28 |
| Q-29 | 5.2#3, 5.2#4 | A command with `WAIT` 0 stands in the first cycle, and software writes the next one as soon as `BUSY` is 0. May the second command stand within the 4 cycles of the first write? "The other slots of these cycles have no command." | Yes. The sentence says that one write causes one command. 5.2#4 allows the next one after `WAIT` + 1 cycles. No text | No. The block would have to hold `BUSY` at 1 for all 4 cycles, also with a short wait | As recommended for Q-29 |
| Q-30 | 5.6#3, 5.8#5 | All banks are closed for a REFRESH that is due, and a request comes before the REFRESH. May the block open a bank first? Q-19 says no for a row without a READ or WRITE. Does the same hold for a row that had one? | Yes, the same rule for both: after a PRECHARGE for a REFRESH, the REFRESH is the next command, apart from more PRECHARGE commands | The block may serve the request first, as 5.6#3 reads. The scoreboard would then have to know why a bank was closed | As recommended for Q-30 |
| Q-31 | 5.6#6 | Q-19 and Q-30 are rules that no sentence of the specification has. Should it get one? | Yes, one sentence after 5.6#6 with the rule of Q-30, and a requirement for it. The items stay as they are, since CMD-03 has the check | No. The rule then stands only in this document, and a checker is stricter than the specification | As recommended for Q-31 |

### After the review of D4

The checker and the models asked these when they had corrected what the [review of D4](review-d4.md) found. None of the recommended answers changes the RTL.

| ID | Clause | Question | Recommended | The other way, and what it would change | Answer |
| --- | --- | --- | --- | --- | --- |
| Q-32 | 5.8#7, 5.8#8 | A refresh becomes urgent at an edge. Does this edge begin the first cycle with the greater debt, or end it? | It begins it, as 5.8#11 says for the debt itself. The checker then drops the cycle that it allows on top. No text | It ends it. Each rule of an urgent refresh then holds one cycle later | As recommended for Q-32 |
| Q-33 | 5.8#8 | The block may retire a refresh up to 3 cycles before its REFRESH. Do the 40 cycles hold for the command at the PHY interface, or for the retirement? | For the command: "a REFRESH comes" names it. The checker then drops the 3 cycles that it allows on top. No text | For the retirement. The command may then come 43 cycles after the edge | As recommended for Q-33 |
| Q-34 | 5.6#3, 5.6#9 | The check of CMD-03 says that the REFRESH follows whenever the block closes all banks while a refresh is due. But 5.6 does not say that it closes all banks for a REFRESH alone. What has to hold? | What 5.6#9 says, and the item follows it: after a PRECHARGE of a row without a READ or WRITE, and after one while no request waits and the block is enabled, the REFRESH is the next command apart from more PRECHARGE commands. A PRECHARGE of all banks for waiting requests stays legal | The specification says that the block closes all banks at once only for a REFRESH and at the end of the work. The RTL does this, and the check of today could stay | As recommended for Q-34 |
| Q-35 | 2.4#4, 2.4#22 | An output has no meaning in a slot, for example the address without a command. Must it still be stable from the middle of the cycle on? | No. The model and the checker look only at what has a meaning there. No text | Yes, every output. The RTL keeps this too, since registers drive all of them | As recommended for Q-35 |
| Q-36 | 2.4#4 | An output changes exactly in the middle of the cycle. Is that in time? | No. The PHY may use the value from this moment on, so it has to stand before. A report of the model may depend on the order of the processes there, and its record says so. No text | Yes. The PHY then may not sample before the next moment after the middle | As recommended for Q-36 |
| Q-37 | 2.4#4 | An output changes in the second half and changes back within the same moment of the simulation. Is that a change? | No. Such a pulse has no width, and a circuit has none. No text | Yes. The checker then has to look at events and not at values | As recommended for Q-37 |
| Q-38 | 5.6#9, 5.8#1 | An idle block closes a row for a refresh that is not due yet, and `ENABLE` becomes 0 before it. The debt is 0, so no REFRESH ends the work. After the next enable a whole interval passes until a refresh is due. Does this REFRESH still have to be the next command? | Yes. 5.6#9 has no exception, and no text is added. A block that closes a row only for a refresh that is due never gets there: it retires the debt at the end of its work (5.1#7). `ddr_rules` keeps its report | No: the end of the work ends the duty of 5.6#9. The section then needs a sentence that says so, and the checker one more state | As recommended for Q-38 |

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

The maintainer reads the changed texts and rows for A-01 to A-03 and decides on each milestone in A-04 separately. The answers to the questions above do not grant these approvals. The lists below reflect the files at `313c902`.

| ID | What | Where |
| --- | --- | --- |
| A-01 | The 37 texts and table rows changed or added since the approval of `b02cb0d`, including the date and revision history. These include the changes in `9a5051e`, the definition of a waiting request from D2 points 19 and 20, and the answers to Q-01 to Q-04, Q-11, Q-13, Q-27, Q-28, Q-30 and Q-31 | [Specification](../dut/ddr_mc_spec.docx), version date and sections 1.4, 2.3–2.4, 4.2, 5.1–5.4, 5.6–5.10, 9.1–9.3 and 10.2. To locate the changes, use `git diff b02cb0d 313c902 -- vplan/spec.txt` |
| A-02 | 23 requirements, 36 items and 4 notes. The notes cover sections 5.4, 5.8, 5.9 and 5.10 | [Item table](../../vplan/ddr_mc_items.xlsx). Filter `requirements` and `plan` for `Status` set to `draft`. In `spec_notes`, `Reviewed by` is blank in rows 16 and 27–29 |
| A-03 | 19 strategy rows, criterion C-07 for LIM-08 and LIM-09, and the nine tasks T-02 to T-07, T-09, T-11 and T-12 | [Plan workbook](../../vplan/ddr_mc_plan.xlsx). Filter `strategy` and `criteria` for `Status` set to `draft`. In `schedule` the nine tasks are `done` with `Reviewed by` blank |
| A-04 | Decide separately whether D2, D3 and D4 meet the [acceptance criteria](../ddr/PLAN.md#what-each-step-has-to-show) | In `schedule` of the plan workbook, D2 is T-08, D3 is T-10 and D4 is T-13. All three milestones are `planned` |

As of 2026-12-28 the reviews of [D2](review-d2.md) and [D3](review-d3.md) have no open findings. The maintainer can decide on each now. D4 still needs corrections and a follow-up for the two model findings recorded in `07cfc33`. The corrections to the monitors and checker after the third look are on main through `313c902` and await review by Codex.
