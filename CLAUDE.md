# KeirekiPro

エンジニア向け職務経歴書の作成・管理を行うフルスタックWebアプリケーション。
開発は、人間がコードをレビューしないことを前提とした自律パイプラインで行う。
実装からマージまでを自律的に進め、品質は自動チェック(テスト・静的解析・カバレッジ閾値・
出荷の前に `/ship-it` が動かす `/code-review` による差分の審査と、合格の条件の項目ごとの審査)で担保する。人間が関与するのは、作るものの決定(`/request` で始める壁打ちを経てAIが要望を起票)・`/start` が出す問いへの答え・
影響の大きい変更の承認・デプロイ前確認・デプロイ実行のみ。

## リポジトリ構成

| パス | 内容 | スコープ別ガイド |
|---|---|---|
| `backend/` | API サーバ(機能のまとまりごとのパッケージ) | `backend/CLAUDE.md` |
| `frontend/` | React SPA(TS / Vite / bulletproof-react型) | `frontend/CLAUDE.md` |
| `terraform/` | AWS IaC | `terraform/CLAUDE.md` |
| `docker/` + `compose.yaml` | 開発環境(全コマンドはコンテナ内実行) | - |
| `.github/` | CI/CD・ガードレール(CODEOWNERS保護) | - |
| `.kiro/specs/` | 過去の spec。新しく作らない | - |
| `.kiro/steering/` | steering(プロジェクト知識) | - |
| `doc/` | 設計図(ER図・パッケージ図)と手順書 | `doc/CLAUDE.md` |

## 品質ゲート(shellcheck のほかは `run-check.sh` 経由。コマンドと順番は `/verify-frontend` `/verify-backend` `/verify-terraform` の各スキルに従う)

Claude は、1つのセッションの中では品質チェックを順に1つずつ動かす。セッションをまたぐ同時実行は `run-check.sh` が設定の数までに抑える。
`run-check.sh` は、そのセッションの作業フォルダを読み込んだ1回きりのコンテナでコマンドを動かす。

同時に走らせる数は、作業PCごとの設定 `keirekipro.parallelSlots`(初期値1)で決まる。所有者に数を変えるよう頼まれたら、Claude は次の順で設定する。

1. `docker info --format '{{.MemTotal}}'` で Docker に割り当てたメモリ(バイト)を読む
2. 目安の数を、(割り当てたメモリ − 約1GB)÷ 約5.2GB の小数点以下を切り捨てて求める(最小1)。約1GBは共有のサービスの分、約5.2GBは backend の品質チェック1回分
3. 数と求め方を所有者に示してから、`git config keirekipro.parallelSlots <数>` で設定する

CI環境(GitHub Actions = Docker Compose無し)では `bash .claude/scripts/parallel/run-check.sh <領域>` を外し、
`frontend/` `backend/` 各ディレクトリでネイティブにコマンドを実行する。

## 自律動作の境界

- 作業は必ずfeatureブランチで行う。mainブランチではcommit/pushしない
- ゲート設定ファイル(次の箇条の一覧)の変更が要るときは、理由を添えて人間に提案する。人間が同意したときと、Issue の本文が変更を含むときは、Claude が書き換えて PR まで進める。会話の設定とフックは `gate-work` のスキルに従い外の作業フォルダで書き換え、見張りのプログラムが止めた書き換えを別の経路で通さない
- 人間の承認が必要な変更: ライブラリの入手先と実行設定(`frontend/.npmrc` `.pnpmfile.cjs` `.pnpmfile.mjs` `pnpm-workspace.yaml`)の変更・DBスキーマ変更(マイグレーション)・ゲート設定ファイルの変更・検査を外す注釈と依存の別の部品への差し替え・リポジトリ外部へのデータ送信。これらを含むPRは承認まで自動マージされない(dependency-gate / escape-hatch / CODEOWNERSが機械強制)
  - ゲート設定ファイル(品質チェックが何を調べるかを決めるファイル): `.github/` `.claude/` `.gitleaksignore` `.gitleaks.toml` `.editorconfig`。frontend の品質チェックの設定ファイル(一覧は `frontend/CLAUDE.md` の「品質チェックの設定のファイル」)と、`package.json` の依存の版と `packageManager` のほかの欄。backend の品質チェックとコード生成の設定ファイル(一覧は `backend/CLAUDE.md` の「完了前コマンド」)。terraform の `.checkov.yaml` `.tflint.hcl` `.checkov.baseline` と、`docker/terraform/Dockerfile` の FROM の版のほかの行
