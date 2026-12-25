# 停止している PR に対応する

1. `gh pr view <N> --json state,isDraft,author,headRefName,labels,mergeable,mergeStateStatus,autoMergeRequest,reviewDecision,comments` と `gh pr checks <N> --required --json name,state,link` を読む
2. 該当する行のとおりに対応する。複数の行に該当するときは、上の行から対応する

| PR の状態 | 対応 |
|---|---|
| `dependency-cooldown` が失敗 | 下の「72時間の待ちで失敗している」 |
| `vuln-review` `codeql-complete` が失敗 | `.claude/skills/ship-it/red-checks.md` の該当する節に従う。その文書の「確認を終了する」は、ここでは「報告に書いて終了する」と読む |
| 承認を待つ検査(`escape-hatch` `dependency-gate` `pre-merge-check` `dependency-cooldown` `gate-weakening` `checks-ran`)だけが失敗 | `approval.md` のとおりに読み、承認してよいかを所有者に伝える |
| ほかの検査が失敗で、Dependabot の PR | 下の「Dependabot の PR」 |
| ほかの検査が失敗で、Dependabot 以外の PR | 検査の記録から原因を読み、その PR のブランチで修正する。ほかのセッションが作業中なら、変更せずに、そのことを報告に書く |
| 検査がキャンセルされた | `gh run rerun <実行の番号>`。再実行するまでマージされない。`container-scan` を自分でキャンセルしない |
| main と競合している | 下の「最新にならない、競合している」 |
| main より古い | 検査に成功した PR は自動で最新になる。検査が完了するのを待つ |
| すべて成功で、`autoMergeRequest` が無い | 下の「成功しているのにマージされない」 |
| 下書き | 意図して保留した PR かを PR の本文とコメントで確認し、不明なら所有者に確認する |

## 72時間の待ちで失敗している

`.claude/skills/ship-it/red-checks.md` の「`dependency-cooldown` の失敗の見分け」のコマンドで、記録のコメントがあるかと、ブロックしたライブラリの行を読む。その節の「確認を終了する」には従わず、次のとおりに対応する。

- 記録のコメントがある: 所有者が承認すれば成功する。`approval.md` のとおりに読み、承認してよいかを伝える
- 「入るようになる時刻」が「入らない」のライブラリがある: 悪意のあるライブラリとして公表されたバージョンである。マージせず、再実行せず、そのライブラリを削除するか別のバージョンに変更する
- ブロックしたライブラリの時刻がすべて過ぎている: `gh run rerun <実行の番号> --failed` で再実行し、成功することを確認する
- まだ過ぎていない: 最も遅い時刻を報告に書く。Dependabot のほかの PR で、待つ必要のない古いバージョンがあれば、そのバージョンに変更する
- ブロックしたライブラリの行が無い(外部のサービスに問い合わせられなかったときなど): `gh run rerun <実行の番号> --failed` で再実行する。再度同じ理由で失敗したら、原因を調査して修正する

## Dependabot の PR

閉じない。閉じると、そのライブラリの更新の PR が作られなくなることがある。閉じられた PR は、ブランチを復元して Reopen し、`@dependabot recreate` を付けてよいかを開発者に確認する。

- 検査が失敗で終了してから1時間以内なら、待つ。ワークフロー claude-auto-fix が、検査を再実行するか、修正する PR を作るためである
- `escape-hatch` の「Check workflow lockfile」が失敗: 承認してはならない。lockfile の食い違いを確認する
- docker の PR が `container-scan` で失敗: 新しいベースイメージの公開から3日以上経ってから、`@dependabot recreate` を付けてよいかを開発者に確認する。3日より前に付けると、Dependabot が PR を閉じる。待てないときだけ、`approval.md` の「脆弱性の抑制」の3つの条件を確認し、満たしていれば案を所有者に提示する
- docker の PR を最新にするときは `gh pr update-branch <N>` を使う
- ほかの失敗: ワークフロー Claude Auto Fix の、検査が失敗で終了したあとの実行の記録から、`dependabot <N>` を含む行を探す

  | 行 | 対応 |
  |---|---|
  | 検査を動かし直した、起動した | 完了するのを待つ |
  | 起動しなかった(検査の記録を読めない) | 数時間待つ。同じ行が続けば、原因を修正する |
  | 起動しなかった(ほかの理由)、行が無い | 失敗の原因を自分で確認し、修正する PR を作る。修正する PR がマージされたら、1日待つ |

