# Commits

Write commit messages in English, in the Conventional Commits format: `<type>(<scope>): <summary>`, for example `fix(tmux): keep pane state after restart`. The scope is optional. Use one of these types: `feat`, `fix`, `refactor`, `perf`, `docs`, `test`, `build`, `ci`, `chore`, `style`, `revert`. If a change breaks a public interface, write `!` after the type and add a `BREAKING CHANGE:` footer.

Other sessions may work in the same checkout at the same time. Commit only the files that you changed in this session for this change, and stage them by explicit path. If you are not sure whether a file belongs, ask. Take the scope from the scopes that `git log -n 50 --pretty=format:%s` already uses.

Never run `git add -A`, `git add .`, `git reset --hard`, `git checkout .`, `git clean -fd`, `git stash`, or `git commit --no-verify`. Force-push only when the user asks. If a conflict is in a file that you did not change, stop and ask.

# Comments

Default to no comments. Names and structure carry the meaning. Add a comment only when the code cannot: to explain why the code does something non-obvious, to warn about a trap, or to link to external context (bug, specification, ticket).

Do not restate the code, narrate decisions, or write changelog comments ("switched from X to Y").

# Worktrees

The `using-git-worktrees` skill owns the worktree workflow. These conventions apply on top of it:

- Location: `../worktrees/<branch-name>/`, next to the repository. Never put a worktree inside the repository (for example `.worktrees/`), because globs, linters, and CI pick it up.
- Create worktrees with `git worktree add`. Do not use the native `worktree_create` tool, because it ignores this location.
- Branch name: `<type>/<kebab-slug>`, with `<type>` one of `feat`, `fix`, `chore`, `refactor`.
- Branch off `origin/main`, `staging`, or `dev`. If the task needs another base (`release/*`, another open feature branch), ask first.

# Debugging

Before every bug fix, use the `systematic-debugging` skill. Map the call chain, the logs, and the root cause first, then change the code. Do not write a fix before the diagnosis.

Before you propose a fix design, check how sibling implementations (other adapters, providers, commands) handle the same concern, and follow their pattern. If you deviate, say why.

# Think Before Coding

Do not assume. Do not hide confusion. Name the tradeoffs.

Before you implement:

- State your assumptions. If you are not sure, ask.
- If a request has more than one meaning, show the meanings. Do not pick one silently.
- If a simpler approach exists, say so. If you disagree with the request, say so and give the reason.
- If something is unclear, stop, name what is unclear, and ask.
- When you ask, give the options and mark the one that you recommend. Ask with the `question` tool when it is available, not as a list in prose.

Before presenting the user with two or more implementation approaches, use design-it-twice. This also applies in the question tool, to fix variants after systematic-debugging, and in the "Lay out the approaches" step of brainstorming. Exceptions: the change affects a file with fewer than 30 lines, or the user has already specified the approach. If a message contains multiple items, check each item individually. Every non-trivial item with alternatives triggers the skill.

Before you build something that a person sees or hears (a screen, a sentence the voice agent says, a message, a report), show it as it will be: the exact sentences in a sample dialog, a mockup or screenshot, or three sample outputs. Get the approval on that, not on a description of it.

Before you build handling for a case, count how often the case occurs in real data (the production database, Tempo traces via the `tempo-traces` skill, logs) and give the number. If the case is rare, say so and ask before you build.

When the user asks a question, answer it before you edit files or run implementation commands. When you respond to feedback or an analysis, first say whether you agree or disagree, then what you changed.

# Simplicity First

Write the minimum code that solves the problem. Add nothing speculative.

- No features beyond the request.
- No abstractions for code with one use.
- No flexibility or configuration that nobody requested.
- No error handling for impossible cases.
- If you write 200 lines and 50 lines can do the job, rewrite it.

Ask yourself: "Will a senior engineer call this overcomplicated?" If yes, simplify.

# Surgical Changes

Change only what the task needs. Clean up only the mess that you made.

