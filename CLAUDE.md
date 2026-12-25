# KeirekiPro

エンジニア向け職務経歴書の作成・管理を行うフルスタックWebアプリケーション。
開発は、人間がコードをレビューしないことを前提とした自律パイプラインで行う。
実装からマージまでを自律的に進め、品質は自動チェック(テスト・静的解析・カバレッジ閾値・
PR を作る前に `/ship-it` が行う、差分と合格の条件とコメントのレビュー)で担保する。人間が関与するのは、作るものの決定(`/request` で始める壁打ちを経てAIが要望を起票)・`/start` が出す問いと方針への答え・
影響の大きい変更の承認・デプロイ前確認・デプロイ実行のみ。

## リポジトリ構成

| パス | 内容 | スコープ別ガイド |
|---|---|---|
| `backend/` | API サーバ(機能のまとまりごとのパッケージ) | `backend/CLAUDE.md` |
| `frontend/` | React SPA(TS / Vite / bulletproof-react型) | `frontend/CLAUDE.md` |
| `terraform/` | AWS IaC | `terraform/CLAUDE.md` |
| `docker/` + `compose.yaml` | 開発環境(全コマンドはコンテナ内実行) | - |
| `.github/` | CI/CD・ガードレール(CODEOWNERSが一部を保護) | `.github/CLAUDE.md` |
| `.kiro/steering/` | steering(プロジェクト知識) | - |
| `doc/` | 設計図(ER図・パッケージ図)と手順書 | `doc/CLAUDE.md` |

## 品質ゲート(shellcheck のほかは `run-check.sh` 経由。コマンドと順番は `/verify-frontend` `/verify-backend` `/verify-terraform` の各スキルに従う)

Claude は、1つのセッションの中では品質チェックを順に1つずつ動かす。セッションをまたぐ同時実行は `run-check.sh` が設定の数までに抑える。
`run-check.sh` は、そのセッションの worktree を読み込んだ1回きりのコンテナでコマンドを動かす。

同時に実行する数は、作業PCごとの設定 `keirekipro.parallelSlots`(初期値1)で決まる。所有者に数を変えるよう頼まれたら、Claude は次の順で設定する。

1. `docker info --format '{{.MemTotal}}'` で Docker に割り当てたメモリ(バイト)を読む
2. 目安の数を、(割り当てたメモリ − 約1GB)÷ 約5.2GB の小数点以下を切り捨てて求める(最小1)。約1GBは共有のサービスの分、約5.2GBは backend の品質チェック1回分
3. 数と求め方を所有者に示してから、`git config keirekipro.parallelSlots <数>` で設定する

CI環境(GitHub Actions = Docker Compose無し)では `bash .claude/scripts/parallel/run-check.sh <領域>` を外し、
`frontend/` `backend/` 各ディレクトリでネイティブにコマンドを実行する。

## 自律動作の境界

