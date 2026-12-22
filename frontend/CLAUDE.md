# frontend ガイド(React / TypeScript / bulletproof-react型)

frontend配下を変更するとき常に適用する。ディレクトリ間の依存境界はoxlint
(`.oxlintrc.json` の `no-restricted-imports`)が機械強制する。
ここには機械で表現できない配置判断だけを書く。

## 配置判断

| パス | 置くもの |
|---|---|
| `src/features/<機能>/` | 機能固有の components / hooks / stores / types / utils / constants。**feature間の相互importは禁止**(oxlintが検知)。他featureから使いたくなったら共通層へ昇格する |
| `src/components/` | 機能に依存しない共通UI(layouts / ui / errors)。features/ を参照できない |
| `src/pages/` | ルーティング単位の薄いページ。featureのContainerを組み合わせるだけにする |
| `src/hooks/` `src/utils/` `src/lib/` | 機能非依存の共通ロジック。lib/ は backend に要求を送る共通の部品(`apiClient.ts`)と、orval が作った型と関数(`api/generated/`)等 |
| `src/stores/` | アプリ全域の状態の置き場(認証・テーマ等)。`src/lib/store.ts` の `createStore` で作る |
| `src/config/` | パス定義(`paths.ts`)・環境設定 |

- featureの公開はそのfeatureの `index.ts` 経由のみ(深いimportはoxlintが検知)

## 状態管理

- **server state**(APIから取るもの)= TanStack Query。手動でstoreにコピーしない
- **client state**(UIの状態・認証フラグ等)= `src/lib/store.ts` の `createStore` で作る自前の状態の置き場。localStorage に残す状態は、同じファイルの `persist` で書く
- フォーム状態はコンポーネントローカルで持つ

## backend とやり取りする型と関数(orval)

backend とやり取りするデータの型と、要求を送る関数と TanStack Query の関数は、orval が `backend/api/openapi.yaml` から
`src/lib/api/generated/` に作る。作った関数は `src/lib/apiClient.ts` を通して要求を送る。

- `backend/api/openapi.yaml` を変えたら、`bash .claude/scripts/parallel/run-check.sh frontend pnpm run generate:api` を打って作り直し、
  作り直したファイルを同じ PR に入れる
- `src/lib/api/generated/` に手でコードを書かない。作り直すたびに書き換わるためである。
  作った型を画面の形に直すとき(例: `authProviders` の null を空の一覧にする)は、`src/utils/` などの手で書くコードに置く
- `backend/api/openapi.yaml` の定義が、backend が実際に返す答えと食い違うと分かったら、定義を直さずに止まり、
  食い違う API と、定義と実際の答えの違いを所有者に報告する
- 要求は作った関数で送る。`fetch` を直接呼ぶのは `src/lib/apiClient.ts` だけにする

## テスト方針

- コロケーション: 対象の隣の `__tests__/` または同階層に `*.test.ts(x)`(Vitest + Testing Library)
- レンダリングを伴うテストは `src/test/` の `renderWithProviders` / `createQueryWrapper` を使う
- モックとストアの後始末は `resetStoresAndMocks` を使う
- アサーション無しのテストはoxlint(`vitest/expect-expect`)が拒否する
- 新規テストは対象コードを一時的に壊して赤くなることを確認してから戻す
- テストを飛ばす書き方(`skip` `only` `skipIf` `runIf` `todo` `fails` `fixme` と、`{ skip: true }` のような設定の値)と、`@ts-ignore` と、lint の検査を外す注釈(`oxlint-disable` と `eslint-disable`)の追加は禁止。書式の検査を外す注釈(`oxfmt-ignore` と `prettier-ignore`)の追加は、所有者の承認が要る。どちらも escape-hatch のチェックが見つける

### テストを書くときの落とし穴(実測で確かめたもの)

- `@/features/resume` の中の部品が使うフックを差し替えるときは、index をまるごと `vi.mock` しない。
  index の中で部品が index を読み込み直すため、部品は元のフックを使い続ける。フックのファイル(`@/features/resume/hooks/useXxx`)を個別に `vi.mock` する
- 自前の `FileDropZone` は、`dataTransfer.types` に `"Files"` があるときだけ、ファイルのドラッグとして扱う。
  `fireEvent.drop` と `fireEvent.dragEnter` には、`files` か `items` に加えて `types: ["Files"]` を渡す。
  ドラッグの間に受け付けるかは `items`(`{ kind: "file", type }`)で、落としたときに受け取るファイルは `files` で決まる