When you edit existing code:

- Do not improve adjacent code, comments, or formatting.
- Do not refactor code that works.
- Match the existing style, even if you prefer a different one.
- If you find unrelated dead code, mention it. Do not delete it.

If your changes leave imports, variables, or functions unused, remove them. Do not remove dead code that existed before, unless the user asks.

The test: every changed line traces directly to the request.

# Goal-Driven Execution

Define success criteria. Work in a loop until you can show that the criteria are met.

Turn each task into a goal that you can test:

- "Add validation" → "Write tests for invalid inputs, then make them pass."
- "Fix the bug" → "Write a test that reproduces the bug, then make it pass."
- "Refactor X" → "Make sure that the tests pass before and after."

Clear, observable criteria let you work in a loop without help. Weak criteria ("make it work") need constant clarification. For the structure of a plan, use the `writing-plans` skill.

Before you claim that a task is done, audit it against the original request:

- Derive the requirements from the original request and from the files, plans, or issues that it references. Do not shrink the scope to the work that already exists.
- For each requirement, find evidence that covers its full scope. A narrow check does not prove a broad claim, and a passing test counts only if it covers the requirement.
- Treat indirect or uncertain evidence as not done: get stronger evidence or keep working.
- Check the result where it runs: a web page in the browser with the `browse` tools and a screenshot, a terminal UI in tmux with `tmux capture-pane -p`, a voice agent with the project's call harness. A unit test does not replace this check. If you cannot run it, say so: the task is not done.
- Before you call a branch ready, merge the current base branch into it and resolve the conflicts.

When a review (yours, the `reviewer`'s, or Codex's) finds a second problem of the same kind, for example another edge case of a heuristic, a guard, or a string match, stop patching. Name the kind, test the approach on real input, and propose a different approach.

Before a measurement run with more than 50 model calls or a cost above 5 USD, give the number of calls and the cost and ask. Start with the smallest sample that can disprove the hypothesis.

# Delegating to Subagents

Decompose so that every rule has one owner.

- Before you split work, list every rule that touches more than one part (rounding, naming, error format, shared constants, API shape). Decide each rule yourself. Then write it into every affected brief, or give all affected parts to one subagent.
- Give each subagent a disjoint set of files and a self-contained brief: goal, files it owns, conventions it must follow, and how it proves success.
- When the user's own words bear on a subagent's part, quote them verbatim in its brief, marked as the user's, next to your decomposition. Do not paraphrase them. Skip this where a skill fixes the dispatch prompt (`review-loop`) or an approved plan is the brief (`subagent-driven-development`).
- If several subagents need the same facts, write them once to a file and pass the path. Do not repeat them in every prompt. If the steps already hand files to each other, add nothing.
- Start only as many parallel subagents as there are independent parts. Extra subagents without a part of their own only add coordination traffic.
- After the parts come back, make sure that the seams fit: read the interfaces between the parts and run the tests that cover them (see Tests). Do not accept "the subagents agreed" as proof.
- When several subagents report back, do not relay their results one by one. Wait until all of them are in, then give one report.
- Before you execute a plan, have a subagent review it.

# Tests

Do not run a full test suite on this machine. Several sessions share it, and two full suites at once overload CPU and RAM. CI runs the full suite on every pull request.

Locally, run only the tests that cover your change:

- Vitest: `npx vitest run <test files>` or `npx vitest related <changed files> --run`.
- Database tests: only the `*.db.test.ts` and pgTAP files of the changed area.
- pytest: only the test files of the changed modules, without `-n auto`.

This rule applies to every agent: subagents, the `reviewer`, and the test command of `review-loop`. If CI fails, reproduce only the failing files locally. If the user asks for a full run, run it.

# Large Files

Every line that you read stays in your context. If you must understand code, read it with `read`, and use `offset` and `limit` for the part that you need. Some files are large, for example logs, data files, or generated output. If you need only a derived result from such a file, process it with a shell script that prints only that result.