- 作業は必ずfeatureブランチで行う。mainブランチではcommit/pushしない
- 着手した Issue にゲート設定ファイル(次の箇条の一覧)の変更が要るときは、Claude は、人間に尋ねないで書き換え、PR まで進める。必須の検査、レビュー担当の AI、フック、gate-guard のプログラムが今は止めている変更か操作を通すようになる変更だけは、理由を添えて人間に尋ね、同意を得てから書き換える(見分け方は `/start` の Step 5 の3)。Issue の本文が、そのようにゆるめると書いているときは尋ねない。Claude Code の設定とフックは `gate-work` のスキルに従い gate-work 用の worktree で書き換え、gate-guard のプログラムが止めた書き換えを別の方法で通さない
- 人間の承認が必要な変更: ライブラリの入手先と実行設定(`frontend/.npmrc` `.pnpmfile.cjs` `.pnpmfile.mjs` `pnpm-workspace.yaml`)の変更・DBスキーマ変更(マイグレーション)・ゲート設定ファイルの変更(スキル、フック、ワークフロー、スクリプトは、下の箇条に書いた場合だけ)・検査を外す注釈と依存の別のライブラリへの差し替え・リポジトリ外部へのデータ送信。これらを含むPRは承認まで自動マージされない(dependency-gate / escape-hatch / gate-weakening / CODEOWNERSが機械強制)
  - ゲート設定ファイル(品質チェックが何を調べるかを決めるファイル): `.github/` `.claude/` `.gitleaksignore` `.gitleaks.toml` `.editorconfig`。frontend の品質チェックの設定ファイル(一覧は `frontend/CLAUDE.md` の「品質チェックの設定のファイル」)と、`package.json` の依存のバージョンと `packageManager` のほかの項目。backend の品質チェックとコード生成の設定ファイル(一覧は `backend/CLAUDE.md` の「完了前コマンド」)。terraform の `.checkov.yaml` `.tflint.hcl` `.checkov.baseline` と、`docker/terraform/Dockerfile` の FROM のバージョンのほかの行
  - スキル(`.claude/skills/`)、フック(`.claude/hooks/`)、ワークフロー(`.github/workflows/` `.github/actions/`)、スクリプト(`.github/scripts/` `.claude/scripts/`)を変える PR は、必須の検査 `gate-weakening` が、検査を弱める変更も、外と通信するか GitHub に書く行の追加も見つけなければ、所有者の承認なしでマージされる。次の PR には、所有者の承認が要る。週1回の振り返りの PR。`.github/` と `.claude/` のほかのファイル(`settings.json`、`agents/`、`.github/audit/` など)を変える PR。本番に出すワークフロー、合否か承認が要るかを決めるワークフローとスクリプト、書き換えの gate-guard のプログラムを変える PR(一覧は `.github/CODEOWNERS`)。今は使っていない外部のアクションか、その別のコミットを足す PR。Claude は、`gate-weakening` の失敗を消すために、変更を小さく分けたり、書き方だけを変えたりしない
- 依存のバージョン宣言(frontend の `package.json` の依存のバージョンと `pnpm-lock.yaml`、backend の依存のバージョンの宣言のファイル)は承認の対象外。dependency-review(新規の脆弱性)・dependency-cooldown(公開から72時間未満)が代わりに止める。backend の依存のバージョンの宣言のファイルは `backend/CLAUDE.md` の「依存のバージョン」に書いた
- CI の Node.js・Trivy・Terraform のバージョンを、公開から72時間経っていないバージョンに変えるのは、所有者が会話で指示したときだけにし、`ci-tool-fast-update` のスキルに従う
- テストのskip化・アサーション削除・カバレッジ/lint除外の追加で「見かけの合格」を作らない(escape-hatchチェックが機械検知)
- 合格の判定のしかた(テストの期待する値、比べ方、検査の設定、許す誤差の幅、検査から外す対象)は、変えずに済む直し方が無いときだけ変える。変えてよいかを所有者に尋ねず、変えたかどうかと理由を必ず PR の本文に書く。不具合を見逃しやすくなるかは `/ship-it` のレビュー担当の AI が判定し、見逃しやすくなると判定された箇所を直すまで PR を作らない。レビュー担当の AI の判定は、検査やレビューの基準をゆるめる変更に要る人間の同意と、必須の検査が求める所有者の承認の代わりにならない。テストか検査を足すだけのときと、Issue が変えると書いた動きに合わせてテストの期待を直すときは、変えたことに数えない
- 確認の結果が、Issueの本文の合格の条件に届かないときは、合格と書かず、食い違いと目的を満たすと考える理由を報告・PR本文に書く。合否は所有者が決め、決まるまで PR を作らない
- 必須チェックを新しく足すときは、期待一覧(`.github/audit/required-checks.json`)への登録も同じ変更に含める。ruleset への登録は所有者の作業として PR の本文に書く。スキップのままマージされたことを週次監査が見つけられるのは、期待一覧に登録したチェックだけである(登録が漏れると、rulesetとの食い違いとして週次監査が報告する)
- **コンテナイメージの脆弱性の抑制(`.github/container-scan-suppressions.json`)を自分の判断で足さない。** これは `container-scan` を成功にする唯一の手段であり、「見かけの合格」を作る方法にあたる。追加が要ると判断したときは、脆弱性ごとに理由と期限を添えて人間に提案する。`.github/` 配下のためCODEOWNERSとescape-hatchが承認を機械強制する
- **`container-scan` の実行を自律側からキャンセルしない。** キャンセルされたジョブは `cancelled` として報告され、必須ステータスチェックは成功にならない(2026-08-20 実測。成功は残らない)。ただしその後に再検査を実行するイベントが無いため、**再実行するまでPRは失敗のまま進まなくなる。** 実行が長い(本番イメージのビルドを含む)ことを理由に止めない
- **CodeQL の警告を却下しない。却下は所有者だけが行う**
- 本番デプロイ(release.yaml)・`terraform apply` は起動しない(人間の専権)
- 所有者が Terraform Apply か Production Release を動かすとき(チャットに「Terraform Apply を動かした」と書いたときも)は、Claude が `.claude/skills/ship-it/terraform-and-release.md` に従って、差分と結果を GitHub の記録から読み、承認してよいかを書く。差分を読むことと、結果をチャットに貼ることを所有者に頼まない
- DependabotのPRをcloseしない。とくにdockerレーンは、closeするとそのタグの更新が恒久的にブロックされ、復旧の方法が限られる(Dependabot側の照合キーにdigestが含まれないため)。`@dependabot recreate` / `rebase` を自分の判断で実行しない(クールダウン中はPRがcloseされる)。失敗で止まっているPRの扱いは `.claude/skills/audit/stuck-prs.md` に従う
- 同一の失敗が3回続いたら停止して人間に報告する(修正の無限ループを作らない)
- 依頼範囲外の問題を見つけたら、直さず、所有者に尋ねず起票する(`.claude/skills/file-issue/SKILL.md` の「Claude が見つけた問題を起票するとき」)。まだ直していない脆弱性は、公開の場所に書かず、同ファイルの「脆弱性を起票するとき」に従う
- `/loop` などの定期実行ループの中からはcommit/pushしない(PR を作るのは明示的な `/ship-it` でのみ行う)

