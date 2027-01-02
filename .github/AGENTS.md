# .github の作業規約

`.github/` の下のワークフロー、スクリプト、テスト、データのファイルを修正するときのルール。ゲート設定の扱いはルートの AGENTS.md に従う。

## 書き込みと push

- `.github/labels.json` と `.github/audit/required-checks.json` は、Claude Code のフックがルールとして読むファイルである。この2つを変更するときは、gate-work のスキルに従い、gate-work 用の worktree で書き換える
- `.github/` のほかのファイルは、ルートの AGENTS.md の「自律動作の境界」に書いた、AIが書き換えてよい場面に当たるときに、セッションの worktree で Edit と Write で書き換える
- ブロックされた書き込みを、python や別のコマンドなど、別の方法で通さない。gate-guard のプログラム(`.claude/scripts/gate-guard/guard.pl`)がブロックした書き込みも、自動の許可の判定がブロックした書き込みも同じである
- `rm -rf` は、`.claude/settings.json` の deny に当たるので、毎回ブロックされる。
  `&&` でつないだコマンドの一部が当たっても、ブロックされる(https://code.claude.com/docs/en/permissions.md の Compound commands)
- push は `git push -u origin <branch>` の形だけで実行する。`-q` などを前に追加すると許可のルールに当たらず、自動モードの判定に回ってブロックされることがある
- `.claude/hooks/protect-main.sh` は、Bash と PowerShell のコマンドの文字列の中に git の commit や push の形の文字列があると、ヒアドキュメントの内容であってもブロックする。その文字列を含むファイルは Write で書く

## Git のフック

`.github/git-hooks/` は、どの AI で作業するときも、人がターミナルで git を実行するときも動作する Git のフックである。main へのコミットと push、強制 push、文字化けしたファイルのコミットをブロックする。

- 設定 `core.hooksPath` が `.github/git-hooks` のときだけ動作する。`setup.sh` の `github` が書き込む。設定していない PC では、人間がリポジトリのフォルダで `git config core.hooksPath .github/git-hooks` を1回実行する
- `.claude/hooks/` の `protect-main.sh` か `check-encoding.sh` のブロックする条件を変更するときは、`.github/git-hooks/check.sh` も確認し、必要なら同じ PR で変更する
- `.github/git-hooks/` にフックのファイルを追加するときは、`git add --chmod=+x` で実行権限を付ける。権限が無いと、Linux と macOS の git はフックを実行しない

## lockfile を再作成する

`.github/workflows/actions.lock` は、ワークフローが使うアクションと、アクションの中で使うアクションのコミットを記録したファイルである。GitHub の拡張 `gh-actions-lock` が作るので、手動で書き換えない。
必須の検査 `escape-hatch` の「Check workflow lockfile」の手順が、ワークフローと lockfile の食い違いを検出して失敗にする。

- ワークフローか `.github/actions/` の共通の手順で、`uses:` の行を追加する、削除する、バージョンを変更するときは、同じ PR で lockfile も再作成する必要がある。ワークフローのファイルを追加するときと削除するときも同じである
- 同じリポジトリの共通の手順は `uses: $/.github/actions/<名前>`、同じリポジトリのワークフローは `uses: $/.github/workflows/<ファイル>` の形で呼ぶ。共通の手順を `./` で呼ぶと、中で使うアクションが lockfile に記録されない。`check-action-pinning.sh` が `./` の呼び方を失敗にする
- 再作成するのは、GitHub のワークフロー「Relock Actions」(`.github/workflows/relock-actions.yaml`)である。`.github/workflows/` か `.github/actions/` を変更した PR が push されると、ワークフローが lockfile を再作成し、変わっていれば同じ PR にコミットする。AIは、自分で lockfile を再作成せず、所有者にコマンドを実行するよう依頼しない
- AIは、`uses:` の変更を push したあと、`git fetch origin` と `git merge origin/<ブランチ>` で、ワークフローが追加したコミットを worktree にマージしてから次の変更をコミットする。マージしないと、次の push が拒否される
- AIは、ワークフローが追加したコミットの差分を読み、変更したアクションのほかの記録が変わっていないことを確認してから、所有者に承認を依頼する
- lockfile の変更が main と競合したときは、AIは main の側の内容を採用して push する。PR の変更の分は、ワークフローが追加し直す
- 「Relock Actions」では、アクションを使わない。GitHub は、lockfile の記録と使うアクションが食い違うワークフローを起動しない。「Relock Actions」が起動しないと、lockfile を修正する手段が無くなる
- 「Relock Actions」の実行が `startup_failure` で終了したときは、AIは lockfile を main の側の内容に戻して push する。PR の変更の分は、ワークフローが追加し直す
- ワークフローは、ツールに `--no-narrow` を付け、`--accept-moved` を付けない。`--no-narrow` を外すと、`uses:` の40桁の SHA がタグに書き換わる。`--accept-moved` を付けると、記録したコミットが配布元から消えたときに、確認しないまま新しいコミットを受け入れてしまう

## zizmor の指摘を修正する

zizmor は、ワークフローの設定から、攻撃に使える書き方を検出する検査である。必須の検査 `escape-hatch` の「Check workflow security (zizmor)」の手順が、PR ごとに zizmor を実行し、指摘が1件でもあれば失敗にする。
`.github/` のワークフロー、共通の手順、`dependabot.yml` のどれかを変更したら、PR を作成する前に次のコマンドを実行する。

```bash
docker run --rm -v "$(pwd -W):/repo:ro" -w /repo ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516 --offline --strict-collection .github
```

- このコマンドは GitHub に問い合わせない。使うアクションに公表された脆弱性があるかなどの検査は、CI だけで実行される。脆弱性が公表されると、ワークフローを変更していない PR も、アクションのバージョンを上げるまで失敗する
- 指摘は、書き方を修正して解消する。修正方法は、指摘に表示される規則の名前を https://docs.zizmor.sh/audits/ で検索して確認する
- 書き方を修正できないときだけ、指摘の行の終わりに `# zizmor: ignore[<規則の名前>] <攻撃に使えない理由>` を書いて除外する。理由を書かない除外と、`.github/zizmor.yml` で規則をすべて無効にする除外はしない
- バージョンを上げるときは、`guardrails.yaml` とこのコマンドのバージョンとダイジェストを一緒に変更する

## スクリプトとテストを変更するとき

`.github/scripts/` `.claude/scripts/` のスクリプトかテストを変更する前に、`.github/scripts/TESTING.md` を全文読む。テストの実行方法と、CI のランナーとの違いの確認方法が書いてある。

## 期待一覧を変更するとき

- `.github/audit/required-checks.json` か ruleset の本数を変更する PR では、期待一覧を読む3本のテスト
  (`test-check-audit-skipped-required.sh` `test-check-audit-dependabot-stuck.sh` `test-check-canary-results.sh`)を PR の前に実行する
- 監査が判定不能になったときの「Re-run」は、失敗したときと同じコミットで実行される。原因がコードにあるときは、再実行しても解消しない。
  そのときは、修正をマージしてから、新しく workflow_dispatch で実行する。週次監査の新しい実行は、最後に成功した実行のあとの期間をすべて確認する
