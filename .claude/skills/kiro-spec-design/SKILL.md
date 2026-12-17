---
name: kiro-spec-design
description: Generate comprehensive technical design translating requirements (WHAT) into architecture (HOW) with discovery process (written per .kiro/settings/rules/spec-writing.md). Use when creating architecture from requirements.
disable-model-invocation: true
allowed-tools: Read, Write, Edit, Grep, Glob, WebSearch, WebFetch, Agent
argument-hint: <feature-name> [-y]
metadata:
  shared-rules: "design-principles.md, design-discovery-full.md, design-discovery-light.md, design-synthesis.md, design-review-gate.md"
---

# kiro-spec-design Skill

## Core Mission
- **Success Criteria**:
  - All requirements mapped to technical components with clear interfaces
  - The design makes responsibility boundaries explicit enough to guide task generation and review
  - Appropriate architecture discovery and research completed
  - Design aligns with steering context and existing patterns
  - Visual diagrams included for complex architectures

## Execution Steps

### Step 1: Gather Context

spec のファイルを読む前に、`bash .claude/scripts/gate-work/gate-work.sh status` を単独のコマンドとして打つ。この会話の作業フォルダから開いた外の作業フォルダがあれば、`gate-work` のスキルの「外の作業フォルダの spec を読み書きするとき」のとおりに、どちらの作業フォルダの spec を読み書きするかを決める。

If steering/spec context is already available from conversation, skip redundant file reads.
Otherwise, load all necessary context:
- `.kiro/specs/{feature}/spec.json`, `requirements.md`, `design.md` (if exists)
- `.kiro/specs/{feature}/research.md` (if exists, contains gap analysis from `/kiro-validate-gap`)
- Core steering context: `product.md`, `tech.md`, `structure.md`
- Additional steering files only when directly relevant to requirement coverage, architecture boundaries, integrations, runtime prerequisites, security/performance constraints, or team conventions that affect implementation readiness
- Template for document structure: `.kiro/settings/templates/specs/design.md`
- Writing rules: read `.kiro/settings/rules/spec-writing.md`. Its sections 文の書き方, 文書の組み立て, design.md の書き方, 繰り返しの扱い, テストと品質チェックの書き方, Issueの印, the sample 見本2, and the 見出しと目印の一覧 are the writing standard for this spec's `design.md`
- Read `rules/design-principles.md` from this skill's directory for design principles
- `.kiro/settings/templates/specs/research.md` for discovery log structure

**Decide whether this is a remake for a change in the previous stage** (only when `design.md` already exists): follow 「作り直しかどうかを決める」 in `.kiro/settings/rules/stage-remake.md`. When requirements changed since the existing design was written, edit only the places that change hits, following that file, instead of generating the whole design. Otherwise generate the whole design as below

**Validate requirements approval**:
- If auto-approve flag is true: Auto-approve requirements in spec.json,
  recording `approved_by: "auto:-y"` and `approved_at` (ISO 8601) in the same
  object — auto-approval must never be recorded under a human's name
- Otherwise: Verify approval status (stop if unapproved, see Safety & Fallback)

### Step 2: Discovery & Analysis

**Critical: This phase ensures design is based on complete, accurate information.**

1. **Classify Feature Type**:
   - **New Feature** (greenfield) → Full discovery required
   - **Extension** (existing system) → Integration-focused discovery
   - **Simple Addition** (CRUD/UI) → Minimal or no discovery
   - **Complex Integration** → Comprehensive analysis required

2. **Execute Appropriate Discovery Process**:

   **For Complex/New Features**:
   - Read and execute `rules/design-discovery-full.md` from this skill's directory
   - Conduct thorough research using WebSearch/WebFetch:
     - Latest architectural patterns and best practices
     - External dependency verification (APIs, libraries, versions, compatibility)
     - Official documentation, migration guides, known issues
     - Performance benchmarks and security considerations

   **For Extensions**:
   - Read and execute `rules/design-discovery-light.md` from this skill's directory
   - Focus on integration points, existing patterns, compatibility
   - Use Grep to analyze existing codebase patterns

   **For Simple Additions**:
   - Skip formal discovery, quick pattern check only

#### Parallel Research (subagent dispatch)

The following research areas are independent and can be dispatched as **subagents** via the Agent tool. The agent should decide the optimal decomposition based on feature complexity — split, merge, add, or skip subagents as needed. Each subagent returns a **findings summary** (not raw data) to keep the main context clean for synthesis.

**Typical research areas** (adjust as appropriate):
- **Codebase analysis**: Existing architecture patterns, integration points, code conventions (using Grep/Glob)
- **External research**: Dependencies, APIs, latest best practices (using WebSearch/WebFetch)
- **Context loading** (usually main context): Steering files, design principles, discovery rules, templates

