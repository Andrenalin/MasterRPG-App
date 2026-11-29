---
name: code-audit-rpg
description: Full MasterRPG code audit of Modules/ split by folders (at most 4 agents at a time), written to Docu/CODE_AUDIT_<next>.md, then every finding fixed section by section test-first (failing test, fix, run tests), with decisions and untestable items reported at the end
disable-model-invocation: true
---

This runs the `ios-code-audit` skill's method with MasterRPG's own rules. Where the two differ, this file wins: the report goes to `Docu/`, the split is by folder (not by concern), and the audit is followed by a test-first fix phase. Build and test commands, simulator choice and the visionOS test workaround are in the `build-verify` skill.

## Phase 1: audit (read-only)

1. **Number.** Find the highest `Docu/CODE_AUDIT_<n>.md` with a plain number (ignore named ones like `CODE_AUDIT_Map.md` and suffixes like `22a`). The new report is `Docu/CODE_AUDIT_<n+1>.md`. Check it doesn't exist yet.
2. **Baseline.** Note the `develop` commit and whether the tree is clean. Clean build iOS and record every Swift compiler warning in our code. Run the unit plan (`-testPlan MasterRPG`, iOS) and record passed/failed. Check the "Known failing tests" memory, so a known failure isn't blamed on the audit.
3. **Prior decisions.** Read §0 of the previous numbered audit and the audit-decision memories (`audit-decisions-*`, `simple-game-message-flow`, and the WON'T FIX items). Every agent gets them, and they are not reported again.
4. **Split by folder.** Cover every module under `Modules/` (`Tests/`, `Snapshots/`, `Sources/` and SPM packages are out of scope). Use the folder split from the previous numbered audit as the starting point (about 13 scopes: CoreRPG and GameRPG split into several folder groups, small modules grouped). Size each scope so one agent can read every file in it.
5. **Agents: at most 4 running at the same time.** Use `general-purpose` agents (Explore only reads excerpts, so it can't audit). Launch a wave of up to 4, and start the next scope only when one finishes. Each agent gets the same brief:
   - read every file in its scope fully; report only, change no file
   - the categories: bugs and logic errors, concurrency (the CLAUDE.md rules: `@MainActor @Observable`, `@concurrent` off the caller's actor, no GCD), data loss and CloudKit/Core Data rules, API modernity, security, performance, SwiftUI quality, dead code and duplication, twin drift (a fix in one sibling module missing in the others), and project conventions (`Id`/`Url` casing, module bundle localization, no hard-coded sizes)
   - each finding: title, severity (Critical/High/Medium/Low), `path:line`, what goes wrong in a concrete scenario, suggested fix, confidence (Verified/Likely/Unverified), and whether a unit test can show it
   - the prior decisions from step 3
   - no summaries without `path:line`
6. **Gap passes.** If an agent couldn't read its whole scope, run a gap pass for the unread files (still at most 4 agents at a time).
7. **Verify.** Re-open the cited lines of every Critical and High finding yourself. Demote or drop what the code doesn't show. Group findings by root cause.
8. **Write the report** in the format of the previous numbered audit: header (date, commit, scope, method with the agent/scope table, compiler and baseline-test results, prior audits, overall verdict, confidence note), `## 0. Fix status` (decisions line plus a table with every § as `OPEN`), executive summary, quick wins, then the numbered sections (Concurrency, API modernity, Bugs / logic errors, …) and the verification section. Write it in plain English with short sentences.

## Phase 2: fix, section by section

Work through the report in order, section by section and item by item. For each item:

1. **Failing test first.** Write a Swift Testing test in the affected module's test target (`Tests/<Module>Tests/`), in a suite named `CodeAudit<N><Topic>Tests` (e.g. `CodeAudit31ConcurrencyTests`). Run it and confirm it **fails for the reason the finding describes**. A test that passes before the fix proves nothing: rewrite it, or re-check the finding (it may be wrong; then mark it `NO CHANGE` with the reason).
2. **Fix** with targeted edits that follow CLAUDE.md. Run the test again and confirm it passes.
3. **Update §0** right away: `FIXED` plus one or two sentences on what changed and the test name (and module). Keeping §0 current is what lets the work resume after an interruption.
4. **Skip, don't guess**, when the item needs a user decision (behaviour or design choice, product question, a removed feature coming back) or can't be shown by a unit test (view-only wiring, device-only code, Network/RealityKit internals). Mark it `DECISION` or `UNTESTED` in §0 with the reason and move on. An untestable item that is a clear, safe fix may still be fixed: mark it `FIXED` and say why there is no test and how it was checked (e.g. the platform build).

**After each section:**
- Build every platform the section touched (all four when shared code changed).
- Run the full test targets of every module the section touched, and the unit plan (`-testPlan MasterRPG`) at the latest after the last section. visionOS-only suites follow the `build-verify` workaround.
- Fix any failure the fixes caused before starting the next section. Re-run a known flaky test once on its own before treating it as real.
- Run `git diff --stat` to check for duplicated content.
- Don't commit. "Ship it" (`ship-rpg`) commits later.

## Usage limits

If a rate or usage limit stops the work, wait for the reset and continue; don't stop and hand the work back. Before waiting, make sure §0 is current. When the reset time is known, schedule the resume (a one-shot `CronCreate` for just after the reset) with the prompt "continue /code-audit-rpg from Docu/CODE_AUDIT_<N>.md §0". When resuming, read §0 and continue with the first item that is still `OPEN`. An agent of phase 1 that was cut off gets its scope run again.

## Final report

When every item is done, end with:
- totals: FIXED / NO CHANGE / DECISION / UNTESTED / still OPEN
- **Decisions needed:** each `DECISION` item with its § number, the question, and 2-3 concrete options (recommended one first), so the user can answer in free text
- **Not testable:** each `UNTESTED` item with the reason and the manual steps to verify it in the simulator or on a device
- the test results per plan and target (passed / failed / known failures) and the builds that were run
- the report path