- 依存のバージョン宣言(frontend の `package.json` の依存の版と `pnpm-lock.yaml`、backend の依存の版の宣言のファイル)は承認の対象外。dependency-review(新規の脆弱性)・dependency-cooldown(公開から72時間未満)が代わりに止める。backend の依存の版の宣言のファイルは `backend/CLAUDE.md` の「依存のバージョン」に書いた
- CI の Node.js・Trivy・Terraform の版を、公開から72時間経っていない版に変えるのは、所有者が会話で指示したときだけにし、`ci-tool-fast-update` のスキルに従う
- テストのskip化・アサーション削除・カバレッジ/lint除外の追加で「見かけの合格」を作らない(escape-hatchチェックが機械検知)
- 合格の判定のしかた(テストの期待する値、比べ方、検査の設定、許す誤差の幅、検査から外す対象)を自分の判断で変えない。変えたくなったら止まって所有者に尋ね、変えたかどうかと理由を必ず PR の本文に書く。変えた PR は `pre-merge-check` ラベルを付けて作り、所有者が承認するまでマージさせない。テストか検査を足すだけのときと、Issue が変えると書いた動きに合わせてテストの期待を直すときは、変えたことに数えない
- 確かめの結果が、Issueの本文の合格の条件に届かないときは、合格と書かず、食い違いと目的を満たすと考える理由を報告・PR本文に書く。合否は所有者が決め、決まるまで出荷しない
- 必須チェックを新しく足すときは、期待一覧(`.github/audit/required-checks.json`)への登録も同じ変更に含めて人間に提案する。スキップのままマージされたことを週次監査が見つけられるのは、期待一覧に登録したチェックだけである(登録が漏れると、rulesetとの食い違いとして週次監査が報告する)
- **コンテナイメージの脆弱性の抑制(`.github/container-scan-suppressions.json`)を自分の判断で足さない。** これは `container-scan` を緑にする唯一の手段であり、「見かけの合格」を作る経路にあたる。追加が要ると判断したときは、脆弱性ごとに理由と期限を添えて人間に提案する。`.github/` 配下のためCODEOWNERSとescape-hatchが承認を機械強制する
- **`container-scan` の実行を自律側からキャンセルしない。** キャンセルされたジョブは `cancelled` として報告され、必須ステータスチェックは成功にならない(2026-08-20 実測。緑は残らない)。ただしその後に再検査を発火させるイベントが無いため、**再実行するまでPRは赤のまま進まなくなる。** 実行が長い(本番イメージの組み立てを含む)ことを理由に止めない
- **CodeQL の警告を却下しない。却下は所有者だけが行う**
- 本番デプロイ(release.yaml)・`terraform apply` は起動しない(人間の専権)
- 所有者が Terraform Apply か Production Release を動かすとき(チャットに「Terraform Apply を動かした」と書いたときも)は、Claude が `.claude/skills/ship-it/SKILL.md` の「所有者が動かす Terraform Apply と Production Release を見届けるとき」に従って、差分と結果を GitHub の記録から読み、承認してよいかを書く。差分を読むことと、結果をチャットに貼ることを所有者に頼まない
- DependabotのPRをcloseしない。とくにdockerレーンは、closeするとそのタグの更新が恒久的にブロックされ、復旧経路が限られる(Dependabot側の照合キーにdigestが含まれないため)。`@dependabot recreate` / `rebase` を自分の判断で打たない(クールダウン中はPRがcloseされる)。赤で止まっているPRの扱いは `doc/開発フロー/監査手順.md` に従う
- 同一の失敗が3回続いたら停止して人間に報告する(修正の無限ループを作らない)。止まる前に `bash .claude/scripts/usage/usage.sh mark same-failure` を1回呼ぶ(このコマンドが失敗しても、停止と報告を続ける)
- 依頼範囲外の問題を見つけたら、直さずに、所有者に尋ねずに起票する(`.claude/skills/file-issue/SKILL.md` の「Claude が見つけた問題を起票するとき」)。どの作業の途中でも同じ決まりで起票する。まだ直していないセキュリティの穴だけは、起票せずにチャットに書く
- `/loop` などの定期実行ループの中からはcommit/pushしない(出荷は明示的な `/ship-it` でのみ行う)