For simple additions, skip subagent dispatch entirely and do a quick pattern check in main context.

After all findings return, synthesize in main context before proceeding.

3. **Retain Discovery Findings for Step 3**:
   - External API contracts and constraints
   - Technology decisions with rationale
   - Existing patterns to follow or extend
   - Integration points and dependencies
   - Identified risks and mitigation strategies
   - Boundary candidates, out-of-boundary decisions, and likely revalidation triggers

4. **Persist Findings to Research Log**:
   - Create or update `.kiro/specs/{feature}/research.md` using the template `.kiro/settings/templates/specs/research.md`
   - Summarize discovery scope and key findings
   - Record investigations with sources and implications
   - Document architecture pattern evaluation, design decisions, and risks
   - Use the language specified in spec.json when writing or updating `research.md`

### Step 3: Synthesis

**Apply design synthesis to discovery findings before writing.**

- Read and apply `rules/design-synthesis.md` from this skill's directory
- This step requires the full picture from discovery findings — execute in main context, not in a subagent
- Record synthesis outcomes (generalizations found, build-vs-adopt decisions, simplifications) in `research.md`

### Step 3.5: 画面案を所有者に見せる

requirements が、アプリの画面を足すか、今の画面の見た目か文言を変えるときは、Claude は、design の下書きを作る前に、`.kiro/settings/rules/screen-draft.md` を読み、その「進め方」のとおりに画面案を作って所有者に送る。

- Claude は、画面案を送ったら、このスキルの実行を止めて所有者の返事を待つ。所有者が画面案を了承するまで、Claude は Step 4 に進まない
- 所有者が了承したら、Claude は、了承された画像を `.kiro/specs/{feature}/screens/` に置き、Step 4 から続ける。Step 4 の下書きでは、Claude は、画面の節にその画像を埋め込む
- `screens/` に了承済みの画像があり、Step 1 で前の段階の直しに合わせた作り直しと決めたときに、requirements の変更が画面に当たらなければ、Claude はこの Step を飛ばす
- requirements が画面を足しも変えもしないときは、Claude はこの Step を飛ばす

### Step 4: Generate Design Draft

1. **Generate Design Draft**:
   - `.kiro/settings/rules/spec-writing.md` の design.md の書き方の節と、design.md の雛形(`.kiro/settings/templates/specs/design.md`)に従う(follow its headings, its component block of 対応する要件 line plus Japanese fields, and the notes in its comments, which allow omitting fields and sections that do not apply)
   - **Boundary-first requirement**: Before expanding supporting sections, make the boundary explicit. The draft must clearly define what this spec owns, what it does not own, which dependencies are allowed, and what changes would require downstream revalidation. `.kiro/settings/rules/spec-writing.md` の見出しと目印の一覧に従う(the boundary is written in `## 作るものと作らないもの` with `### 作るもの` and `### 作らないもの`, `## 使う既存の仕組み`, and `## 設計を見直すきっかけ`; a boundary section that does not apply to this spec may be omitted instead of left empty)
   - **Integrate all discovery findings and synthesis outcomes**: Use researched information (APIs, patterns, technologies) and synthesis decisions (generalizations, build-vs-adopt, simplifications) throughout component definitions, architecture decisions, and integration points
   - **`## ファイルの構成`** (required): Populate `## ファイルの構成` with concrete file paths and responsibilities. Analyze the codebase to determine which files need to be created vs. modified. Each file must have one clear responsibility. This section directly drives task `_対象の部品:_` annotations and implementation Task Briefs — vague file structures produce vague implementations.
   - **`## テストの方針`**: Derive test items from the numbered items of the requirements, not generic patterns. Each test item should reference specific components and behaviors from this design. E2E paths must map to the critical user flows identified in requirements. Avoid vague entries like "test login works" -- instead specify what is being verified and why it matters.
   - If Step 1 decided a remake for a change in requirements, start the draft from the existing design.md and edit only the places the change hits (「当たる箇所だけを直す」 in `.kiro/settings/rules/stage-remake.md`). Otherwise, if existing design.md found in Step 1, use it as reference context (merge mode)
   - If spec.json has `additional_issues`, run the command below (replace `<feature>` with the feature name) to get only the total number of merged PRs returned (`total`) and the PRs whose body has a mismatched-spec line, with their numbers and those lines (`hits`). Do not use `--search`, so the result does not depend on how GitHub splits search terms. `--jq` is built into gh and does not depend on jq on the host

     ```bash
     gh pr list --state merged --limit 1000 --json number,body --jq '{total: length, hits: [.[] | select(.body | contains("- 食い違う spec: `.kiro/specs/<feature>/")) | {number, lines: [.body | split("\n")[] | select(startswith("- 食い違う spec: `.kiro/specs/<feature>/"))]}]}'
     ```

     - If `total` is 1000 (the limit), state in the generation report that older PRs were not checked
     - If `gh pr list` fails, do not stop the generation. State in the generation report that the search failed, and at the end of design.md leave one empty line followed by the line 「spec 無しのPRの検索に失敗したため、食い違いを拾えていない」
     - Among the places those lines point to, fix the ones in design.md to match the behavior the PR changed, and append `(PR #<そのPRの番号> で変更済み)` to the end of each fixed item. Do not use `(#N で変更)` for them: that behavior is not written in the body of the additional Issue #N and has already shipped. Do not fix places whose text already matches the PR's behavior
   - Apply design rules: Type Safety, Visual Communication. 文の調子は `.kiro/settings/rules/spec-writing.md` の文の書き方の節に従う
   - **今あるもの(コード、設定、開発環境、CI、コンテナイメージ、旧版の動き)について書く文は、`.kiro/settings/rules/spec-writing.md` の「今あるものについて書く文」の節に従う。** 書く前にその実ファイルを開いて確かめ、開いたファイルと行を research.md の `## 今あるものについて確かめた文` に1件1行で控える。記憶や会話の要約から書かない。会話が要約されたあとは、要約の前に読んだファイルも開き直す
   - **作るときに要る前提を design に書き切る。** 検査の仕組み(テストの道具、筋書き、測り方)が今の開発環境と CI でそのまま動くかを、`compose.yaml`・`docker/`・`.github/workflows/`・Dockerfile を開いて確かめる。動かすのに要るもの(開発環境の利用者、テスト用の値、版ごとに違うポートや戻り先の URL、イメージに入れるファイル)と、変えるファイルのすべてを、design に書く。書き漏らすと、tasks の作成か実装で見つかり、design の承認を取り消すことになる
   - Use language specified in spec.json
   - Keep this as a draft until the review gate passes; do not write `design.md` yet

