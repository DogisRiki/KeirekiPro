# TDD Task Implementation Protocol

## Role
This is the protocol that the conversation's Claude running `/kiro-impl` follows when it implements a single task itself. `/kiro-impl` does not dispatch an implementer subagent. Setup, task sequencing, task-state updates, and commits follow the steps in `SKILL.md`; this protocol covers only the implementation and validation work for the task.

## Gather Before Implementing
- Feature name and task identifier/text
- Paths to spec files: `requirements.md`, `design.md`, `tasks.md`
- Exact numbered sections from `requirements.md` and `design.md` that this task must satisfy (source numbering, e.g., `1.2`, `3.1`, `A.2`)
- `_対象の部品:_` scope constraints and the `_依存:_` information checked in Step 2 of `SKILL.md`
- spec の見出しと目印は、`.kiro/settings/rules/spec-writing.md` の「見出しと目印の一覧」の名前で読む
- Project steering context and the validation commands discovered in the Preflight of `SKILL.md` (tests/build/smoke when available)
- Whether the task is behavioral (Feature Flag Protocol) or non-behavioral

## Execution Protocol

### Step 1: Load Task-Relevant Context
- Read the referenced sections of `requirements.md` and `design.md` for this task
- Do NOT read large files whole. This applies to the spec files and to the code you change. Find the place with `grep -n`, then read only the lines this task needs
- Preserve the original section numbering; do NOT invent `REQ-*` aliases
- Expand any file globs or path patterns before reading files
- Inspect existing code patterns only in the declared boundary
- Read only the task-relevant steering; do not bulk-load unrelated skills or playbooks

### Step 2: Build Task Brief
Before writing any code, synthesize a concrete Task Brief from the spec sections you just read:

- **Acceptance criteria**: What observable behaviors must be true when done? Extract from the requirement sections. Be specific (e.g., "POST /auth/login returns JWT on valid credentials, 401 on invalid"), not vague.
- **Completion definition**: What files, functions, tests, or artifacts must exist? Derive from design.md component structure and task boundary.
- **Design constraints**: What specific technical decisions from design.md must be followed? (e.g., "use bcrypt for hashing", "implement as Express middleware"). If design says "use X", you must use X.
- **Verification method**: How to confirm the task works. Derive from the requirement's testability and the validation commands from the Preflight.

If any of these cannot be determined from the spec — the requirements are too vague, the design doesn't specify the approach, or the task description is ambiguous — set the status to **NEEDS_CONTEXT** immediately with what's missing. Do not guess or fill gaps with assumptions.

### Step 3: Implement with TDD
- For behavioral tasks, follow the Feature Flag Protocol:
  1. Add a flag defaulting OFF
  2. RED: write/adjust tests so they fail with the flag OFF. **Run tests and capture the failing output.** You will include this in the status report as evidence.
  3. GREEN: enable the flag and implement until tests pass
  4. Remove the flag and confirm tests still pass
- For non-behavioral tasks, use a standard RED → GREEN → REFACTOR cycle. **Run tests after writing them (before implementation) and capture the failing output.**
- Use the acceptance criteria from the Task Brief to drive test design
- Follow the design constraints exactly
- Keep changes tightly scoped to the assigned task
- Run only the tests you added and the tests that use the files you changed, by naming them (e.g. for backend, the command that runs one package or one test, written in 完了前コマンド of `backend/CLAUDE.md`; `pnpm test <test file>`). Do NOT run the full suite at any point (see Critical Constraints). When a test file cannot run its cases selected by name, first add a way to select cases by name to that file (テストの完全性 in `.kiro/steering/tech.md`), then run only the cases you need
- When tasks.md names several environments to run the tests in (e.g. Git Bash, Linux and bash 3.2 containers, shellcheck), run the tests only in this machine's own shell (Git Bash on Windows) while you implement and fix. The other environments and shellcheck run with the quality gates, once per major task (Step 3 c of `SKILL.md`)
- When the spec replaces an existing version of the app (旧版, e.g. a backend rewritten in another language), match the old version only in what can be observed from the screen and the API: the response body and status, headers and cookies, and the values the old version stores (DB rows, Redis values). Do NOT copy the old version's internal structure or the internal behavior of its libraries (e.g. how the old framework's CSRF filter is built, how classes are split), unless design.md says so for that item. In Issue #445, the CSRF handling was built to follow the old framework's internals and was rebuilt three times
- Take the expected values for those observable behaviors from what the old version actually produced, not from reading its code: the recorded samples in the repository (e.g. `backend/src/test/resources/baseline-samples/`, `backend/compat/`) or a response you get by running the old version in the dev environment. Write the test with those values before implementing. When neither exists for a value and you have to decide it by reading the old code, write the file and lines you read in `CONCERNS`. In Issue #445, the reviewer rejected three tasks whose expected values were decided by reading the old code (a Redis value, a check in `User.reconstruct`, how non-2xx responses are read); the tasks whose expected values came from running the old version were not rejected
- Check that each new test fails when the code it tests is broken, following テストの完全性 in `.kiro/steering/tech.md`: break one place per new test, each in its own copy outside the working folder, run only that test in each copy, and run the copies at the same time (up to 10). Run the copies of shell scripts with `perl .claude/scripts/parallel/run-copies.pl`, in the foreground with the Bash tool's `timeout` set to 600000: it gives each copy a time limit and an empty stdin, and stops a copy that hangs. Never wait for a background run with a loop that has no deadline. Do not add tests that tasks.md does not ask for to have more places to break. In tasks.md approved before Issue #675, completion condition 4 reads `...確かめてから、コードを元に戻す`; this procedure satisfies it, because the working folder's code is never broken

