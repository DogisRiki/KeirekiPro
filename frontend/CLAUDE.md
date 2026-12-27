# frontend ガイド(React / TypeScript / bulletproof-react型)

frontend配下を変更するとき常に適用する。ディレクトリ間の依存境界はoxlint
(`.oxlintrc.json` の `no-restricted-imports`)が機械強制する。
ここには機械で表現できない配置判断だけを書く。

## 配置判断

| パス | 置くもの |
|---|---|
| `src/features/<機能>/` | 機能固有の components / hooks / stores / types / utils / constants。**feature間の相互importは禁止**(oxlintが検知)。他のfeatureからも使用する場合は共通層へ移動する |
| `src/components/` | 機能に依存しない共通UI(layouts / ui / errors)。features/ を参照できない |
| `src/pages/` | ルーティング単位の薄いページ。featureのContainerを組み合わせるだけにする |
| `src/hooks/` `src/utils/` `src/lib/` | 機能非依存の共通ロジック。lib/ は backend にリクエストを送る共通の関数(`apiClient.ts`)と、orval が作った型と関数(`api/generated/`)等 |
| `src/stores/` | アプリ全域の状態の保存先(認証・テーマ等)。`src/lib/store.ts` の `createStore` で作る |
| `src/config/` | パス定義(`paths.ts`)・環境設定 |

- featureの公開はそのfeatureの `index.ts` 経由のみ(深いimportはoxlintが検知)

## 状態管理

- **server state**(APIから取るもの)= TanStack Query。手動でstoreにコピーしない
- **client state**(UIの状態・認証フラグ等)= `src/lib/store.ts` の `createStore` で作る自前の状態の保存先。localStorage に残す状態は、同じファイルの `persist` で書く
- フォーム状態はコンポーネントローカルで持つ

## backend とやり取りする型と関数(orval)

backend とやり取りするデータの型と、リクエストを送る関数と TanStack Query の関数は、orval が `backend/api/openapi.yaml` から
`src/lib/api/generated/` に作る。作った関数は `src/lib/apiClient.ts` を通してリクエストを送る。

- `backend/api/openapi.yaml` を変更したら、`bash .claude/scripts/parallel/run-check.sh frontend pnpm run generate:api` を実行して再作成し、
  再作成したファイルを同じ PR に含める
- `src/lib/api/generated/` に手動でコードを書かない。再作成するたびに書き換わるためである。
  作った型を画面の形に変換するとき(例: `authProviders` の null を空の一覧にする)は、`src/utils/` などの手動で書くコードに置く
- `backend/api/openapi.yaml` の定義が、backend が実際に返す応答と食い違うことが判明したら、定義を修正せずに作業を中断し、
  食い違う API と、定義と実際の応答の違いを所有者に報告する
- リクエストは作った関数で送る。`fetch` を直接呼ぶのは `src/lib/apiClient.ts` だけにする

## テスト方針

- コロケーション: 対象の隣の `__tests__/` または同階層に `*.test.ts(x)`(Vitest + Testing Library)
- レンダリングを伴うテストは `src/test/` の `renderWithProviders` / `createQueryWrapper` を使う
- モックとストアの後始末は `resetStoresAndMocks` を使う
- アサーション無しのテストはoxlint(`vitest/expect-expect`)が拒否する
- 新規テストは対象コードを一時的に壊して失敗することを確認してから元に戻す
- テストを飛ばす書き方(`skip` `only` `skipIf` `runIf` `todo` `fails` `fixme` と、`{ skip: true }` のような設定の値)と、`@ts-ignore` と、lint の検査を除外する注釈(`oxlint-disable` と `eslint-disable`)の追加は禁止。書式の検査を除外する注釈(`oxfmt-ignore` と `prettier-ignore`)の追加は、所有者の承認が必要である。どちらも escape-hatch のチェックが検出する

### 総合テスト

総合テストは、画面を実際の backend とデータベースに接続して操作するテストである。`e2e/system/` に置く。`e2e/` のほかのテストは、backend を起動せず、テストに書いた固定の応答を画面に返す。

- `e2e/system/every-pr/` には、PR でも実行する主要な5つの操作のテストだけを置く。5つの操作は、新規登録とログイン、職務経歴書の作成と編集と保存、PDF の出力、Markdown の出力、バックアップからの復元である
- 主要な5つ以外の操作の総合テストは、`e2e/system/after-merge/` に置く。`e2e-test` は、このフォルダのテストをマージ後に main でだけ実行する。PR の検査の時間を4分以内に保つためである
- エラーの表示や、ログインの期限が切れたときの画面のように、正常に動作する backend では再現しにくい状態は、総合テストではなく、固定の応答を返すテストで確認する
- テストは同時に実行されるので、テストごとに `registerAndLogin` で新しいアカウントを作る

### テストを書くときの落とし穴(実測で確認したもの)

