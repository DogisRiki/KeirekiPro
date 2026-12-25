# .github の作業規約

`.github/` の下のワークフロー、スクリプト、テスト、データのファイルを直すときの決まり。ゲート設定の扱いはルートの CLAUDE.md に従う。

## 書き込みと push

- `.github/labels.json` と `.github/audit/required-checks.json` は、Claude Code のフックが決まりとして読むファイルである。この2つを変えるときは、gate-work のスキルに従い、gate-work 用の worktree で書き換える
- `.github/` のほかのファイルは、ルートの CLAUDE.md の「自律動作の境界」に書いた、Claude が書き換えてよい場面に当たるときに、セッションの worktree で Edit と Write で書き換える
- 止められた書き込みを、python や別のコマンドなど、別の方法で通さない。gate-guard のプログラム(`.claude/scripts/gate-guard/guard.pl`)が止めた書き込みも、自動の許可の判定が止めた書き込みも同じである
- `rm -rf` は、`.claude/settings.json` の deny に当たって毎回止まる。
  `&&` でつないだコマンドの一部に当たっても止まる(https://code.claude.com/docs/en/permissions.md の Compound commands)
- push は `git push -u origin <branch>` の形だけで実行する。`-q` などを前に足すと許可の決まりに当たらず、自動モードの判定に回って止まることがある
- `.claude/hooks/protect-main.sh` は、Bash と PowerShell のコマンドの文字列の中に git の commit や push の形の文字列があると、ヒアドキュメントの中身でも止める。その文字列を含むファイルは Write で書く

## lockfile を作り直す

`.github/workflows/actions.lock` は、ワークフローが使うアクションと、アクションの中で使うアクションのコミットを記録したファイルである。GitHub の拡張 `gh-actions-lock` が作るので、手で書き換えない。
必須の検査 `escape-hatch` の「Check workflow lockfile」の手順が、ワークフローと lockfile の食い違いを見つけて失敗にする。

- ワークフローか `.github/actions/` の共通の手順で、`uses:` の行を足す、消す、バージョンを変えるときは、同じ PR で lockfile も作り直す必要がある。ワークフローのファイルを足すときと消すときも同じである
- 同じリポジトリの共通の手順は `uses: $/.github/actions/<名前>`、同じリポジトリのワークフローは `uses: $/.github/workflows/<ファイル>` の形で呼ぶ。共通の手順を `./` で呼ぶと、中で使うアクションが lockfile に記録されない。`check-action-pinning.sh` が `./` の呼び方を失敗にする
- 作り直すのは、GitHub のワークフロー「Relock Actions」(`.github/workflows/relock-actions.yaml`)である。`.github/workflows/` か `.github/actions/` を変えた PR が push されると、ワークフローが lockfile を作り直し、変わっていれば同じ PR にコミットする。Claude は、自分で lockfile を作り直さず、所有者にコマンドを実行するよう頼まない
- Claude は、`uses:` を変えた変更を push したあと、`git fetch origin` と `git merge origin/<ブランチ>` で、ワークフローが足したコミットを worktree にマージしてから次の変更をコミットする。マージしないと、次の push が拒まれる
- Claude は、ワークフローが足したコミットの差分を読み、変えたアクションのほかの記録が変わっていないことを確かめてから、所有者に承認を頼む
- lockfile が main とぶつかったときは、Claude は main の側の中身を採って push する。PR の変更の分は、ワークフローが足し直す
- 「Relock Actions」では、アクションを使わない。GitHub は、lockfile の記録と使うアクションが食い違うワークフローを起動しない。「Relock Actions」が起動しないと、lockfile を直すものが無くなる
- 「Relock Actions」の実行が `startup_failure` で終わったときは、Claude は lockfile を main の側の中身に戻して push する。PR の変更の分は、ワークフローが足し直す
- ワークフローは、ツールに `--no-narrow` を付け、`--accept-moved` を付けない。`--no-narrow` を外すと、`uses:` の40桁の SHA がタグに書き換わる。`--accept-moved` を付けると、記録したコミットが配布元から消えたときに、調べないまま新しいコミットを受け入れてしまう

## zizmor の指摘を直す

zizmor は、ワークフローの設定から、攻撃に使える書き方を見つける検査である。必須の検査 `escape-hatch` の「Check workflow security (zizmor)」の手順が、PR ごとに動かし、指摘が1件でもあれば失敗にする。
`.github/` のワークフロー、共通の手順、`dependabot.yml` のどれかを変えたら、PR を出す前に次のコマンドを実行する。

```bash
docker run --rm -v "$(pwd -W):/repo:ro" -w /repo ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516 --offline --strict-collection .github
```

- このコマンドは GitHub に問い合わせない。使うアクションに公表された脆弱性があるかなどの検査は、CI だけで動く。脆弱性が公表されると、ワークフローを変えていない PR も、アクションのバージョンを上げるまで失敗する
- 指摘は、書き方を直して消す。直し方は、指摘に出る規則の名前で https://docs.zizmor.sh/audits/ を引いて読む
- 書き方を直せないときだけ、指摘の行の終わりに `# zizmor: ignore[<規則の名前>] <攻撃に使えない理由>` を書いて外す。理由の無い外し方と、`.github/zizmor.yml` で規則をまるごと止める外し方はしない
- バージョンを上げるときは、`guardrails.yaml` とこのコマンドのバージョンとダイジェストを一緒に変える

## シェルのスクリプトのテスト

`.github/scripts/tests/*.sh` は、必ずコンテナの中で実行する。

```bash
docker run --rm -v "$(pwd -W):/w:ro" alpine:3 sh -c 'apk add --no-cache bash jq coreutils >/dev/null 2>&1 && mkdir -p /t && cp -r /w/.github /t/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-XXX.sh'
```

- ホストの前提は bash と perl だけで、`jq` が無いことがある。`jq` の無いホストで直に実行すると、スクリプトがいつも失敗で終わり、失敗を期待するテストが誤った理由で通る。終了コードだけでなく、出力の中身も確かめる
- `.github/scripts` のファイルには実行のビットが無い(`core.fileMode=false`)。テストからは `bash "$SCRIPT"` の形で起動する。直に起動すると、新しく clone した CI で `exit 126` になる
- worktree をつなぐだけでは、CI のファイルの権限が再現しない。コンテナの中にコピーしてから `chmod -R a-x` する
- `apk add` の `coreutils` は、`timeout` と `date` を、CI の Ubuntu と同じ GNU のものにするために入れる。alpine の `timeout` と `date` は busybox のもので、時間切れのときの終了コードと、読める日時の形が GNU のものと違う。
  `coreutils` が無いと、`test-close-linked-issues.sh` の時間切れのテストや、`test-check-audit-scan-freshness.sh` の日時を読むテストのように、CI では通るテストがローカルでだけ失敗する
- `set -o pipefail` を使うスクリプトとテストでは、`printf '%s' "$s" | grep -q` の形を使わず、`grep -q … <<<"$s"` か `grep -q … < <(コマンド)` と書く。`grep -q` は見つけるとすぐに終わるので、先に書く側が書き終わらずに失敗し、文字列があるのに「無い」と判定することがある(#1205)

PR を出す前には、GitHub Actions がジョブに入れる環境変数を入れた次の形でも、同じテストを実行する。
CI のジョブには、リポジトリの名前を入れる `GITHUB_REPOSITORY` や、ジョブの Summary のファイルの場所を入れる `GITHUB_STEP_SUMMARY` がいつも入っている。
上の形のコンテナにはこれらの環境変数が無いので、環境変数を消し忘れたテストが、ローカルでは通り、CI でだけ失敗する。

```bash
docker run --rm -v "$(pwd -W):/w:ro" -e CI=true -e GITHUB_ACTIONS=true -e GITHUB_EVENT_NAME=pull_request -e GITHUB_REPOSITORY=DogisRiki/KeirekiPro -e GITHUB_REPOSITORY_OWNER=DogisRiki -e GITHUB_SERVER_URL=https://github.com -e GITHUB_RUN_ID=1 -e GITHUB_RUN_ATTEMPT=1 -e GITHUB_SHA=0123456789abcdef0123456789abcdef01234567 -e GITHUB_STEP_SUMMARY=/gha/step_summary -e GITHUB_OUTPUT=/gha/output -e GITHUB_ENV=/gha/env -e GITHUB_PATH=/gha/path -e RUNNER_TEMP=/gha/tmp alpine:3 sh -c 'apk add --no-cache bash jq git coreutils >/dev/null 2>&1 && mkdir -p /t /gha/tmp && touch /gha/step_summary /gha/output /gha/env /gha/path && cp -r /w/.github /t/ && chmod -R a-x /t/.github/scripts && bash /t/.github/scripts/tests/test-XXX.sh'
```

- 入れる環境変数は、`.github/scripts/` のスクリプトが読むものにそろえてある。スクリプトが GitHub Actions の別の環境変数を読むようになったら、このコマンドにも足す
- CI のランナーでは、ファイルの場所を入れる環境変数が指すファイルが、ジョブの始めからある。このコマンドも、`touch` で先にファイルを作り、CI と同じ状態にしてからテストを実行する
- `apk add` の `git` は、テストの中で git のリポジトリを作るテスト(`test-check-go-release-age.sh` など)のために入れる。`git` が無いと、そのテストは環境変数と関係のない理由で失敗し、環境変数で失敗するかを確かめられない
- この形だけで失敗するテストは、テストの始めで `unset` を使い、そのテストが確かめない環境変数を消す

shellcheck は、CI と同じく、すべての `.sh` を一度に渡す。変えたファイルだけを渡すと、`. "$LIB"` で読み込む先のファイルをたどらず、CI だけが警告を出す。CI は info と style の警告も失敗にする。

```bash
git ls-files -z '*.sh' | xargs -0 docker run --rm -v "$(pwd -W):/mnt" koalaman/shellcheck:v0.11.0
```

- まだリポジトリに無いファイルを検査するときは、worktree に `-v` で重ねない。Docker は重ねる先を作るため、worktree に0バイトのファイルが残る。
  `git archive HEAD | tar -x -C <scratchpad の一時フォルダ>` でコピーした先に置いて実行するか、ファイルを引数で直に渡す
- バックスラッシュを含むテストの JSON は、Write でファイルに書いて標準入力に渡す。Bash のコマンドの文字列では `\\` が `\` になる

## CI で動くスクリプトをローカルで確かめる

CI のワークフローが呼ぶスクリプトを作るか直すときは、PR を出す前に、次の2つをローカルで確かめる。`.github/scripts/` の下のスクリプトも、`.claude/scripts/ci-tool-signature/` のように `.claude/scripts/` の下にあって CI が呼ぶスクリプトも、対象にする。
ローカルの PC と CI のランナーとでは、CPU とファイルの権限の扱いが違うので、ローカルで通ったスクリプトが CI だけで失敗することがある。

### ランナーの CPU

- スクリプトを呼ぶジョブの `runs-on` を読む。`ubuntu-24.04-arm` のように名前が `-arm` で終わるランナーは arm64 の CPU で動き、`ubuntu-latest` は x86_64 の CPU で動く
- ローカルの Docker の CPU は `docker info --format '{{.Architecture}}'` で読む。ランナーの CPU と違うときは、テストを実行する `docker run --rm` のあとに `--platform linux/arm64` か `--platform linux/amd64` を足す。
  Docker Desktop は違う CPU のコンテナを真似て動かすので遅くなるが、`uname -m` で配布物を選ぶ処理は、この形でしかランナーと同じ側を試せない

### Linux のファイルの権限

- Docker Desktop は、Windows と Mac のフォルダをコンテナにつなぐとき、ファイルの権限をコンテナに見せない。Linux のランナーの Docker は見せる。
  そのため、`mktemp -d` で作ったフォルダを `docker run -v` でコンテナに見せるスクリプトは、ローカルで通っても、ランナーでは失敗することがある。`mktemp -d` のフォルダは作ったユーザーしか開けず、別のユーザーで動くコンテナ(cosign など)が読めないためである
- このようなスクリプトは、docker の CLI の入ったコンテナの中で実行する。Docker のソケットと、Docker の動く Linux の中のフォルダ(下の `/var/lib/kp-check`)を同じパスで渡し、`TMPDIR` をそのフォルダにする。
  スクリプトが作るフォルダは Linux の中にでき、スクリプトが動かすコンテナにも Linux の権限のまま見える。Claude の Bash はパスの書き換えを止めてあるので、`/var/lib/kp-check` は Docker の動く Linux の中のパスとして渡る
- フォルダを `/tmp` と `/var/tmp` の下に置かない。Docker Desktop の Linux では、この2つの下のファイルを実行できないので、ダウンロードした配布物を `TMPDIR` に置いて動かすスクリプトが、ローカルでだけ失敗するためである

```bash
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v /var/lib/kp-check:/var/lib/kp-check -e TMPDIR=/var/lib/kp-check -v "$(pwd -W):/w:ro" docker:cli sh -c 'apk add --no-cache bash >/dev/null 2>&1 && bash /w/<スクリプトのパス> <引数>'
```

- スクリプトが使うツール(`curl` `jq` `perl` など)は、`apk add` に足す
- 権限を広げる処理を足したときは、その処理を外すと失敗し、戻すと通ることを、この形で確かめる
- Docker のソケットを渡すコマンドは、自動の許可の判定に止められることがある。止められたら、別の形に変えて通さず、何を確かめるためのコマンドかを添えて所有者に許可を求める

## 期待一覧を変えるとき

- `.github/audit/required-checks.json` か ruleset の本数を変える PR では、期待一覧を読む3本のテスト
  (`test-check-audit-skipped-required.sh` `test-check-audit-dependabot-stuck.sh` `test-check-canary-results.sh`)を PR の前に実行する
- 監査が判定不能になったときの「Re-run」は、失敗したときと同じコミットで動く。原因がコードにあるときは効かない。
  そのときは、`check-audit-skipped-required.sh` をローカルで `GITHUB_RUN_ID=<失敗した実行>` として実行して(読むだけ)調べられなかった区間を確かめ、新しく workflow_dispatch で実行する
