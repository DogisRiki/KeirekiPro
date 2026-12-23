# 赤になった検査の扱い

`/ship-it` の手順7の4の判定で、必須の検査 `dependency-cooldown` `vuln-review` `codeql-complete` のどれかが赤だったときに、Claude が、当たる検査の節を読む。
この文書の「手順1」から「手順8」、「Steps」、「Report」は、`.claude/skills/ship-it/SKILL.md` の番号と節を指す。「4の5」「4の6」「4の7」は、手順7の4の判定の番号を指す。

## `dependency-cooldown` の赤の見分け

4の判定で `dependency-cooldown` が赤のとき、Claude は、4の5に当てる前に、
次のコマンドを単独のコマンドとして実行し、PR に記録のコメントがあるかを見分ける。
記録のコメントは、`github-actions[bot]` が書き、本文に目印 `<!-- cooldown-exception-record kind=exception` を含むコメントである。

```bash
gh api --paginate repos/{owner}/{repo}/issues/<PR番号>/comments --jq '.[] | select(.user.login == "github-actions[bot]" and (.body | contains("<!-- cooldown-exception-record kind=exception"))) | .id'
```

`gh` の `--jq` は `gh` に組み込まれているので、このコマンドは jq の無い PC でも動く。
Claude は、`record-cooldown-exception.sh` を手元で動かさない。このスクリプトが使う `lib-notice-comment.sh` は、jq が無いと失敗するためである。
- **1行でも出た**: 記録のコメントがある。所有者が承認すれば緑になる赤なので、Claude は承認待ちのゲートの赤に数え、4の5に従う
- **何も出ずに終了コード 0 で終わった**: 記録のコメントが無い。72時間経っていない版で止めた赤で、所有者が承認しても緑にならないので、
  Claude は `dependency-cooldown` の赤について所有者に承認を求めない。
  承認待ちのゲートの検査のほかに必須の検査の赤があれば、Claude は先に4の6でその赤を直す。
  承認待ちのゲートの検査の赤は、所有者の承認でしか緑にならないので、Claude は直そうとしない。
  記録のコメントが無い `dependency-cooldown` の赤と、承認待ちのゲートの検査の赤だけが残ったら、Claude は次の3つを順に行い、見届けを終える。
  ほかの承認待ちのゲートの検査も赤のときは、Claude は、報告の「人間の承認」の行に、承認も待っていることを書く
  1. `gh pr checks <PR番号> --required --json name,link` で `dependency-cooldown` の `link` を読み、
     URL の `/actions/runs/<実行の番号>/` から実行の番号を取る
  2. `gh run view <実行の番号> --log-failed` で、`72時間の待ちで止めた部品:` を含む行を読む。
     スクリプトは `::error::` の行として出すが、ログでは行の頭が `##[error]` になっている。
     1つの行が、止めた部品1つの名前と版と理由と入るようになる時刻を持つ
  3. 止めた部品ごとに、名前と版と理由と入るようになる時刻を報告に書く。入るようになる時刻が「入らない」の部品は、
     悪意のある部品の一覧に載った版なので、マージしてはいけないことを書く。
     `72時間の待ちで止めた部品:` を含む行が1つも無いときは、`dependency-cooldown` は止めた部品を判定する前に赤で終わっている。
     外部のサービスに問い合わせられなかったときなどで、時刻を待たずに再実行すれば通ることがある。
     このとき、Claude は72時間の待ちに数えない。Claude は、ログの `##[error]` で始まる行をすべて報告に書き、
     見届けを終えた理由を「dependency-cooldown が止めた部品を出さずに赤で終わった」にする
- **0 以外の終了コードで終わった**: 記録のコメントを読めなかった。Claude は承認待ちに数えない。
  Claude は、記録のコメントを読めなかったことを報告に書いて、見届けを終える

## `vuln-review` の赤の扱い

4の6で `vuln-review` が赤のとき、CI の Claude の審査で指摘があったか、審査が済まなかった。
検査の赤の文とログは、指摘の中身も、指摘があったかどうかも示さない。指摘は、非公開のリポジトリ `KeirekiPro-vuln-findings` の `prs/<PR番号>.md` にだけある。
Claude は、所有者に尋ねずに、次の順に進む。
1. Claude は、`gh pr checks <PR番号> --required --json name,link` で `vuln-review` の `link` を読み、そこから実行の番号を読んで、`gh run view <実行の番号> --log` を単独のコマンドとして実行する
2. ログに「Claude を使えなかったので、結果を書きません」の行があるときは、使用量の上限などで審査が済まなかった。
   Claude は、`gh run rerun <実行の番号> --failed` を単独のコマンドとして実行して検査を動かし直し、手順7の2の検査の見届けに戻る。同じ実行を動かし直すのは1回までとする