- tflint と Go のモジュールの PR は、公開から72時間経つまで成功でもマージされない。72時間を過ぎると、毎日10時37分ごろの実行で自動マージが有効になる。過ぎても有効にならないときは、「このPRの自動マージを予約していません。」のコメントの「理由」と、ワークフロー Dependabot Auto Merge の毎日の実行を読む
  - 公開日時か Go の索引を読めなかった: 数日続いていれば、原因を修正する
  - 内容の指紋(digest)だけが変わっている: 配布元が同じバージョンの名前で内容を差し替えた理由を調査し、マージしてよいかを所有者に伝える。このPRは自動ではマージされない

## 成功しているのにマージされない

1. 承認が必要な PR なら、`approval.md`
2. ワークフローの最新の実行を読む。Dependabot の PR は Dependabot Auto Merge、ほかの PR は Auto Merge。失敗しているか実行が途絶えていれば、`notices.md` の「定期の実行」のとおりに対応する
3. ラベル `pre-merge-check` が付いていれば、所有者による画面の確認を待っている

Claude は、自動マージを有効にする操作(`gh pr merge`)をしない。

## 最新にならない、競合している

- docker 以外の Dependabot の PR が競合している: Dependabot が再作成するのを1日待つ。競合が残っていれば、更新をマージした別の PR を作る
- Dependabot 以外の PR が競合している: その PR のブランチに main をマージして競合を解消する
- 競合していないのに最新にならない: ワークフロー Update PR Branches の実行を読む。`Create app token` の失敗は `keys-and-members.md` の「GitHub App の秘密鍵」
- 所有者が、最新になるのを待たずにマージしたいとき: 古いままマージすると main を壊すおそれがあることを伝える。それでも急ぐなら、所有者が Settings の Rulesets の `main` で `Require branches to be up to date` を無効にし、マージのあとすぐに有効に戻す。Claude は、有効に戻ったことを `gh api repos/{owner}/{repo}/rules/branches/main` で確認する

## マージを保留したい

自動マージは、解除しても再度有効になるので解除しない。

- bot、Dependabot、`keirekipro-ci` が作った PR: ラベル `pre-merge-check` を付ける。所有者が承認するまでマージされない
- 所有者のアカウントで作った PR: `gh pr ready <N> --undo` で下書きに戻す。所有者は自分の PR を承認できないので、`pre-merge-check` を付けない

## CodeQL の警告の却下

却下は所有者だけが行う。Claude は、誤検知と考える理由を会話にだけ書く。却下の画面のコメント欄、PR、Issue に理由を書かないよう、所有者にも伝える。誰でも閲覧できるためである。

1. 所有者に依頼する操作: `https://github.com/DogisRiki/KeirekiPro/security/code-scanning/<番号>` を開き、「Dismiss alert」を押し、理由を選んで却下する
2. 却下のあと10分ほどで `codeql-complete` が成功する。30分経過しても失敗のままなら、`gh run rerun <実行の番号> --failed` で再実行する

却下を取り消すときは、同じ画面で警告を再度開くよう依頼する。

## 脆弱性の指摘の取り下げ

`vuln-review` の結果を読むコマンドと、修正するか取り下げるかの判断方法は、`red-checks.md` の「`vuln-review` が失敗したときの扱い」にある。人が操作するときに間違えやすい点は、次のとおりである。

- 取り下げは、開発者なら誰でも、PR を作成した本人でも、自分の GitHub のアカウントで実行できる。bot のアカウントの操作は、CI が受け付けない
- 根拠のコメントが無いと、取り下げは、アプリのコードが1か所でも変わると無効になる。先に Claude が根拠のコメントを追加する
- 指摘の Issue の本文と根拠のコメントは書き換えない。書き換えると、取り下げが無効になる
- 取り消すときは、閉じた Issue を Reopen するか、`origin/existing` を外す
- Dependabot の PR とほかのリポジトリからの PR、レビューが3回で打ち切られた PR は、[Vulnerability Review CI](https://github.com/DogisRiki/KeirekiPro/actions/workflows/vuln-review-ci.yaml) の Run workflow で PR の番号を入力して実行するよう、開発者に依頼する。3回で打ち切られた PR では `again` にもチェックを付ける
- マージ先をあとから `main` に変更した PR で結果が出ないときは、コミットを追加するとレビューが実行される

残っている脆弱性は、非公開のリポジトリ `KeirekiPro-vuln-findings` の開いている Issue である。新しいセッションで `/start vuln-<Issue番号>` と送れば、Claude が修正する。マージのあと、リリースするまで脆弱性は本番に残るので、Issue のコメントに書かれた Terraform Apply か Production Release を所有者に依頼する。
