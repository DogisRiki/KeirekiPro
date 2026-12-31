# .github の作業規約

`.github/` の下のワークフロー、スクリプト、テスト、データのファイルを修正するときのルール。ゲート設定の扱いはルートの CLAUDE.md に従う。

## 書き込みと push

- `.github/labels.json` と `.github/audit/required-checks.json` は、Claude Code のフックがルールとして読むファイルである。この2つを変更するときは、gate-work のスキルに従い、gate-work 用の worktree で書き換える
- `.github/` のほかのファイルは、ルートの CLAUDE.md の「自律動作の境界」に書いた、Claude が書き換えてよい場面に当たるときに、セッションの worktree で Edit と Write で書き換える
- ブロックされた書き込みを、python や別のコマンドなど、別の方法で通さない。gate-guard のプログラム(`.claude/scripts/gate-guard/guard.pl`)がブロックした書き込みも、自動の許可の判定がブロックした書き込みも同じである
- `rm -rf` は、`.claude/settings.json` の deny に当たるので、毎回ブロックされる。
  `&&` でつないだコマンドの一部が当たっても、ブロックされる(https://code.claude.com/docs/en/permissions.md の Compound commands)
- push は `git push -u origin <branch>` の形だけで実行する。`-q` などを前に追加すると許可のルールに当たらず、自動モードの判定に回ってブロックされることがある
- `.claude/hooks/protect-main.sh` は、Bash と PowerShell のコマンドの文字列の中に git の commit や push の形の文字列があると、ヒアドキュメントの内容であってもブロックする。その文字列を含むファイルは Write で書く

## lockfile を再作成する

`.github/workflows/actions.lock` は、ワークフローが使うアクションと、アクションの中で使うアクションのコミットを記録したファイルである。GitHub の拡張 `gh-actions-lock` が作るので、手動で書き換えない。
必須の検査 `escape-hatch` の「Check workflow lockfile」の手順が、ワークフローと lockfile の食い違いを検出して失敗にする。

- ワークフローか `.github/actions/` の共通の手順で、`uses:` の行を追加する、削除する、バージョンを変更するときは、同じ PR で lockfile も再作成する必要がある。ワークフローのファイルを追加するときと削除するときも同じである
- 同じリポジトリの共通の手順は `uses: $/.github/actions/<名前>`、同じリポジトリのワークフローは `uses: $/.github/workflows/<ファイル>` の形で呼ぶ。共通の手順を `./` で呼ぶと、中で使うアクションが lockfile に記録されない。`check-action-pinning.sh` が `./` の呼び方を失敗にする
- 再作成するのは、GitHub のワークフロー「Relock Actions」(`.github/workflows/relock-actions.yaml`)である。`.github/workflows/` か `.github/actions/` を変更した PR が push されると、ワークフローが lockfile を再作成し、変わっていれば同じ PR にコミットする。Claude は、自分で lockfile を再作成せず、所有者にコマンドを実行するよう依頼しない
- Claude は、`uses:` の変更を push したあと、`git fetch origin` と `git merge origin/<ブランチ>` で、ワークフローが追加したコミットを worktree にマージしてから次の変更をコミットする。マージしないと、次の push が拒否される
- Claude は、ワークフローが追加したコミットの差分を読み、変更したアクションのほかの記録が変わっていないことを確認してから、所有者に承認を依頼する
- lockfile の変更が main と競合したときは、Claude は main の側の内容を採用して push する。PR の変更の分は、ワークフローが追加し直す
- 「Relock Actions」では、アクションを使わない。GitHub は、lockfile の記録と使うアクションが食い違うワークフローを起動しない。「Relock Actions」が起動しないと、lockfile を修正する手段が無くなる
- 「Relock Actions」の実行が `startup_failure` で終了したときは、Claude は lockfile を main の側の内容に戻して push する。PR の変更の分は、ワークフローが追加し直す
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

## シェルのスクリプトのテスト

`.github/scripts/tests/*.sh` は、必ずコンテナの中で実行する。

```bash
docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash jq perl git coreutils grep curl nodejs yq-go gnupg openssl python3 zip >/dev/null 2>&1 && mkdir -p /t && cd /w && cp -r .claude .github backend compose.yaml docker frontend terraform /t/ && cd / && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-XXX.sh'
```

- 2本以上のテストは、最後の `bash /t/.github/scripts/tests/test-XXX.sh` を `bash /w/.claude/scripts/parallel/run-tests.sh /t/.github/scripts/tests/test-XXX.sh /t/.github/scripts/tests/test-YYY.sh` に変更し、1つのコンテナで同時に実行する。下の GitHub Actions の環境変数を加えた形も同じである
- ホストの前提は bash と perl だけで、`jq` が無いことがある。`jq` の無いホストで直接実行すると、スクリプトが常に失敗で終了し、失敗を期待するテストが誤った理由で成功する。終了コードだけでなく、出力の内容も確認する
- `.github/scripts` のファイルには実行権限のビットが無い(`core.fileMode=false`)。テストからは `bash "$SCRIPT"` の形で起動する。直接起動すると、新しく clone した CI で `exit 126` になる
- worktree をマウントするだけでは、CI のファイルの権限が再現されない。コンテナの中にコピーしてから `chmod -R a-x` する
- `apk add` のツールとコピーするフォルダは、`.github/scripts/tests/` のすべてのテストが使うものにそろえてある。足りないと、テストは、確認する内容と関係のない理由で失敗する。
  テストかスクリプトが別のツールか別のフォルダのファイルを使うようになったら、この節の2つのコマンドと、`.claude/skills/gate-work/SKILL.md` の同じコマンドに追加する
- `apk add` の `coreutils` は、`timeout` と `date` を、CI の Ubuntu と同じ GNU のものにするためにインストールする。alpine の `timeout` と `date` は busybox のもので、タイムアウトしたときの終了コードと、読み取れる日時の形式が GNU のものと異なる。
  `coreutils` が無いと、`test-close-linked-issues.sh` のタイムアウトのテストや、`test-check-audit-scan-freshness.sh` の日時を読むテストのように、CI では成功するテストがローカルでだけ失敗する
- `apk add` の `grep` は、`test-check-gate-weakening.sh` が確認するスクリプトが、alpine の busybox の `grep` に無い `-z` を使うためにインストールする
- `set -o pipefail` を使うスクリプトとテストでは、`printf '%s' "$s" | grep -q` の形を使わず、`grep -q … <<<"$s"` か `grep -q … < <(コマンド)` と書く。`grep -q` は一致する文字列を検出するとすぐに終了するので、出力する側が途中で失敗し、文字列があるのに「無い」と判定することがある(#1205)

PR を作成する前には、GitHub Actions がジョブに設定する環境変数を加えた次の形でも、同じテストを実行する。
CI のジョブには、リポジトリの名前を表す `GITHUB_REPOSITORY` や、ジョブの Summary のファイルの場所を表す `GITHUB_STEP_SUMMARY` が常に設定されている。
上の形のコンテナにはこれらの環境変数が無いので、環境変数の削除が漏れたテストが、ローカルでは成功し、CI でだけ失敗する。

```bash
docker run --rm -v "$(pwd -W):/w:ro" -e CI=true -e GITHUB_ACTIONS=true -e GITHUB_EVENT_NAME=pull_request -e GITHUB_REPOSITORY=DogisRiki/KeirekiPro -e GITHUB_REPOSITORY_OWNER=DogisRiki -e GITHUB_SERVER_URL=https://github.com -e GITHUB_RUN_ID=1 -e GITHUB_RUN_ATTEMPT=1 -e GITHUB_SHA=0123456789abcdef0123456789abcdef01234567 -e GITHUB_STEP_SUMMARY=/gha/step_summary -e GITHUB_OUTPUT=/gha/output -e GITHUB_ENV=/gha/env -e GITHUB_PATH=/gha/path -e RUNNER_TEMP=/gha/tmp alpine:3 sh -c 'apk add --no-cache bash jq perl git coreutils grep curl nodejs yq-go gnupg openssl python3 zip >/dev/null 2>&1 && mkdir -p /t /gha/tmp && touch /gha/step_summary /gha/output /gha/env /gha/path && cd /w && cp -r .claude .github backend compose.yaml docker frontend terraform /t/ && cd / && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-XXX.sh'
```

- 設定する環境変数は、`.github/scripts/` のスクリプトが読むものにそろえてある。スクリプトが GitHub Actions の別の環境変数を読むようになったら、このコマンドにも追加する
- CI のランナーでは、ファイルの場所を表す環境変数が指すファイルが、ジョブの開始時から存在する。このコマンドも、`touch` で先にファイルを作り、CI と同じ状態にしてからテストを実行する
- この形だけで失敗するテストは、テストの最初で `unset` を使い、そのテストが確認しない環境変数を削除する

shellcheck は、次のスクリプトで、すべての `.sh` を検査する。変更したファイルだけを shellcheck に渡すと、`. "$LIB"` で読み込む先のファイルが検査に使われず、CI だけが警告を出力する。CI は info と style の警告も失敗にする。

```bash
bash .claude/scripts/gate-work/shellcheck.sh
```

- スクリプトは、まだコミットしていない `.sh` のファイルも検査する。まだリポジトリに無いファイルを検査するときは、worktree に置いて実行し、`-v` で worktree に重ねてマウントしない。Docker はマウント先を作るため、worktree に0バイトのファイルが残る
- バックスラッシュを含むテストの JSON は、Write でファイルに書いて標準入力に渡す。Bash のコマンドの文字列では `\\` が `\` になる

## CI で実行されるスクリプトをローカルで確認する

CI のワークフローが呼ぶスクリプトを作るか修正するときは、PR を作成する前に、次の2つをローカルで確認する。`.github/scripts/` の下のスクリプトも、`.claude/scripts/ci-tool-signature/` のように `.claude/scripts/` の下にあって CI が呼ぶスクリプトも、対象にする。
ローカルの PC と CI のランナーとでは、CPU とファイルの権限の扱いが異なるので、ローカルで成功したスクリプトが CI だけで失敗することがある。

### ランナーの CPU

- スクリプトを呼ぶジョブの `runs-on` を読む。`ubuntu-24.04-arm` のように名前が `-arm` で終わるランナーは arm64 の CPU で動作し、`ubuntu-latest` は x86_64 の CPU で動作する
- ローカルの Docker の CPU は `docker info --format '{{.Architecture}}'` で読む。ランナーの CPU と異なるときは、テストを実行する `docker run --rm` のあとに `--platform linux/arm64` か `--platform linux/amd64` を追加する。
  Docker Desktop は異なる CPU のコンテナをエミュレーションで実行するので遅くなるが、`uname -m` で配布物を選ぶ処理は、この形でしかランナーと同じ条件を確認できない

### Linux のファイルの権限

- Docker Desktop は、Windows と Mac のフォルダをコンテナにマウントするとき、ファイルの権限をコンテナに反映しない。Linux のランナーの Docker は反映する。
  そのため、`mktemp -d` で作ったフォルダを `docker run -v` でコンテナにマウントするスクリプトは、ローカルで成功しても、ランナーでは失敗することがある。`mktemp -d` のフォルダは作ったユーザーしか開けず、別のユーザーで動作するコンテナ(cosign など)が読めないためである
- このようなスクリプトは、docker の CLI が入ったコンテナの中で実行する。Docker のソケットと、Docker の動作する Linux の中のフォルダ(下の `/var/lib/kp-check`)を同じパスで渡し、`TMPDIR` をそのフォルダにする。
  スクリプトが作るフォルダは Linux の中に作成され、スクリプトが実行するコンテナにも Linux の権限のまま見える。Claude の Bash はパスの書き換えをブロックしてあるので、`/var/lib/kp-check` は Docker の動作する Linux の中のパスとして渡る
- フォルダを `/tmp` と `/var/tmp` の下に置かない。Docker Desktop の Linux では、この2つの下のファイルを実行できないので、ダウンロードした配布物を `TMPDIR` に置いて実行するスクリプトが、ローカルでだけ失敗するためである

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v /var/lib/kp-check:/var/lib/kp-check -e TMPDIR=/var/lib/kp-check -v "$(pwd -W):/w:ro" docker:cli sh -c 'apk add --no-cache bash >/dev/null 2>&1 && bash /w/<スクリプトのパス> <引数>'
```

- スクリプトが使うツール(`curl` `jq` `perl` など)は、`apk add` に追加する
- 権限を広げる処理を追加したときは、その処理を外すと失敗し、元に戻すと成功することを、この形で確認する
- Docker のソケットを渡すコマンドは、自動の許可の判定にブロックされることがある。ブロックされたら、別の形に変更して通さず、何を確認するためのコマンドかを添えて所有者に許可を求める

## 期待一覧を変更するとき

- `.github/audit/required-checks.json` か ruleset の本数を変更する PR では、期待一覧を読む3本のテスト
  (`test-check-audit-skipped-required.sh` `test-check-audit-dependabot-stuck.sh` `test-check-canary-results.sh`)を PR の前に実行する
- 監査が判定不能になったときの「Re-run」は、失敗したときと同じコミットで実行される。原因がコードにあるときは、再実行しても解消しない。
  そのときは、修正をマージしてから、新しく workflow_dispatch で実行する。週次監査の新しい実行は、最後に成功した実行のあとの期間をすべて確認する
