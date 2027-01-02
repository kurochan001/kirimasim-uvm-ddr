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

## When changing the pin

The steps are those of the [record of 0.7.5](kirimasim-0.7.5.md#when-changing-the-pin).