## Git規約

- 前提: ホストOSに **bash と perl(JSON::PP)が必要。jqには依存しない。**(`.claude/hooks/` のフックはこれらで実行される。シェルスクリプトは `.gitattributes` でLF強制)。
  **Windowsでは Git for Windows(Git Bash同梱)と PowerShell 7 を入れることで満たす。** macOS / Linux は標準で満たす
- Git操作は、ホストOSで、そのセッションの worktree の最上位で実行する
- Windows では、Claude の Bash は Git Bash の引数の書き換えを止めてある(`.claude/settings.json` の `env` の `MSYS2_ARG_CONV_EXCL`)。`git` `gh` `docker` などにパスを渡すときは、`C:/Users/…` のドライブ文字の形か、worktree からの相対の形で書く。`/c/…` や、`mktemp` が返す `/tmp/…` の形は渡さない。`mktemp` の結果は `cd "$d" && pwd -W` でドライブ文字の形に直す。対象は Windows 向けのプログラムに渡す引数だけで、`>/dev/null` のようなリダイレクトは今までどおり書く
- ブランチ名は `.branch_name_template`、コミットメッセージは `.commit_template` に従う
- 人間はこのリポジトリのIssueを閉じない
- マージはauto-mergeに任せる。auto-mergeは、PRが作られると GitHub Actions のワークフローが有効にする。
  AIは自分で有効にせず(`gh pr merge` を実行しない)、有効になったことを確かめる。有効にならないときは報告する
- 実装と確認が終わったら、AIは `/ship-it` を自分で起動する。所有者に PR を作ってよいかを尋ねない。
  ただし、所有者が画面などで手で確かめることが残っているときは、AIは確認の手順を示して止まり、所有者の結果を受けてから PR を作ってマージまで進める

## 作業規約

