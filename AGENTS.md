# AGENTS.md: rules for AI assistants working on kirimasim-uvm-ddr

[日本語](AGENTS.ja.md) · This English text is the main version; where the two differ, this text holds.

These rules hold for every AI assistant (Claude Code, Codex and others). [CLAUDE.md](CLAUDE.md) makes Claude Code read this file. Where a default of a tool differs from these rules, the rules hold.

## Read first

1. [HANDOFF.md](HANDOFF.md): where the work stands and what comes next.
2. [docs/ddr/PLAN.md](docs/ddr/PLAN.md): the plan of this project, with its steps D0 to D10. [docs/PLAN.md](docs/PLAN.md) is the plan of the template. Its principles (section 3) hold here too.

## The maintainer

- Reply to the maintainer in Japanese.
- A choice that the plan leaves to the maintainer is asked, with the choices and a recommended one. Do not decide it yourself.
- When the maintainer answers "おすすめで", go on with the recommendation you stated, then report. It approves the proposal it answers, and nothing else.
- Each step of the plan from D2 on begins with a go of its own. Stop at the end of a step, and report: what you ran and what it printed, what you did not run, and what is not confirmed with a way to check it.

## Who may see what

The RTL, the model of the DRAM and the checker `ddr_rules` are written from the specification by three sessions that do not see each other's work.

- A session that has read the source or the generated RTL of another memory controller does not write our RTL. The session of D0 and D1 has read such RTL.
- The files of `docs/notes/d0-trials/` are no base for the RTL, the models or the checker.
- What two sessions read differently is a question to the specification. Do not look into the other one's files to settle it.

## Who decides

- Scripts and tools decide whether something passed. People approve. An assistant does neither.
- Never judge your own draft. Another session or a person reviews it, with the [checklists](docs/ai/REVIEW.md).
- Fill in `Reviewed by`, `Answer` or an approval only when the maintainer has clearly said so. A row that changes after its approval needs a new one.

## Results

- Write what you did not check as not confirmed, with a way to check it. A result that is unsupported, undecided or timed out is not a pass.
- Never weaken a check to make it pass. Find the cause, or report it.

## Git

- Stage files by name. Never run `git add -A`, `git stash`, `git reset` or `git clean`, and never rewrite pushed history.
- Push only when the maintainer says so. Before a push, fetch and pull to see new commits, and run `python3 tools/local_ci.py` and report its summary.
- Do not push to other repositories, and do not post to their issues or pull requests, without the maintainer's go.
- One purpose in a commit. Messages in English, the first line at most 72 characters.
- Add the trailer `Assisted-by: <tool>:<model id>` with your own tool and model. Never add `Co-Authored-By`, even where your tool adds one by default, and no `Signed-off-by`.
- Add `Approved-by` or `Reviewed-by` only when the maintainer explicitly approved or read that content. Never infer it.
- The author email is a noreply address, never a personal one.

## Content

- Open-source tools only. Nothing about a workplace, a person or a real product.
- The numbers of the DRAM come from the public documents that section 5.3 of the specification names. Do not copy their text, tables or figures. Cite a standard by its clause, and only after somebody has read the clause.
- Do not read source code under the GPL or LGPL in any version. Do not copy files of other repositories, the text of IEEE standards, or the output of commercial tools.
- The Word files are the masters of the specification, and the Excel files those of the item table and the plan. After a change, run the commands that [HANDOFF.md](HANDOFF.md#after-a-change-of-a-word-or-excel-file) names, and commit the copies with it.
- Do not edit generated files. Change their source, and run the generator again. The first lines of a file say what made it.
- Do not commit the UVM library, downloaded archives, build outputs, waveforms or coverage of runs, or absolute paths of a machine.
- Before you add a dependency, stop and ask. Check its version and licence at the official source first.
- Documents are in English with a Japanese version in the same commit. Bold is not used.
- Each Python, SystemVerilog, Verilog, C and C++ file of this project starts with the two lines of `[licence]` in [project.toml](project.toml), in the comment syntax of the language.

## AI assistance and verification evidence

Follow the [AI policy](AI_POLICY.md). Record AI assistance with `Assisted-by: <tool>:<model and version>`. Do not credit AI as a co-author. Separate changes to existing test expectations from implementation.

### Use of commercial simulators and other commercial EDA tools

Commercial software licenses may restrict reverse engineering, use of a product to develop competing products, and publication of comparisons and evaluation results.

To avoid license violations, keep development independent and make verification reproducible, this project prohibits the following activities regardless of the license terms of any individual product.

- Running commercial simulators or other commercial electronic design automation (EDA) tools for the purpose of development, investigation, comparison, or verification within this project
- Comparing behavior, performance or results with those of these products
- Reverse engineering these products or investigating how they work internally
- Asking a third party to perform any of the above activities
- Using or posting output or diagnostics from these products

This prohibition also covers third-party results, anonymized excerpts and summaries. Sharing this material through file attachments or external links is also prohibited.

Base implementation and verification on published standards and specifications, minimal examples you create to reproduce the behavior, analytical solutions, independent reference models and [open-source tools approved by the project](docs/OPEN_SOURCE_TOOLS.md).

When reporting a problem, cite the relevant clause or specification section and provide your own minimal example.