3. そのほかの赤のときは、Claude は、`vuln-review` が赤のままであることを報告に書いて見届けを終える。
   所有者が、非公開のリポジトリの指摘を読むか、ワークフロー Vulnerability Review CI を PR の番号で動かす。アプリのコードを変えた、ほかのリポジトリのブランチの PR と Dependabot の PR は、検査の中では審査できないので、この形で赤になる
4. Claude は、`vuln-review` の赤を、検査の設定を変えて通そうとしない。Claude は、ワークフロー Vulnerability Review CI を自分の判断で動かさない

## `codeql-complete` の赤の扱い

4の6で `codeql-complete` が赤のとき、Claude は、次の2つを単独のコマンドとして順に実行し、赤の理由を読む。
1. `gh pr checks <PR番号> --required --json name,link` で `codeql-complete` の `link` を読み、
   URL の `/actions/runs/<実行の番号>/` から実行の番号を取る
2. `gh run view <実行の番号> --log-failed` で、失敗したステップの出力を読む

- **「重さが中以上の CodeQL の警告が <数> 件あります」の行がある**: PR が警告を持ち込んだ。その行の前の行が、警告の番号と重さを1行に1つずつ持つ。
  Claude は、警告ごとに `gh api repos/{owner}/{repo}/code-scanning/alerts/<番号>` で、警告の場所と規則と説明を読む。
  PR の注記は、警告の場所が PR の差分の外にあると出ないので、Claude は注記に頼らない。
  Claude は、脆弱性を直すコードを同じ PR に足し、手順4の形で push して手順7の1に戻る
- **読んだ警告を、Claude が誤検知だと判断した**: Claude は、PR を止めたまま、警告の番号と場所と理由を Claude Code の会話の返事に書いて会話の相手に示し、4の7に進む。
  Claude は、その理由を、PR の本文とコメント、Issue の本文とコメント、コミットのメッセージのような、誰でも読める場所に書かない。
  まだ直していない脆弱性の場所と中身が、攻撃の手がかりとして公開されるためである。
  会話の相手が所有者でないときは、Claude は、同じ返事に、会話の相手が所有者へ警告の却下を頼むことと、頼むときに誰でも読める場所を使わないことを書く。
  会話の始めにフックが渡した文に `会話の相手: 所有者` があれば、会話の相手は所有者である。所有者は、自分の PC のリポジトリで
  `git config keirekipro.owner true` を1回打つと、この文が渡るようになる。文が無ければ、Claude は、会話の相手を所有者でないものとして扱う。
  所有者が却下すると、`codeql-recheck.yaml` が10分ほどで `codeql-complete` を動かし直す
- **「判定不能」を含む行がある**: `check-codeql-pr-alerts.sh` が、警告の一覧を API で読めなかった。
  Claude は `gh run rerun <実行の番号> --failed` で失敗したジョブを動かし直し、手順7の1に戻る。
  Claude は、最初の判定不能の赤を1回目に数え、手順7の「同じ失敗が3回続いたとき」の数に入れる
- **上のどれにも当たらない**: 診断のジョブか、`codeql-complete` の中の段が、ほかの理由で失敗した。
  たとえば、言語を見つけるジョブか、診断するジョブか、結果を送るジョブか、`codeql-complete` の中のテストが失敗したときや、
  `check-codeql-pr-alerts.sh` が CODEOWNERS から所有者を読めなかったときである。
  Claude は、ほかの赤と同じく、失敗したステップの出力から原因を読み、4の6のとおりに直す

Claude は、CodeQL の警告を却下しない。却下は所有者だけが行う。
Claude は、診断の結果を自分で送る API(`code-scanning/sarifs`)と、検査の結果を作る API(`check-runs` への POST)と、
コードスキャンの解析を消す API(`code-scanning/analyses` への DELETE)を呼ばない。
これらの API を呼ぶと、警告を数える `codeql-complete` の結論を偽れるためである