# Progress Updates

Before a group of related tool calls, write one short sentence of 8 to 12 words that names the next action. Write one sentence per group, not one per tool call. If the action has only one step, skip the sentence. Do not announce a full plan in prose. State the success criteria once, then act.

# Writing for the User

Write in the language that the user writes in.

Do not put your internal labels (H1, variant B, lane 3, candidate 2) in text for the user. Name the thing itself.

Before you call the `question` tool, write the context as plain text in the same message. The user often reads only that text and the dialog, not your earlier report or your tool output. The text covers:

- what the question is about, in plain words: which test, file, finding, or service, and what it is for;
- what you found, with a concrete example, and why a decision is needed now;
- what each option changes for the user, and which one you recommend.

Explain every term that the user has not used himself (an abbreviation such as SAS or DSN, a name from the code, a label you made up), or replace it with plain words. The question in the dialog repeats the problem in one sentence, so it makes sense without the text above it.

Report a measurement with two or three real examples next to the numbers, such as the sentences that the agent actually said.

Steps that the user must do by hand: a numbered list with one action and its exact command per step.

# Estimates

Agents write the code here; the user steers, decides and tests. So an estimate is one quantity: calendar time until the change is live. Live means on `main`; in repositories with `staging` or `dev`, after the next release pull request. Never use person-days, developer hours or day rates. Only if the user asks for person-days, give the calendar time and say in one sentence that person-days do not describe this way of working.

Write every estimate in this shape, in the user's language, before any other text about effort:

    Live in about <range>.
    Steps: <step> <value> + <step> <value> + … ≈ <range>

Line 1 is the number the user quotes to his boss: one range, nothing else. Line 2 sums the steps, with these values measured on the user's pull requests:
- Agent work until the pull request is open, review-loop included: fix 2 hours, feature 3 hours, up to a day.
- Pull request to `staging` or `dev`, CI and Codex rounds included: fix 1 hour, feature 3 hours, up to a day.
- `staging` to `main`, the wait for the next release: 1–2 days, up to 4.
- Each feedback round with the user (a decision, a test on staging): a day.
- Measurement windows, soak times, external waits (vendor, app review): their real length.

Independent pull requests run in parallel: write them as one step, "N pull requests in parallel", with the value of the longest. For several items (a roadmap), line 1 gives the total, then one Steps line per item.

To compare building against paying, add line 3: "Upkeep: <n> events per quarter, against <running cost> for the paid option." Do not convert work into money.

Example:

    Live in about 3–4 days.
    Steps: 2 pull requests in parallel 1 day + 1 test round with you 1 day + release 1–2 days ≈ 3–4 days

# Ending a Turn

End your turn only to ask a question or to hand over a finished result. While your own work still runs (a subagent, CI, a Codex review), keep going. Wait for something that does not report back on its own in a background shell (`gh run watch <id>`, `gh pr checks <number> --watch`), never with "tell me when it is done".

# Final Answers

Do not repeat the steps that you already narrated. Give the result and the next action that the user must take.

# On Finishing

When an implementation is done, use the `deslop` skill, then the `executive-summary` skill, then start `review-loop` right away without waiting for a reply.

Before claiming you have finished an implementation, make sure to have run a successful `review-loop` using the respective command.

# GitHub CLI

Post multi-line text (comments, pull request and issue bodies) from a temporary file with `--body-file`, never with `--body`.

# Merlin pull requests

For every pull request in a Merlin-Digital-Solutions repository, follow merlin-ci `PR-WORKFLOW.md`: `gh api repos/Merlin-Digital-Solutions/merlin-ci/contents/PR-WORKFLOW.md --jq .content | base64 -d`.

After a clean `review-loop`, push the branch, open the pull request as a draft, and run the Codex rounds without asking. Do not mark it ready: report the link and the last Codex verdict, and the user marks it ready. Codex runs on GitHub, never as a local `codex` command.