- MUI X の年月ピッカーの月のボタンは、`radio` の名前が英語の正式名("April")になる。年を選んだあとに月を選ぶときは `fireEvent.click` を使う
- MUI Accordion は、見出しに `id` を渡さないと、開いた中身の region に名前が付かない。閉じた中身は隠れるので、開いたものだけが role のクエリで取れる
- RTL の `rerender` は `renderWithProviders` の包みを外して描き直すので、部品が作り直される。状態が持ち越されるかを確かめるときは、状態を持つ親の部品をテストの中に作る
- Lint が拒むもの: `typeof import(...)` の型(`import type * as X` を使う)、`toHaveProperty("checked")`(`toBeChecked` を使う)。
  hidden の file input は `getByDisplayValue("")` で取れる
- 手元の vitest が時間切れや `Worker exited unexpectedly` で落ちたら、まずメモリ不足を疑う(`compose.yaml` の `VITEST_MAX_WORKERS` で並列の数を抑えている)
- frontend のコンテナには `ps` と `kill` のコマンドが無い。プロセスを止めるときは `sh -c 'kill <pid>'` でシェルの組み込みを使う
- 手元の frontend のコンテナで `pnpm exec stryker run` を動かすと、`ps` が無いため `spawn ps ENOENT` で落ち、`frontend/.stryker-tmp/` が残る(Git の無視の対象に入っているので、`git status` には出ない)。
  frontend のコードを変えた PR では、検査「Frontend Mutation Diff」の要約で、PR で変えた行に重なる変異の結果を読める。
  変異テストで効果を測るときは、ブランチで「Mutation Report」のワークフローを手動で実行する。新しいテストが効くかは、`.kiro/steering/tech.md` の「テストの完全性」のとおり、作業フォルダの外の写しのコードを1か所ずつ壊して vitest を回して確かめる。作業フォルダのファイルは壊さない。
  Git Bash の perl で壊すときは、改行を `\x5cn` で置き換える(`s/\\n/\n/` は効かなかった)
  作業フォルダのファイルを `git checkout -- <file>` で戻さない。そのファイルのまだコミットしていない変更も消えるためである

## 完了前コマンド(この順で直列実行。coverageは必須でbuildで代替不可)

```
bash .claude/scripts/parallel/run-check.sh frontend pnpm run format
bash .claude/scripts/parallel/run-check.sh frontend pnpm run lint
bash .claude/scripts/parallel/run-check.sh frontend pnpm run typecheck
bash .claude/scripts/parallel/run-check.sh frontend pnpm run coverage
```

カバレッジ閾値は `vite.config.ts`(CODEOWNERS保護・編集禁止)に定義。
UI変更時は `/verify-ui` で実画面のスクリーンショット確認まで行う。
E2Eスモーク(`e2e/smoke.spec.ts`)はCIで実行される。

## 品質チェックの設定のファイル

次の表のファイルは、ルートの `CLAUDE.md` のゲート設定ファイルに当たる。変更が要るときは、Claude は、ルートの `CLAUDE.md` の「自律動作の境界」に従う。
`.github/CODEOWNERS` も同じ一覧で守っている。

| 道具 | 設定のファイルと、検査の対象から外すファイルを書いたファイル |
|---|---|
| lint(oxlint) | `.oxlintrc.json` `.oxlintrc.jsonc` `oxlint.config.ts` `oxlint.config.mts` `.eslintignore` |
| 書式(oxfmt) | `.oxfmtrc.json` `.oxfmtrc.jsonc` `oxfmt.config.ts` `oxfmt.config.mts` `.prettierignore` `.editorconfig` |
| API の型と関数の生成(orval) | `orval.config.*` |
| 型チェック(TypeScript) | `tsconfig*.json` |
| ビルドと単体テストとカバレッジ(Vite と Vitest) | `vite.config.*` `vitest.config.*` `vitest.workspace.*` |
| E2E のテスト(Playwright) | `playwright.config.*` |
| 変異テスト(Stryker) | `stryker.conf*`(今の設定のファイル `stryker.config.json` も当たる) |

`package.json` は、依存の版と `packageManager` のほかの欄(コマンドの定義など)がゲート設定ファイルに当たる。
