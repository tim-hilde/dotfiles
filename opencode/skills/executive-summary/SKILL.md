---
name: executive-summary
description: Writes a short executive summary and one typeset HTML page that explain what an implementation did, so the user can judge the work without reading the code. Use when an implementation is done and before review-loop or other verification starts, or when the user asks what the agent did.
---

# Executive Summary

Before verification starts, explain the work so that the user can judge it without reading the code. The user reads it while `review-loop` runs and can still stop the approach. Do not wait for a reply: start `review-loop` right after. Skip this skill when the diff is trivial, or when you are a subagent working on one part of a larger task.

Write in the user's language, for a reader who did not follow the session. Describe the current state of the code, not your intent.

## Steps

1. Collect the facts: the original request, the diff against the base branch, and the decisions made in this session.
2. Build the HTML page with the `html-artifacts` skill. Save it as `$TMPDIR/opencode/executive-summary/<repo>-<branch>.html` (slashes in the branch name become `-`) and open it with `open <path>`.
3. Post the chat summary and the path of the page.
4. Start `review-loop`.

## Chat summary

At most 10 lines:

- Goal: one sentence.
- Approach and result: two or three sentences.
- What the user should check: decisions, risks, and open points, including what is not verified yet and the simplifications that `deslop` proposed but did not apply.

## HTML page

Sections, in this order:

1. **Summary**: the chat summary.
2. **Decisions**: each decision with the alternatives you rejected and why.
3. **Changes**: grouped by component. For each one, what changed and why, with only the diff excerpts that matter.
4. **Risks and open points**: what could break, what you assumed, what is not verified yet, and each simplification that `deslop` proposed but did not apply, with its recommendation.
5. **Callouts**: only the ones that apply: database migration, new or changed dependency, change to auth or permissions, breaking change to a public API or schema, irreversible or destructive operation.

Keep it short. The page replaces reading the diff; it does not repeat it.
