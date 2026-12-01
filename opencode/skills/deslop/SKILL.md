---
name: deslop
description: Simplifies a finished implementation without changing its intended behavior, by removing speculative abstractions, needless defensive code, duplication, and comments that restate the code. Use when an implementation is done, before the executive-summary skill and review-loop, or when the user asks to simplify or clean up recent work.
---

# Deslop

Simplify the finished work without changing its intended behavior. Skip this skill when the diff is trivial.

## Scope

- Work on the code that the change added or touched, plus the nearby code needed to simplify it coherently. Do no unrelated cleanup.
- Before you edit, understand the relevant invariants, call sites, tests, and public API. Read large files in parts (see `# Large Files` in the global AGENTS.md).
- Aim for a direct, coherent, maintainable design, not the smallest diff.

## What to remove or simplify

- Abstractions that have no clear responsibility or do not reduce real complexity.
- Trivial helpers, wrappers, adapters, and pass-through layers that obscure the behavior: inline them.
- Duplicated logic: move shared behavior to the existing layer where it belongs.
- Speculative flexibility, configuration, extension points, and generic machinery without a current requirement.
- Defensive code inside trusted code. Validate at real trust boundaries; inside, rely on types and established invariants.
- Fallbacks for states that should be impossible. Fix the invariant or the type model instead.
- Excess state, boolean flags, branching, indirection, and special cases. Rework the representation when that is clearer.
- Loose types: make invalid states unrepresentable. Avoid `any`, needless casts or assertions, broad types, and optional fields for impossible states.
- Cleverness, premature abstraction, and framework-like infrastructure: prefer direct, readable code.
- Comments that restate the code. Keep comments that explain constraints, intent, or non-obvious decisions.

## Significant removals

A removal is significant when it removes or materially changes any of these:

- user-visible behavior or supported workflows;
- public APIs, persisted formats, protocol behavior, or backward compatibility;
- validation, authorization, security checks, recovery, retries, fallbacks, or error handling;
- an abstraction or extension point that looks deliberate or has several consumers;
- functionality covered by tests or documentation;
- code whose purpose or invariant is unclear.

Routine cleanup that keeps the behavior needs no approval, for example inlining a single-use trivial helper, removing a branch that the type model proves unreachable, or deleting duplication that this change added. If you are not sure whether a removal is significant, treat it as significant.

Never apply a significant removal on your own. Write it down as a proposal with:

1. what you propose to remove or change;
2. why it looks unnecessary or overly defensive;
3. what behavior, compatibility, extensibility, validation, or failure handling it could affect;
4. the simpler replacement, if any;
5. your recommendation.

If the user invoked this skill directly, present the proposals one at a time when their tradeoffs differ, and wait for approval of each. Otherwise, do not wait: hand the proposals to the `executive-summary` skill, which lists them for the user.

## Constraints

- Keep the intended behavior.
- Before you remove unused code, check whether it is a public API, an extension point, a generated entry point, or a compatibility surface kept on purpose.
- Do not replace clear code with a new abstraction only to cut lines.
- Do not weaken tests to allow a simplification. Change tests only when an approved behavior change or a cleaner equivalent structure requires it.
- After editing, run the tests that cover the change (see `# Tests` in the global AGENTS.md).

## Report

Review the final diff for avoidable complexity, duplication, indirection, defensive branches, and accidental behavior changes. Then report:

- what you simplified;
- which invariants the code now relies on;
- the significant removals that you proposed but did not apply;
- the tests that you ran and their results.

Passing tests and type checks are necessary, not sufficient. Leave the code easier to understand and change.

Adapted from `.pi/prompts/deslop.md` in https://github.com/earendil-works/pi (MIT License, Copyright (c) 2026 Earendil Inc.).