### Step 5: Review Design Draft

- Read and apply `rules/design-review-gate.md` from this skill's directory
- Verify requirements coverage, architecture readiness, and implementation executability before finalizing the design
- If issues are local to the draft, repair the design and review again
- Keep the review bounded to at most 2 repair passes
- If the draft exposes a real requirements/design gap, stop and return to requirements clarification instead of papering over it in `design.md`

### Step 6: Finalize Design Document

1. **Revoke the approvals before rewriting the body** (CLAUDE.md requires this before an approved stage is regenerated; without it, the regenerated body stays treated as approved). Do this only after the design review gate passes, right before writing `design.md`, so that a run that stops earlier leaves the approvals as they are:
   - For each of the stages `design` and `tasks` in `approvals` whose `approved` is `true`, append one element to `approval_history` in spec.json (create the array if missing). Do not touch the `requirements` approval. The format is the same as the update form of kiro-spec-init:
     ```json
     {
       "stage": "design",
       "approved_by": "<approvals.design.approved_by>",
       "approved_at": "<approvals.design.approved_at>",
       "issues": [<issue>, <each number in additional_issues>],
       "revoked_at": "<current ISO 8601 timestamp>",
       "revoked_for": "/kiro-spec-design による作り直し"
     }
     ```
     - `issues` = the Issues the spec covered when it was approved: `issue` followed by the current `additional_issues`
     - `approval_history` is append-only. Never rewrite or remove an existing element
   - For the same stages, set `approved: false` and delete the `approved_by` and `approved_at` keys
   - Write spec.json. **If this write fails, stop and report the error. Do NOT write `design.md`.**
   - If neither stage is approved, skip this item and write nothing for it

2. **Write Final Design**:
   - Write `.kiro/specs/{feature}/design.md` only after the design review gate passes
   - Write research.md with discovery findings and synthesis outcomes (if not already written)
   - For a remake, do item 1 of 「審査に差分を渡す」 in `.kiro/settings/rules/stage-remake.md` before writing `design.md`, and item 2 right after writing it (also when no place was edited)
   - For a whole design, delete the leftover change file as described in 「作り直しかどうかを決める」 in that file
   - Right after writing `design.md`, copy requirements.md as described in 「前の段階の写しを残す」 in that file

3. **Update Metadata** in spec.json:

   - Set `phase: "design-generated"`
   - Set `approvals.design.generated: true, approved: false`
   - Set `approvals.requirements.approved: true`
   - Whenever setting any `approvals.*.approved: true`, also set `approved_by`
     and `approved_at` (ISO 8601) in the same object: `"DogisRiki"` when the
     user approved interactively in this conversation, `"auto:-y"` when via
     auto-approve. Never record auto-approval under a human's name, and never
     overwrite an existing `approved_by` / `approved_at`. The user typing this
     command without `-y` is the interactive approval of requirements, also
     when they typed `/clear` just before it
   - Update `updated_at` timestamp