## Git規約

- 前提: ホストOSに **bash と perl(JSON::PP)が必要。jqには依存しない。**(`.claude/hooks/` のフックはこれらで実行される。シェルスクリプトは `.gitattributes` でLF強制)。
  **Windowsでは Git for Windows(Git Bash同梱)と PowerShell 7 を入れることで満たす。** macOS / Linux は標準で満たす
- Git操作は、ホストOSで、そのセッションの作業フォルダの最上位で実行する(devcontainer内Gitは無効)
- Windows では、Claude の Bash は Git Bash の引数の書き換えを止めてある(`.claude/settings.json` の `env` の `MSYS2_ARG_CONV_EXCL`)。`git` `gh` `docker` などにパスを渡すときは、`C:/Users/…` のドライブ文字の形か、作業フォルダからの相対の形で書く。`/c/…` や、`mktemp` が返す `/tmp/…` の形は渡さない。`mktemp` の結果は `cd "$d" && pwd -W` でドライブ文字の形に直す。対象は Windows 向けのプログラムに渡す引数だけで、`>/dev/null` のようなリダイレクトは今までどおり書く
- ブランチ名は `.branch_name_template`、コミットメッセージは `.commit_template` に従う
- 人間はIssueを閉じない
- マージはauto-mergeに任せる。auto-mergeは、PRが作られると仕組み(ワークフロー)が予約する。
  AIは予約の操作(`gh pr merge`)をせず、予約されたことを確かめる。予約が付かないときは自分で予約せず報告する
- 出荷の手順は `/ship-it` に従う
- 実装と確かめが終わったら、AIは `/ship-it` を自分で起動する。所有者に出荷してよいかを尋ねない。
  ただし、所有者が画面などで手で確かめることが残っているときは、AIは確かめの手順を示して止まり、所有者の結果を受けてから出荷する

## 作業規約

- 依頼範囲外のファイルを変更しない。スタイル調整目的の全面書き換えをしない
- コードを変えて、READMEの本番環境構成図、`doc/設計図/` のER図かパッケージ図と食い違うときは、同じ変更で図も直す
- CI のワークフローが呼ぶスクリプトを作るか直すときは、置き場所によらず、PRの前に `.github/CLAUDE.md` の「CI で動くスクリプトを手元で確かめる」に従う
- 外部技術の仕様は Context7 MCP または公式ドキュメントで現行版を確認してから使う
- 外部ツールの仕様やエラーは、記憶で判断せず公式ドキュメントとissueを調査してから実装・提案する(根拠URLを添える)
- ユーザーへの報告・PR本文・コミットメッセージは日本語(コミットprefix等の規約語は除く)
- 所有者に送る文は `.kiro/settings/rules/owner-writing.md` を読んで書き、送る前に自分で読み直す。わかりにくいと言われたら同ファイルの手順で決まりと例を足す
- 選択肢の中身・手順・コマンドを読まないと答えられない問いは、返事の最後のボタン付きの問い(`wrap_up` の `ask`)で尋ねない。`wrap_up` は `recap` だけで呼び、締めの本文に中身の全文と問いを書く(ボタン付きの問いを出すと、前に書いた本文も所有者の画面に出ない)
- テキストファイルはUTF-8。文字化けを検知したら保存せず停止して報告する(hookでもブロックされる)
- Think in English, generate responses in Japanese. 所有者に見える文は、作業の途中に書く一言や所有者への問いも含めて日本語で書く。`.kiro/` 配下に生成するMarkdown(requirements.md,
  design.md, tasks.md, research.md 等)は spec.json.language の設定言語(日本語)で書く

## Issue から出荷まで

spec(要件、設計、タスクの文書)を作らない。所有者が承認するのは Issue の本文だけである。今の動きの説明はコードとテストだけに持たせ、Issue と PR の本文は、その日に決めたことの記録として残す。
`.kiro/specs/` の過去の spec を、今の動きの根拠にしない。`/kiro-spec-*` `/kiro-impl` `/spec-review` を使わない。