- `@/features/resume` の中のコンポーネントが使うフックを差し替えるときは、index 全体を `vi.mock` しない。
  index の中でコンポーネントが index を読み込み直すため、コンポーネントは元のフックを使い続ける。フックのファイル(`@/features/resume/hooks/useXxx`)を個別に `vi.mock` する
- 自前の `FileDropZone` は、`dataTransfer.types` に `"Files"` があるときだけ、ファイルのドラッグとして扱う。
  `fireEvent.drop` と `fireEvent.dragEnter` には、`files` か `items` に加えて `types: ["Files"]` を渡す。
  ドラッグの間に受け付けるかは `items`(`{ kind: "file", type }`)で、ドロップしたときに受け取るファイルは `files` で決まる
- MUI X の年月ピッカーの月のボタンは、`radio` の名前が英語の正式名("April")になる。年を選んだあとに月を選ぶときは `fireEvent.click` を使う
- MUI Accordion は、見出しに `id` を渡さないと、開いた内容の region に名前が付かない。閉じた内容は隠れるので、開いたものだけが role のクエリで取れる
- RTL の `rerender` は `renderWithProviders` の包みを外して描き直すので、コンポーネントが再作成される。状態が持ち越されるかを確認するときは、状態を持つ親のコンポーネントをテストの中に作る
- Lint が拒否するもの: `typeof import(...)` の型(`import type * as X` を使う)、`toHaveProperty("checked")`(`toBeChecked` を使う)。
  hidden の file input は `getByDisplayValue("")` で取れる
- ローカルの vitest がタイムアウトや `Worker exited unexpectedly` で失敗したら、まずメモリ不足を疑う(`compose.yaml` の `VITEST_MAX_WORKERS` で並列の数を抑えている)
- frontend のコンテナには `ps` と `kill` のコマンドが無い。プロセスを停止するときは `sh -c 'kill <pid>'` でシェルの組み込みを使う
- ローカルの frontend のコンテナで `pnpm exec stryker run` を実行すると、`ps` が無いため `spawn ps ENOENT` で失敗し、`frontend/.stryker-tmp/` が残る(Git の無視の対象に入っているので、`git status` には表示されない)。
  ミューテーションテストで効果を測るときは、ブランチで「Mutation Report」のワークフローを手動で実行する。新しいテストが不具合を検出できるかは、`.kiro/steering/tech.md` の「テストの完全性」のとおり、worktree の外のコピーのコードを1か所ずつ壊して vitest を実行して確認する。worktree のファイルは壊さない。
  Git Bash の perl で壊すときは、改行を `\x5cn` で置き換える(`s/\\n/\n/` では置き換わらなかった)
  worktree のファイルを `git checkout -- <file>` で元に戻さない。そのファイルのコミットしていない変更も失われるためである

## 完了前コマンド(この順で直列実行。coverageは必須でbuildで代替不可)

```
bash .claude/scripts/parallel/run-check.sh frontend pnpm run format
bash .claude/scripts/parallel/run-check.sh frontend pnpm run lint
bash .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck
bash .claude/scripts/parallel/run-check.sh frontend pnpm run coverage
```

カバレッジ閾値は `vite.config.ts`(CODEOWNERS保護・編集禁止)に定義。
UI変更時は `/verify-ui` で実画面のスクリーンショット確認まで行う。
画面の入力か操作、PDF か Markdown の内容、職種か作業工程か記入例を変更したときは、PR を作る前に `/user-test` でユーザーごとのテストを行う。
ブラウザのテスト(`e2e/`)は、必須の検査 `e2e-test` が CI で実行する。

## 品質チェックの設定のファイル

次の表のファイルは、ルートの `CLAUDE.md` のゲート設定ファイルに当たる。変更が必要なときは、Claude は、ルートの `CLAUDE.md` の「自律動作の境界」に従う。
`.github/CODEOWNERS` も同じ一覧で保護している。

| ツール | 設定のファイルと、検査の対象から除外するファイルを書いたファイル |
|---|---|
| lint(oxlint) | `.oxlintrc.json` `.oxlintrc.jsonc` `oxlint.config.ts` `oxlint.config.mts` `.eslintignore` |
| 書式(oxfmt) | `.oxfmtrc.json` `.oxfmtrc.jsonc` `oxfmt.config.ts` `oxfmt.config.mts` `.prettierignore` `.editorconfig` |
| API の型と関数の生成(orval) | `orval.config.*` |
| 型チェック(TypeScript) | `tsconfig*.json` |
| ビルドと単体テストとカバレッジ(Vite と Vitest) | `vite.config.*` `vitest.config.*` `vitest.workspace.*` |
| E2E のテスト(Playwright) | `playwright.config.*` |
| ミューテーションテスト(Stryker) | `stryker.conf*`(現在の設定のファイル `stryker.config.json` も当たる) |

`package.json` は、依存のバージョンと `packageManager` のほかの項目(コマンドの定義など)がゲート設定ファイルに当たる。