## Critical Constraints
 - **Type Safety**:
   - Enforce strong typing aligned with the project's technology stack.
   - For statically typed languages, define explicit types/interfaces and avoid unsafe casts.
   - For TypeScript, never use `any`; prefer precise types and generics.
   - For dynamically typed languages, provide type hints/annotations where available (e.g., Python type hints) and validate inputs at boundaries.
   - Document public interfaces and contracts clearly to ensure cross-component type safety.
- **Requirement IDs in the 対応する要件 line of each component**: Use numeric requirement IDs only (e.g. "1.1", "1.2", "3.1", "3.3") exactly as defined in requirements.md. Do not invent new IDs or use alphabetic labels.

## Output Description

**Command execution output** (separate from design.md content):

Provide brief summary in the language specified in spec.json:

1. **Status**: Confirm design document generated at `.kiro/specs/{feature}/design.md`
2. **Discovery Type**: Which discovery process was executed (full/light/minimal)
3. **Key Findings**: 2-3 critical insights from discovery that shaped the design
4. **Review Gate**: Confirm the design review gate passed
5. **Next Action**: State that `/spec-review {feature} design` runs next, right after generation and before approval (this skill's **Right After Generation (before approval)** item under Next Phase requires running it immediately and not asking for approval until the review is complete). Then give approval workflow guidance for after the review (see Safety & Fallback)
6. **Research Log**: Confirm `research.md` updated with latest decisions

**Format**: Concise Markdown (under 200 words) - this is the command output, NOT the design document itself

**Note**: The actual design document follows `.kiro/settings/templates/specs/design.md` structure.

## Safety & Fallback

### Error Scenarios

**Requirements Not Approved**:
- **Stop Execution**: Cannot proceed without approved requirements
- **User Message**: 「要件がまだ承認されていません。設計を作る前に、要件の承認が要ります。」
- **Suggested Action**: 「`requirements.md` を読んで承認してください。CLAUDE.md が自動の承認を禁じているので、`-y` は付けないでください。承認したら、もう一度、次のコマンドを打ってください。」 Follow it with `/kiro-spec-design {feature}` alone in a code block with no language name, so the owner can copy the command in one action

**Missing Requirements**:
- **Stop Execution**: Requirements document must exist
- **User Message**: 「`.kiro/specs/{feature}/requirements.md` が見つかりません。」
- **Suggested Action**: 「先に、次のコマンドを打って、要件を作ってください。」 Follow it with `/kiro-spec-requirements {feature}` alone in a code block with no language name

**Template Missing**:
- **User Message**: 「設計の雛形のファイル `.kiro/settings/templates/specs/design.md` が見つかりません。」
- **Suggested Action**: 「Claude は、雛形が無いので、雛形を使わずに設計を作りました。雛形どおりの見出しで作り直すときは、Claude が main から雛形のファイルを戻すので、この会話でそう書いてください。」
- **Fallback**: Use inline basic structure with warning

**Steering Context Missing**:
- **Warning**: 「`.kiro/steering/` が無いか空なので、設計がこのプロジェクトの決まりに合わないおそれがあります。」
- **Proceed**: Continue with generation but note limitation in output

**Invalid Requirement IDs**:
  - **Stop Execution**: If requirements.md is missing numeric IDs or uses non-numeric headings (for example, "Requirement A"), stop and instruct the user to fix requirements.md before continuing.

**Spec Gap Found During Design Review**:
- **Stop Execution**: Do not write a patched-over `design.md`
- **User Message**: 「設計の見直しで、要件に足りない点か、2通りに読める点が見つかりました。Claude は、足りない点と2通りに読める点を、下に並べます。要件をどう直すかを、この会話で答えてください。」
- **Suggested Action**: Refine `requirements.md` following the owner's answer, then ask the owner to type `/kiro-spec-design {feature}` again, showing the command alone in a code block with no language name

### Next Phase: Task Generation

**Right After Generation (before approval)**:
- Run `/spec-review {feature} design`. Do NOT ask for approval until the review is complete

**If Design Approved**:
- Run `/kiro-spec-tasks {feature}` to generate implementation tasks
- When guiding the user to approve and continue, always tell them to type `/clear` first: 「承認するなら、次の2つのコマンドを、上から順に1つずつ打ってください。」 Follow it with `/clear` and `/kiro-spec-tasks {feature}`, each alone in its own code block with no language name, in that order. `/clear` keeps this stage's skill text and review exchange out of the next stage's conversation; spec.json and the review records under `reviews/` carry everything the next stage needs

**If Modifications Needed**:
- Provide feedback and re-run `/kiro-spec-design {feature}`
- Existing design used as reference (merge mode). When requirements changed since the existing design was written, only the places the change hits are edited (`.kiro/settings/rules/stage-remake.md`)