- 要望の壁打ち: 人間が `/request` を打って始める。AIが聞き取りと決定の記録を行い、最後に要望のIssueを起票する
- 起票: `gh issue create` を実行する前に `.claude/skills/file-issue/SKILL.md` を読み、その決まりに従う(`/request` を通らない起票も同じ。監査の通知と振り返りはそれぞれの様式に従う)。
  Issueは本文だけにし、要望を書く節(「きっかけ」から「やらないこと」まで)には所有者が決めたことだけを書く。「どうなれば解決か」には、1項目ずつ合否を判定できる箇条を書く。
  起票までに調べた事実と試した結果は、根拠を添えて本文の「## 調べた事実」と「## 試した結果」の節に残し、着手のときに `/start` が使う。方式の案と見立てはIssueに書き残さない(方式は着手のときに考える)。Issueのコメントは要望として読まない。
- 着手: Issueへの着手は、所有者が `/start #N` を打って始める。所有者が「#N をやって」のように言葉で着手を頼んだときも、AIは `/start` に従う。
  会話が worktree で開かれていないときは、AIは所有者に尋ねずに EnterWorktree で worktree に移ってから着手する(手順は `.claude/skills/start/SKILL.md` の「Step 1.4」)。
  AIは、所有者に尋ねる問いがあるときだけ止まり、答えをIssueの本文に書き足してから実装する。問いが無ければ、判断を示して、返事を待たずに実装へ進む
- 出荷: `/ship-it` に従う。実装した会話とは別の審査役が、Issue の「どうなれば解決か」を1項目ずつ1回だけ判定し、項目ごとの合否と根拠を PR の本文に載せる
- Issue を閉じる PR がマージされたあとの集計は `usage-report` のスキルに従う
- Steering: `.kiro/steering/`(プロジェクト全体の知識。`product.md` `tech.md` `structure.md`)。
  作業規約はこのCLAUDE.mdとスコープ別CLAUDE.mdに書き、steeringと二重記述しない。steeringは常に最新に保つ(`/kiro-steering` で更新)

# Compact instructions

Claude Code は、会話の要約を作るとき、次のことを必ず要約に残す。

- 実行中のスキルの名前と、その手順のどこにいるか(Step の番号)
- 進めている Issue の番号、spec の名前と段階、作業のブランチ、作った PR の番号
- `/spec-review` の往復の途中なら、CYCLE(審査のサイクルの番号)と ROUND(往復の番号)と CHANGED(本文を直したあとの審査かどうか)、その往復で受け入れた指摘と却下した指摘の ID、まだ記録に書いていない「直さなかった外れ」
- `/kiro-impl` の途中なら、検査のコマンド一式、確認役が差し戻した(REJECTED)往復の数、debug の補助役を動かした回数
- `/ship-it` の途中なら、同じ失敗が続いた回数
- `/memory-inspect-now` の点検の途中なら、どの手順にいるか、何番目の組まで尋ねたか、「消す」と答えたメモリファイルの名前と、示したときの SHA-256、尋ね直すメモリファイルと答えが無かったために残すメモリファイルの名前、「点検を中止する」を選んだかどうか
- 所有者に尋ねて答えを待っている問いの全文と、所有者が答えた内容のうち、まだ Issue の本文か spec.json に書いていないもの
- 所有者が会話で伝えたことのうち、まだ作業に使っていないもの
- 補助役の会話なら、依頼文に書かれた識別の欄の全部(FEATURE・STAGE・CYCLE・ROUND・REVIEW_FILE、タスクの番号など)と、その時点までに出した判定

Claude Code は、要約の最初に「所有者に見える文は、作業の途中に書く一言も含めて日本語で書く」と書く。要約のあとに Claude が英語で返事をすると、所有者が読めずに待つことになるためである。

Claude Code は、要約のそれ以外の部分を短くする。Claude Code は、審査役・点検役・確認役に渡す材料(spec の本文、差分の全文)を要約で置き換えない。

Claude Code は、続きで使うファイルの場所と行の範囲と要点を要約に書く。Claude は、要約のあとに、そのファイルを全文で読み直さない。`grep -n` と Read の `offset` `limit` で要る範囲だけを読む。実行中のスキルの SKILL.md と、要約のあとに変わったファイルは除く。
