# 止まっている PR を進める

1. `gh pr view <N> --json state,isDraft,author,headRefName,labels,mergeable,mergeStateStatus,autoMergeRequest,reviewDecision,comments` と `gh pr checks <N> --required --json name,state,link` を読む
2. 当たる行のとおりにする。いくつも当たるときは、上の行から片付ける

| PR の状態 | すること |
|---|---|
| `dependency-cooldown` が失敗 | 下の「72時間の待ちで失敗している」 |
| `vuln-review` `codeql-complete` が失敗 | `.claude/skills/ship-it/red-checks.md` の当たる節に従う。その文書の「確認を終える」は、ここでは「報告に書いて終える」と読む |
| 承認を待つ検査(`escape-hatch` `dependency-gate` `pre-merge-check` `dependency-cooldown` `gate-weakening` `checks-ran`)だけが失敗 | `approval.md` のとおりに読み、承認してよいかを所有者に伝える |
| ほかの検査が失敗で、Dependabot の PR | 下の「Dependabot の PR」 |
| ほかの検査が失敗で、ほかの PR | 検査の記録から原因を読み、その PR のブランチで直す。ほかのセッションが作業中なら、手を出さずに報告に書く |
| 検査がキャンセルされた | `gh run rerun <実行の番号>`。動かし直すまでマージされない。`container-scan` を自分でキャンセルしない |
| main とぶつかっている | 下の「最新にならない、ぶつかっている」 |
| main より古い | 検査が通った PR は自動で最新になる。検査が終わるのを待つ |
| 全部成功で、`autoMergeRequest` が無い | 下の「成功しているのにマージされない」 |
| 下書き | 意図して保留した PR かを PR の本文とコメントで確かめ、分からなければ所有者に尋ねる |

## 72時間の待ちで失敗している

`.claude/skills/ship-it/red-checks.md` の「`dependency-cooldown` の失敗の見分け」のコマンドで、記録のコメントがあるかと、止めたライブラリの行を読む。その節の「確認を終える」には従わず、次のとおりにする。

- 記録のコメントがある: 所有者が承認すれば成功する。`approval.md` のとおりに読み、承認してよいかを伝える
- 「入るようになる時刻」が「入らない」のライブラリがある: 悪意のあるライブラリとして公表されたバージョンである。マージせず、動かし直さず、そのライブラリを外すか別のバージョンに替える
- 止めたライブラリの時刻がすべて過ぎている: `gh run rerun <実行の番号> --failed` で動かし直し、成功することを確かめる
- まだ過ぎていない: いちばん遅い時刻を報告に書く。Dependabot のほかの PR で、待たなくてよい古いバージョンがあれば、そのバージョンに替える
- 止めたライブラリの行が無い(外部のサービスに問い合わせられなかったときなど): `gh run rerun <実行の番号> --failed` で動かし直す。もう一度同じ理由で失敗なら、原因を調べて直す

## Dependabot の PR

閉じない。閉じると、そのライブラリの更新が届かなくなることがある。閉じられてしまった PR は、ブランチを戻して Reopen し、`@dependabot recreate` を付けてよいかを開発者に尋ねる。

- 検査が失敗で終わってから1時間以内なら、待つ。ワークフロー claude-auto-fix が、検査を動かし直すか、直す PR を作るためである
- `escape-hatch` の「Check workflow lockfile」が失敗: 承認してはいけない。lockfile の食い違いを調べる
- docker の PR が `container-scan` で失敗: 新しいベースイメージの公開から3日以上経ってから、`@dependabot recreate` を付けてよいかを開発者に尋ねる。3日より前に付けると、Dependabot が PR を閉じる。待てないときだけ、`approval.md` の「脆弱性の抑制」の3つの条件を調べ、満たしていれば案を所有者に示す
- docker の PR を最新にするときは `gh pr update-branch <N>` を使う
- ほかの失敗: ワークフロー Claude Auto Fix の、検査が失敗で終わったあとの実行の記録から、`dependabot <N>` を含む行を探す

  | 行 | すること |
  |---|---|
  | 検査を動かし直した、起動した | 終わるのを待つ |
  | 起動しなかった(検査の記録を読めない) | 数時間待つ。同じ行が続けば、原因を直す |
  | 起動しなかった(ほかの理由)、行が無い | 失敗の原因を自分で調べ、直す PR を作る。直す PR がマージされたら、1日待つ |