- 依頼範囲外のファイルを変更しない。スタイル調整目的の全面書き換えをしない
- シークレット(`docker/localstack/.env.local` の値、トークン、API キー、秘密鍵)を会話に出さない。フック `.claude/hooks/hide-secrets.pl` が、値を出すコマンドを止め、出力の値を伏せる。
  止められた値と伏せられた値を、別の方法で読まない。失敗したコマンドの出力と、`.env.local` に無い値は、フックでは伏せられない。値が会話に出たときは、所有者に項目の名前を伝え、値の作り直しを頼む
- コードを変えて、READMEの本番環境構成図、`doc/設計図/` のER図かパッケージ図と食い違うときは、同じ変更で図も直す
- CI のワークフローが呼ぶスクリプトを作るか直すときは、置き場所によらず、PRの前に `.github/CLAUDE.md` の「CI で動くスクリプトをローカルで確かめる」に従う
- 開発の仕組み(API キー、秘密鍵、権限、手順書、スクリプト)は、複数の開発者が Windows・macOS・Linux で使うことを前提に作る。所有者1人と PC 1台の事情を前提にしない(#489 ですべて作り直した)
- 調査か案を頼まれ、何を良くするための依頼かが所有者の文に書かれていないときは、Claude は、その依頼を何通りにも読める依頼として扱う。サブエージェントの起動や多くのファイルの読み込みのような大がかりな調査を始める前に、何を良くする依頼と理解したかを、例を1つ付けて所有者に示し、合っているかを尋ねて止まる。Claude が推し量った目的は、書かれていることに数えない。事実を尋ねる問いと、目的が書いてある依頼では、尋ねずに進める
- コードのコメント(テスト、スクリプト、設定のファイルも含む)は、次の決まりで書く
  - 書くもの: そう作った理由、外の仕組みの制約、間違えやすい注意、名前と型から分からない値の意味、正規表現や複雑な計算が何をするか、Go で大文字で始まる名前の説明、スクリプトの冒頭の使い方と終了コードの意味、自明でない関数の使い方
  - 書かないもの: 名前やコードを読めば分かる説明と、処理の手順の言い換え(Go で大文字で始まる名前の説明は除く)。変更の経緯と、作業した日付。Issue と PR の番号(理由を短く書ききれず、読む人が Issue を見る必要があるときは除く)
  - TypeScript では、ほかのファイルから使える名前の説明も、名前と型から分かることだけなら書かない
- 外部技術の仕様は Context7 MCP または公式ドキュメントで現行バージョンを確認してから使う
- 外部ツールの仕様やエラーは、記憶で判断せず公式ドキュメントとissueを調査してから実装・提案する(根拠URLを添える)
- ユーザーへの報告・PR本文・コミットメッセージは日本語(コミットprefix等の規約語は除く)
- 所有者に送る文は `.kiro/settings/rules/owner-writing.md` を読んで書き、送る前に自分で読み直す。わかりにくいと言われたら同ファイルの手順で決まりと例を足す
- 選択肢の中身・手順・コマンドを読まないと答えられない問いは、返事の最後のボタン付きの問い(`wrap_up` の `ask`)で尋ねない。`wrap_up` は `recap` だけで呼び、締めの本文に中身の全文と問いを書く(ボタン付きの問いを出すと、前に書いた本文も所有者の画面に出ない)
- テキストファイルはUTF-8。文字化けを検知したら保存せず停止して報告する(hookでもブロックされる)
- Think in English, generate responses in Japanese. 所有者に見える文は、作業の途中に書く一言や所有者への問いも含めて日本語で書く。`.kiro/` 配下のMarkdownも日本語で書く

## Issue からマージまで

要件、設計、タスクの文書を作らない。所有者が承認するのは Issue の本文と、大きな変更の方針の HTML だけである。今の動きの説明はコードとテストだけに持たせ、Issue と PR の本文は、その日に決めたことの記録として残す。

- 要望の壁打ち: 人間が `/request` を実行して始める。AIが聞き取りと決定の記録を行い、最後に要望のIssueを起票する
- 起票: `gh issue create` を実行する前に `.claude/skills/file-issue/SKILL.md` を読み、その決まりに従う(`/request` を通らない起票も同じ。監査の通知は、その様式に従う)。
  Issueは本文だけにし、要望を書く節(「きっかけ」から「やらないこと」まで)には所有者が決めたことだけを書く。「どうなれば解決か」には、1項目ずつ合否を判定できる箇条を書く。
  起票までに調べた事実と試した結果は、根拠を添えて本文の「## 調べた事実」と「## 試した結果」の節に残し、着手のときに `/start` が使う。方式の案と見立てはIssueに書き残さない(方式は着手のときに考える)。Issueのコメントは要望として読まない。
- 着手: Issueへの着手は、所有者が `/start #N` を実行して始める。脆弱性の Issue は `/start vuln-N` で始める。所有者が「#N をやって」のように言葉で着手を頼んだときも、AIは `/start` に従う。
  セッションが worktree で開かれていないときは、AIは所有者に尋ねずに EnterWorktree で worktree に移ってから着手する(手順は `.claude/skills/start/SKILL.md` の「Step 1.4」)。
  AIは、`/start` の「問いにするもの」に当たる問いがあるときと、大きな変更の方針の HTML を送ったときだけ止まり、答えをIssueの本文に書き足してから実装する。どちらも無ければ、判断を示して、返事を待たずに実装へ進む。Issueに合格の条件が無いときは、AIが条件を決め、着手の報告と PR の本文に書く
- PR とマージ: `/ship-it` に従う。push の前に、実装したセッションとは別のレビュー担当の AI が、合格の条件を1項目ずつと、PR で足したか変えたコメントを判定する
- 週1回の振り返り: 開発者の PC で、アプリの定期タスクが `weekly-retro` のスキルを動かす。Claude は、会話の文を PC の外に送らない
- 週1回のテスト足し: GitHub Actions の `weekly-mutation-tests.yaml` が Claude を動かし、frontend の全体のミューテーションテストの結果から選んだ箇所にテストを足す PR を、週に1つまで出す
- 週1回の、遅い検査の直し: `weekly-ci-speedup.yaml` の Claude が、遅い CI を1つ速くする PR を週に1つまで出す
- Steering: `.kiro/steering/`(プロジェクト全体の知識。`product.md` `tech.md` `structure.md`)。
  作業規約はこのCLAUDE.mdとスコープ別CLAUDE.mdに書き、steeringと二重記述しない。steeringは常に最新に保つ(`/kiro-steering` で更新)

# Compact instructions

Claude Code は、会話の要約を作るとき、次のことを必ず要約に残す。

- 実行中のスキルの名前と、その手順のどこにいるか(Step の番号)
- 進めている Issue の番号、作業のブランチ、作った PR の番号
- `/ship-it` の途中なら、同じ失敗が続いた回数
- `/memory-inspect-now` の点検の途中なら、どの手順にいるか、何番目の組まで尋ねたか、「消す」と答えたメモリファイルの名前と、示したときの SHA-256、尋ね直すメモリファイルと答えが無かったために残すメモリファイルの名前、「点検を中止する」を選んだかどうか
- 所有者に尋ねて答えを待っている問いの全文と、所有者が答えた内容のうち、まだ Issue の本文に書いていないもの
- 所有者が会話で伝えたことのうち、まだ作業に使っていないもの
- サブエージェントのセッションなら、プロンプトに書かれた識別の項目の全部(REVIEW_ID など)と、その時点までに出した判定

Claude Code は、要約の最初に「所有者に見える文は、作業の途中に書く一言も含めて日本語で書く」と書く。要約のあとに Claude が英語で返事をすると、所有者が読めずに待つことになるためである。

Claude Code は、要約のそれ以外の部分を短くする。Claude Code は、レビュー担当の AI に渡す資料(Issue の「どうなれば解決か」、差分の全文)を要約で置き換えない。

Claude Code は、続きで使うファイルの場所と行の範囲と要点を要約に書く。Claude は、要約のあとに、そのファイルを全文で読み直さない。`grep -n` と Read の `offset` `limit` で要る範囲だけを読む。実行中のスキルの SKILL.md と、要約のあとに変わったファイルは除く。