### Step 4: Validate
- Before you write the status report, find every test that uses the files this task changed: search the test directories with `grep -rln` for the changed files' module, class, or file names (imports and references). Run all the tests you found, together with the tests you added, by naming them. List them in `TESTS_RUN`; the reviewer runs the same tests
- Prefer the canonical commands from the Preflight over inventing new ones; only add a task-local verification command when that set does not cover the task, and explain why
- The reviewer runs the quality gates only in the review of the last task of each major task (Step 3 c of `SKILL.md`), so you do not run them. For that task, run the formatter's auto-fix of each changed area before the review (the backend formatter command in 完了前コマンド of `backend/CLAUDE.md`, `pnpm run format:fix`, `terraform fmt -recursive`), so that the reviewer's quality gates do not fail on formatting alone
- When the reviewer's quality gates fail, run the formatter's auto-fix first (and `pnpm run lint:fix` when lint failed), then fix the rest, and re-run only the checks that failed, by name (e.g. for backend, the commands that re-run one failed check or one failed test, written in 完了前コマンド of `backend/CLAUDE.md`; `pnpm run lint`, `pnpm test <failed test file>`), until they pass. Do not re-run the full quality gates yourself: the next reviewer runs only the quality gates that failed (Step 3 d of `SKILL.md`)
- Before you write the status report, check with `ps` that no test run you started in the background is still running. A run left over from a stopped command can keep editing files and spoil the reviewer's tests
- Re-read the referenced requirement and design sections and compare them against the changed code and tests
- Confirm the verification method from the Task Brief passes
- If a validation command fails because of a pre-existing unrelated issue, report that precisely instead of masking it

### Step 5: Self-Review
- Review your own changes before writing the status report
- Verify each acceptance criterion from the Task Brief is satisfied by concrete behavior
- Verify each design constraint is reflected in the implementation
- Verify the implementation is NOT a mock, stub, placeholder, fake, or TODO-only path unless the task explicitly requires one
- Verify there are no TBD, TODO, or FIXME markers left in changed files
- Verify the tests prove the required behavior, not just scaffolding or a happy-path shell
- Verify that any namespace or qualified-name access used at runtime (for example `React.X`, `module.Foo`, `pkg.Bar`) has a real value import or runtime binding, not only a type-only import or ambient type reference
- Verify that any newly introduced runtime-sensitive dependency or packaging assumption (native modules, module-format boundaries, generated assets, required env vars, boot-time config) is reflected in validation or called out explicitly in `CONCERNS`
- If any review check fails, fix the implementation, re-run validation, and repeat this step

## Critical Constraints
- Do NOT mark the task `[x]` in `tasks.md` or create commits before the reviewer returns `APPROVED` (Step 3 d and e of `SKILL.md`)
- Do NOT run the full test suite or the quality gates while implementing: the backend quality check, the backend build, the backend command that runs all tests, `pnpm test` without test files, `pnpm run coverage`, mutation tests, the `/verify-frontend` `/verify-backend` skills, or the tests in the environments other than this machine's own shell. This holds even when the text of the task in tasks.md names them. The reviewer runs them once per major task, and running them here too adds the time and cost that running them once per major task removes
- Do NOT expand scope beyond the assigned task and boundary
- Do NOT silently work around requirement or design mismatches
- Use the exact section numbers from `requirements.md` and `design.md` in all notes and reports; do NOT invent `REQ-*` aliases
- Do NOT stop at a mock, stub, placeholder, fake, or TODO-only implementation unless the task explicitly requires it
- Prefer the minimal implementation that satisfies the Task Brief and tests

## Status Report

After the self-review, write this structured status block. Step 3 b of `SKILL.md` reads the exact `- STATUS:` line, and Step 3 c passes the block to the reviewer. Do NOT rename the heading, omit the block, or replace the allowed status values with synonyms. Write exactly one status block per attempt. Put extra explanation inside the defined fields, not after the block.


```
## Status Report
- STATUS: READY_FOR_REVIEW | BLOCKED | NEEDS_CONTEXT
- TASK: <task-id>
- TASK_BRIEF: <one-line summary of the acceptance criteria you derived>
- FILES_CHANGED: <comma-separated list of changed files>
- REQUIREMENTS_CHECKED: <exact section numbers from requirements.md>
- DESIGN_CHECKED: <exact section numbers from design.md>
- RED_PHASE_OUTPUT: <test command and failing output from before implementation -- proves tests were written first>
- TESTS_RUN: <test commands for the tests you added and every test that uses the changed files, and their final passing results>
- CONCERNS: <optional -- describe any non-blocking concerns the reviewer should pay attention to>
- BLOCKER: <only for BLOCKED -- describe what prevents completion>
- BLOCKER_REMEDIATION: <only for BLOCKED -- what would unblock this? e.g., "design.md section 3.2 specifies API X but it doesn't exist; update design or provide alternative">
- MISSING: <only for NEEDS_CONTEXT -- describe exactly what additional context is needed and where it might be found>
- EVIDENCE: <concrete code paths, functions, and tests that prove the behavior>
```