- tflint と Go のモジュールの PR は、公開から72時間経つまで成功でもマージされない。過ぎると毎日10時37分ごろに有効になる。過ぎても有効にならないときは、「このPRの自動マージを予約していません。」のコメントの「理由」と、ワークフロー Dependabot Auto Merge の毎日の実行を読む
  - 公開日時か Go の索引を読めなかった: 数日続いていれば、原因を直す
  - 中身の指紋(digest)だけが変わっている: 配布元が同じバージョンの名前で中身を差し替えた理由を調べ、マージしてよいかを所有者に伝える。このPRは自動ではマージされない

## 成功しているのにマージされない

1. 承認が要る PR なら、`approval.md`
2. ワークフローの最新の実行を読む。Dependabot の PR は Dependabot Auto Merge、ほかの PR は Auto Merge。失敗と途絶えは `notices.md` の「定期の実行」のとおりに片付ける
3. ラベル `pre-merge-check` が付いていれば、所有者が画面を確かめるのを待っている

Claude は、自動マージを有効にする操作(`gh pr merge`)をしない。

## 最新にならない、ぶつかっている

- docker のほかの Dependabot の PR がぶつかっている: Dependabot が作り直すのを1日待つ。残っていれば、更新をマージした別の PR を作る
- ほかの PR がぶつかっている: その PR のブランチに main をマージして直す
- ぶつかっていないのに最新にならない: ワークフロー Update PR Branches の実行を読む。`Create app token` の失敗は `keys-and-members.md` の「GitHub App の秘密鍵」
- 所有者が、最新になるのを待たずにマージしたいとき: 古いままマージすると main を壊すおそれがあることを伝える。それでも急ぐなら、所有者が Settings の Rulesets の `main` で `Require branches to be up to date` を外し、マージのあとすぐに戻す。Claude は、戻ったことを `gh api repos/{owner}/{repo}/rules/branches/main` で確かめる

## マージを保留したい

自動マージは、外しても付け直されるので外さない。

- bot、Dependabot、`keirekipro-ci` が作った PR: ラベル `pre-merge-check` を付ける。所有者が承認するまでマージされない
- 所有者のアカウントで作った PR: `gh pr ready <N> --undo` で下書きに戻す。所有者は自分の PR を承認できないので、`pre-merge-check` を付けない

## CodeQL の警告の却下

却下は所有者だけが行う。Claude は、誤検知と考える理由を会話にだけ書く。却下の画面のコメント欄、PR、Issue に理由を書かないよう、所有者にも伝える。誰でも読めるためである。

1. 所有者に頼む操作: `https://github.com/DogisRiki/KeirekiPro/security/code-scanning/<番号>` を開き、「Dismiss alert」を押し、理由を選んで却下する
2. 却下のあと10分ほどで `codeql-complete` が成功する。30分たっても失敗なら、`gh run rerun <実行の番号> --failed` で動かし直す

却下を取り消すときは、同じ画面で警告を開き直すよう頼む。

## 脆弱性の指摘の取り下げ

`vuln-review` の結果を読むコマンドと、直すか取り下げるかの決め方は、`red-checks.md` の「`vuln-review` が失敗したときの扱い」にある。人の操作で間違えやすいことは次のとおり。

- 取り下げは、開発者なら誰でも、PR を出した本人でも、自分の GitHub のアカウントでできる。bot のアカウントの操作は、CI が受け付けない
- 根拠のコメントが無いと、取り下げは、アプリのコードが1か所でも変わるまでしか効かない。先に Claude が根拠を付ける
- 指摘の Issue の本文と根拠のコメントは書き換えない。書き換えると、取り下げが効かなくなる
- 取り消すときは、閉じた Issue を Reopen するか、`origin/existing` を外す
- Dependabot の PR とほかのリポジトリからの PR、レビューを3回でやめた PR は、[Vulnerability Review CI](https://github.com/DogisRiki/KeirekiPro/actions/workflows/vuln-review-ci.yaml) の Run workflow で PR の番号を入れて動かすよう、開発者に頼む。3回でやめた PR では `again` にもチェックを付ける
- 向き先をあとから `main` に変えた PR で結果が出ないときは、コミットを足すと動く

残っている脆弱性は、非公開のリポジトリ `KeirekiPro-vuln-findings` の開いている Issue である。新しいセッションで `/start vuln-<Issue番号>` と送れば、Claude が直す。マージのあと、本番に出すまで本番には残るので、Issue のコメントに書かれた Terraform Apply か Production Release を所有者に頼む。
