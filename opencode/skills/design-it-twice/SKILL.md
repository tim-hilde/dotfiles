---
name: design-it-twice
description: Use before presenting two or more implementation approaches, including fix options after a root-cause analysis, options in a question dialog, and brainstorming's "Lay out the approaches" step. Opus drafters each draft one approach under a different constraint, in parallel; you compare and recommend. Skip for small changes and when the user already picked the approach.
---

One round. No voting.

1. Write one brief to `$TMPDIR/opencode/design-it-twice-<slug>.md`: the problem in neutral terms (name no approach), the user's words verbatim (marked as theirs), what is already decided (drafters must not reopen it), the files to read by path (do not paste them), and the output contract below. Every drafter gets this same brief.
2. Pick the constraints, one drafter per constraint. If the calling skill supplies constraints, use those. Otherwise pick three:
   - two that pull toward opposite ends of the main tension in this problem (for example least new code vs. most robust),
   - one that bans the most obvious mechanism: "Do not use <X>. Find another way."
   A constraint is a goal, not a solution. If one design could satisfy two of them, sharpen one.
3. Dispatch all drafters in one turn: agent `general`, `model: anthropic/claude-opus-5-5`, prompt = brief path + its constraint + "Push your constraint as far as it goes. Do not edit or create files. Do not dispatch subagents." Output contract, unless the caller gives its own, in at most 60 lines:
   1. Approach in at most 5 lines
   2. Sketch: code, data shape, or flow
   3. Trade-offs
   4. Weakest point
4. Wait for all drafts. Do not relay them one by one. If two drafts share their core mechanism, merge them and say so. Compare against the user's goals, not in the order the drafts arrived. Drop the weak ones, recommend one with your reason, and propose a hybrid only where the parts fit together.
5. Present the comparison, not the raw drafts, as the approaches with your pick in brainstorming's "Lay out the approaches" message.

If the calling skill says how to compare or present the drafts, follow it instead of steps 4 and 5.
