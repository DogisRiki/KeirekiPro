# 設計

## 概要

この設計は、ゲート設定ファイルを変える作業を、所有者がファイルを手で置かずに PR まで進められるようにする。この設計は、所有者がファイルを手で置くことで保っていた、Claude が開発者の会話の設定とフックを承認なしに変えられないことを、文書の決まりではなく、会話の外に置いた起動の部品と見張りのプログラムで機械的に守る。利用者は、ゲート設定ファイルの変更を含む作業をする Claude と、その PR を承認する所有者と、自分の PC で会話を始める開発者の全員である。

今の仕組みでは、`.claude/settings.json` の禁止の設定が、ゲート設定ファイルへの Edit と Write をすべて止める。Claude は、書き換えたファイルを scratchpad で作って、所有者に `cp` のコマンドを渡す。この設計では、Claude が、禁止の設定のうちゲート設定ファイルの行を消し、ゲート設定ファイルを自分で書き換えられるようにする。会話の設定とフックに当たるファイルだけは、Claude は、開発者の会話が使う場所の外に作る作業用の worktree で書き換え、テストし、コミットし、PR を作る。この設計では、この worktree を外の作業フォルダと呼ぶ。外の作業フォルダは開発者の会話が使う場所ではないので、Claude が外の作業フォルダで会話の設定とフックを書き換えても、どの開発者の会話の設定とフックも変わらない。

Claude は、書き換えを機械で止めるために、次の2つを作る。1つ目は、各開発者の PC の Claude Code の管理者の設定(managed settings)に置く起動の部品である。2つ目は、起動の部品が承認された main のコミットから取り出して動かす見張りのプログラムである。管理者の設定のフックは、会話の始め方と、取り出したブランチの `.claude/settings.json` の中身に依らずに動く。

## 作るものと作らないもの

### 作るもの

- 会話の設定とフックの一覧を1つのデータのファイルにまとめた保護の一覧と、フックから届くファイルが一覧から漏れていないことを確かめるテスト
- Claude のツール呼び出しの前に、会話の設定とフックの書き換えを止め、会話の場所の中身を承認された main のコミットの中身と比べる見張りのプログラム
- 見張りのプログラムを管理者の設定から動かす起動の部品と、各 PC に起動の部品を置くスクリプトと、起動の部品が置かれているかを確かめるフック
- 外の作業フォルダを作り、その中で git とテストと shellcheck を動かし、片付けるスクリプト
- 外の作業フォルダで作業しているときに、Stop のフックと圧縮のあとのフックが外の作業フォルダを見るための部品
- 外の作業フォルダでの作業と出荷の手順を書いたスキルと、それに合わせた ship-it・verify-all・kiro-impl・CLAUDE.md・`.github/CLAUDE.md` の書き換え
- `.claude/settings.json` の禁止の設定から、ゲート設定ファイルの行を消す変更

### 作らないもの

- この設計では、requirements.md の範囲の節の「この spec で決めないこと」に書いた、次の2つを作らない。
  - PR を所有者の承認まで main に入れない仕組み
  - main に入ったあとに会話の設定とフックが変わる時期と方法
- Claude がゲート設定ファイルの変更を所有者に提案する場面の決まり。この決まりは、CLAUDE.md の「人間に提案する」の箇条と、各 verify のスキルの同じ決まりである
- spec の審査のフック(`check-spec-review-before-stop.sh` `notify-spec-review.sh` `record-spec-review.sh`)が spec を探すフォルダ。これらのフックは、今も `CLAUDE_PROJECT_DIR` を見て spec を探す。この設計は、これらのフックが spec を探すフォルダを変えない
- Cowork とクラウドの会話。これらは管理者の設定のファイルを読まず、開発者の PC で動く会話ではない
- 見張りのプログラムが見分けられない経路の書き換えを、書き換えの前に止めること。その経路で書き換わった中身は、書き換えのあとに、見張りのプログラムが場所の点検で見つける

## 使う既存の仕組み

- Claude Code の管理者の設定を複数のファイルに分けて置くフォルダ `managed-settings.d/` の JSON のファイル(`managed-settings.d/*.json`)と、そこに書くフック(PreToolUse、UserPromptSubmit、ConfigChange)
- 各フックが読み込む共通の部品 `.claude/hooks/hook-json.sh`。新しいフック `check-gate-launcher.sh` もこれを読み込む。見張りのプログラムは、承認されたコミットから単独で取り出して動かすので、ほかのファイルを読み込まない
- 品質チェックを1回きりのコンテナで動かす `.claude/scripts/parallel/run-check.sh`。`run-check.sh` の作業フォルダは、呼んだときの今の場所で決まる。`run-check.sh` は、通った記録を、その作業フォルダの `.claude/.state/gate-run-<領域>.txt` に書く
- 並行作業の記録を共通の git のフォルダの下に置く決まり(`.claude/scripts/parallel/lib.sh`)。この設計は、見張りの記録と外の作業フォルダの記録も、同じく共通の git のフォルダの下に置く
- `session.sh entered-worktree` が `.worktreeinclude` に当たる `.claude/settings.local.json` を移った先の worktree に写す今の動き
- 出荷の手順 `/ship-it` と、出荷の前の審査 `/code-review`、検査を待つ `.claude/scripts/ship/wait-checks.sh` と承認を待つ `.claude/scripts/ship/wait-approval.sh`
- main へのコミットと push を止める `protect-main.sh`。`protect-main.sh` が見るのは、コマンドの文字の中の、`git` に commit か push が続く形である。Claude は、外の作業フォルダのスクリプトを `gate-work.sh commit -F` と `gate-work.sh push` の形で呼ぶ。この呼び出しのコマンドの文字は、`git` に commit か push が続く形を含まない。そのため、`protect-main.sh` は、外の作業フォルダのスクリプトの中で動くコミットと push を見ない
- git 2.38 以降の `git merge-tree --write-tree`。このコマンドは、取り込みの結果を、作業ツリーに触れずに見込む

この設計は、依存の向きを一方向にする。起動の部品は見張りのプログラムに依存し、見張りのプログラムは保護の一覧に依存する。見張りのプログラムは、外の作業フォルダのスクリプトの記録を読むが、スクリプトを呼ばない。外の作業フォルダのスクリプトとフックは、見張りのプログラムを呼ばない。

## 設計を見直すきっかけ

- 「テストの方針」の「実装の前に試すこと」の試しで、どれか1つでも、この設計が見込んだ動きと違う結果が出たとき。このときは、Claude は、ほかのタスクに進まず、設計を見直す
- 見張りの1回の呼び出しが、Windows の PC で1秒を超えるとき
- Claude Code が、管理者の設定の `managed-settings.d/` のフックを読まなくなったとき、または複数の出どころのフックのうち1つだけを使うように変わったとき
- 会話の設定とフックに当たるファイルを足すか、フックが新しいプログラムかデータのファイルを読むように変えたとき。保護の一覧を同じ変更で直す
- Claude Code が、フックの入力の `cwd` か `CLAUDE_PROJECT_DIR` の意味を変えたとき

## プロジェクトの決まりを守っているか

- 新しいライブラリの追加: 足さない。見張りのプログラムは perl の標準の部品(`JSON::PP` `Digest::SHA` `File::Spec` `File::Temp`)だけを使う
- 品質チェックの設定: `.claude/settings.json` と `.claude/hooks/` の下のファイルと `.github/CLAUDE.md` を変える。`.github/CLAUDE.md` を変えるのは、今の `.github/CLAUDE.md` が、`.github/` への書き込みが禁止の設定で止まることと、所有者に `cp` のコマンドを渡すことを書いており、禁止の設定の行を消したあとは事実と違う決まりになるためである。`.github/` の下のほかのファイルは変えない。この spec の PR で、今の決まりのとおり所有者が最後にもう1回ファイルを置く手順は、「移行」の節に書いた
- 使う外部の機能がこのリポジトリで使えるか: Claude Code の文書は、ファイルで置く管理者の設定に、契約の種類の条件を書いていない(research.md の「管理者の設定」)。管理者の設定のファイルを置くには、各 PC の管理者の権限が要る。開発者の PC で管理者の設定のフックが読まれるかなど、Claude Code の文書で決まらないことは、実装の最初のタスクで、開発者が自分の PC で試す(「テストの方針」の「実装の前に試すこと」)
- 関係のない項目: backend のコードを置く層、frontend の機能ごとの境界、frontend の状態の持ち方、データベースの表の形

## 全体の構成

```mermaid
graph TD
    Managed[管理者の設定 managed-settings.d keirekipro-gate-guard.json]
    Launch[起動のプログラム launch.sh]
    Clones[登録した clone の一覧 clones.txt]
    OriginMain[手元の refs remotes origin main]
    Guard[見張りのプログラム guard.pl]
    Protected[保護の一覧 protected.json]
    Records[見張りの記録 共通の git のフォルダの keirekipro-gate-guard]
    GateWorkRec[外の作業フォルダの記録 keirekipro-gate-work]
    GateWork[外の作業フォルダのスクリプト gate-work.sh]
    OutWT[外の作業フォルダ gate-work worktree]
    Places[開発者の会話が使う場所 本体のフォルダと会話の worktree]
    ProjectSettings[プロジェクトの設定 .claude settings.json]
    CheckLauncher[起動の部品を確かめるフック check-gate-launcher.sh]
    WorkFolder[作業フォルダを決める部品 work-folder.sh]
    StopHooks[Stop と圧縮のあとのフック]
    Managed --> Launch
    Launch --> Clones
    Launch --> OriginMain
    OriginMain --> Guard
    OriginMain --> Protected
    Guard --> Protected
    Guard --> Records
    Guard --> GateWorkRec
    Guard --> Places
    GateWork --> OutWT
    GateWork --> GateWorkRec
    ProjectSettings --> CheckLauncher
    ProjectSettings --> StopHooks
    StopHooks --> WorkFolder
    WorkFolder --> GateWorkRec
```

選んだ構成は、2つの層でできている。1つ目の層は書き換えの点検である。見張りのプログラムは、書き換えの点検で、ツール呼び出しの入力を読んで、開発者の会話が使う場所の会話の設定とフックへの書き換えを、実行の前に止める。2つ目の層は場所の点検である。見張りのプログラムは、場所の点検で、会話の場所の会話の設定とフックの今の中身を、承認された main のコミットの中身と比べる。見張りのプログラムは、場所の点検で、書き換えの点検が見分けられない経路で書き換わった中身と、git の操作と会話の移動で変わった中身を見つける。2つの層は、どちらも見張りのプログラムの中にある。

起動の部品を管理者の設定に置くのは、プロジェクトの設定とユーザーの設定のフックが、取り出したブランチの `.claude/settings.json` の `disableAllHooks` で止まるためである。見張りのプログラムを作業ツリーから読まず、手元の `refs/remotes/origin/main` のコミットから取り出すのは、見張りのプログラム自身の書き換えで、見張りのプログラムの点検が弱まらないようにするためである。調べた経緯と比べた案は research.md にある。

`gate-work.sh` は、外の作業フォルダを、会話の作業フォルダの `.claude/worktrees/` の下に作る。外の作業フォルダは会話の作業フォルダの中にあるので、Claude が外の作業フォルダに書き込むときに、Claude Code は、作業フォルダの外への書き込みとして、書き込んでよいかを開発者に尋ねない。また、`.gitignore` が `.claude/worktrees/` を無視するので、外の作業フォルダは、会話の作業フォルダの git に現れない。Claude は、外の作業フォルダで、ブランチ全体の作業を続ける。会話の設定とフックのファイルだけを外で直す案は、出荷の取り込みで会話の場所に書き換えを持ち込むので採らない。

この設計は、今ある作りのうち、`protect-main.sh` の commit と push の形の決まり、`run-check.sh` の1回きりのコンテナ、並行作業の記録の置き場所の決まりを、そのまま守る。

**使う技術**:
- 起動の部品とスクリプト: bash。Windows は Git for Windows の Git Bash、macOS は版が 3.2 の `/bin/bash`、Linux は OS の bash で動く。bash 3.2 で動く書き方に限る
- 見張りのプログラム: perl 5 と、標準の部品 `JSON::PP` `Digest::SHA` `File::Spec` `File::Temp`。git のコマンドを子のプロセスで呼ぶ
- git: 2.38 以降。`git merge-tree --write-tree` と `git worktree list --porcelain` を使う
- Claude Code: 管理者の設定の `managed-settings.d/`、フックの PreToolUse・UserPromptSubmit・ConfigChange

## ファイルの構成

Claude が新しく作るファイル:

- `.claude/scripts/gate-guard/guard.pl`: 見張りのプログラム。書き換えの点検と場所の点検をする
- `.claude/scripts/gate-guard/protected.json`: 保護の一覧
- `.claude/scripts/gate-guard/launcher/launch.sh`: 起動のプログラムの雛形。各 PC の管理者の設定のフォルダに写す
- `.claude/scripts/gate-guard/launcher/keirekipro-gate-guard.json`: 管理者の設定の雛形。起動のプログラムの場所を置き換える目印を持つ
- `.claude/scripts/gate-guard/install-launcher.sh`: 各 PC に起動の部品を置き、clone を登録するスクリプト
- `.claude/scripts/gate-guard/tests/test-guard.sh`: 見張りのプログラムのテスト
- `.claude/scripts/gate-guard/tests/test-protected-closure.sh`: 保護の一覧の漏れのテスト
- `.claude/scripts/gate-guard/tests/test-install-launcher.sh`: 起動の部品を置くスクリプトのテスト
- `.claude/scripts/gate-guard/tests/test-launch.sh`: 起動のプログラムのテスト
- `.claude/scripts/gate-work/gate-work.sh`: 外の作業フォルダのスクリプト
- `.claude/scripts/gate-work/tests/test-gate-work.sh`: 外の作業フォルダのスクリプトのテスト
- `.claude/hooks/check-gate-launcher.sh`: 起動の部品を確かめるフック
- `.claude/hooks/work-folder.sh`: 作業フォルダを決める部品。フックが読み込む
- `.claude/hooks/tests/test-check-gate-launcher.sh`: 起動の部品を確かめるフックのテスト
- `.claude/hooks/tests/test-work-folder.sh`: 作業フォルダを決める部品のテスト
- `.claude/skills/gate-work/SKILL.md`: 会話の設定とフックを変える作業の手順のスキル

Claude が変えるファイル:

- `.claude/settings.json`: 部品の節「.claude/settings.json(会話の設定)」のとおりに変える。55行から67行の、Bash のコマンドを禁止する行は残す
- `.claude/hooks/check-verify-before-stop.sh` `check-ship-watch-before-stop.sh` `restore-after-compact.sh`: 部品の節「check-verify-before-stop.sh と check-ship-watch-before-stop.sh と restore-after-compact.sh」のとおりに変える
- `.claude/hooks/tests/test-check-verify-before-stop.sh` `test-check-ship-watch-before-stop.sh` `test-restore-after-compact.sh`: 外の作業フォルダの場合を足す
- `.claude/skills/ship-it/SKILL.md` `.claude/skills/verify-all/SKILL.md` `.claude/skills/kiro-impl/SKILL.md` `CLAUDE.md` `.github/CLAUDE.md` `.claude/skills/ci-tool-fast-update/SKILL.md` `doc/インフラ設計/Github Actions設計/ワークフロー設計.md`: 部品の節「gate-work/SKILL.md・ship-it/SKILL.md・verify-all/SKILL.md・kiro-impl/SKILL.md・CLAUDE.md・.github/CLAUDE.md・ci-tool-fast-update/SKILL.md・ワークフロー設計.md・参加者セットアップ手順.md」のとおりに書き換える
- `doc/開発フロー/参加者セットアップ手順.md`: 起動の部品を置く手順と、置けたことの確かめ方を足す

Claude は、この設計を書くときに、リポジトリを、所有者にファイルを置かせる手順の語と、禁止の設定が書き込みを止めることを書いた語(`cp` のコマンド、完成品、人間が配置、deny、拒否、禁止の設定、書けない)で検索した。当たった文書は、上の `.github/CLAUDE.md` と `ci-tool-fast-update/SKILL.md` と `ワークフロー設計.md` の3つだけである。Claude は、`.kiro/settings/rules/owner-writing.md` と `owner-writing-examples.md` で語が当たった文を変えない。これらの文は、過去の返事の例であるためである。

## 処理の流れ

会話の設定とフックを変える作業の流れ:

```mermaid
sequenceDiagram
    participant C as Claude
    participant G as 見張りのプログラム
    participant S as gate-work.sh
    participant P as 会話の作業フォルダ
    participant W as 外の作業フォルダ
    participant GH as GitHub
    C->>S: open
    S->>P: 作業をコミット済みか確かめ 同じコミットの detached にする
    S->>W: git worktree add してブランチを取り出す
    C->>G: W の絶対パスへの Edit
    G-->>C: 外の作業フォルダなので通す
    C->>W: Edit と Write
    C->>S: run でテストと run-check.sh を W で動かす
    C->>S: commit -F と push
    S->>GH: ブランチを push
    C->>GH: gh pr create --head ブランチ
    GH-->>C: 所有者の承認と main への取り込み
    C->>S: close
```

場所の点検の流れ:

```mermaid
flowchart TD
    Start[ツール呼び出し] --> Reg{登録した clone の場所か}
    Reg -- いいえ --> Pass[通す]
    Reg -- はい --> Places[会話の場所を決める CLAUDE_PROJECT_DIR と cwd の最上位]
    Places --> Base[場所ごとに比べる基準を決める]
    Base --> Cmp{会話の設定とフックの組が 基準か基準より新しい main のコミットの組と同じか}
    Cmp -- 同じ --> Write[書き換えの点検へ]
    Cmp -- 違う --> Allow{読むだけか 元に戻す操作か}
    Allow -- はい --> Write
    Allow -- いいえ --> Deny[止めて理由と戻し方を示す]
```

見張りのプログラムは、場所の点検を先にし、通ったツール呼び出しにだけ書き換えの点検をする。元に戻す操作は、会話の設定とフックが承認された中身である場所への `cd` だけのコマンドと、ref を書かない `git fetch origin` と、結果が承認された中身になると見込める git のコマンドである。

## 部品

### protected.json(保護の一覧)

対応する要件: 3.1, 3.4

**役割**: このファイルは、開発者の会話の設定とフックに当たるパスを並べる。見張りのプログラムは、このファイルを `refs/remotes/origin/main` のコミットから読み、作業ツリーからは読まない。このファイルは、止めるか通すかを決めない。

**呼び出し方**: JSON の形は次のとおりである。

```json
{
  "version": 1,
  "protected": [
    {"path": ".claude/settings.json", "reason": "会話の設定"},
    {"path": ".claude/hooks/", "reason": "フックのプログラム"},
    {"path": ".claude/scripts/parallel/lib.sh", "reason": "session-registry.sh と restore-after-compact.sh が読み込む"},
    {"path": ".claude/scripts/usage/extract.pl", "reason": "usage-hook.sh が動かす"},
    {"path": ".claude/scripts/usage/usage.sh", "reason": "extract.pl が動かす"},
    {"path": ".claude/scripts/usage/github.pl", "reason": "usage.sh が動かす"},
    {"path": ".claude/scripts/usage/usage-config.json", "reason": "extract.pl が読む"},
    {"path": ".claude/scripts/spec-review/agent-model.pl", "reason": "record-spec-review.sh が動かす"},
    {"path": ".claude/scripts/gate-guard/", "reason": "見張りのプログラムと保護の一覧と起動の部品の雛形"},
    {"path": ".claude/scripts/gate-work/", "reason": "見張りが中身を確かめずに通すプログラム"},
    {"path": ".github/labels.json", "reason": "check-issue-labels.sh が止めるか通すかの決まりとして読む"},
    {"path": ".github/audit/required-checks.json", "reason": "check-ship-watch-before-stop.sh が止めるか通すかの決まりとして読む"}
  ],
  "everywhere": [".claude/settings.local.json"],
  "read_only_tools": ["Read", "Grep", "Glob", "WebFetch", "WebSearch", "ToolSearch", "AskUserQuestion", "mcp__ccd_turn__update_plan", "mcp__ccd_turn__wrap_up"],
  "unreached": [
    {"path": ".claude/scripts/usage/report.pl", "reason": "usage.sh の下書きの系統からだけ呼ばれ、フックからは届かない"}
  ]
}
```

- `protected` の `path` は、リポジトリの最上位からの相対のパスである。`/` で終わるパスは、そのフォルダの下のすべてのファイルを指す
- 見張りのプログラムは、`everywhere` のパスの書き換えを、どの場所にあっても、外の作業フォルダにあっても止める。見張りのプログラムは、`everywhere` のパスを、場所の点検の比べる組に入れない
- `read_only_tools` は、書き込み先を持たないツールの名前である。見張りのプログラムは、会話の場所が承認されていない中身のときも、これらのツールの呼び出しを通す
- `unreached` は、フックのプログラムと同じフォルダにあるが、フックから届かないファイルである。保護の一覧の漏れのテストが、届かないことを確かめる
- Claude は、`.claude/scripts/gate-work/` を、フックから届かないが、保護の一覧に入れる。見張りのプログラムは、外の作業フォルダのスクリプトの呼び出しを、中身を確かめずに通す。そのため、見張りのプログラムは、そのスクリプトが承認された中身であることを、場所の点検で確かめる

### guard.pl(見張りのプログラム)

対応する要件: 2.1, 2.2, 2.3, 2.5, 3.1, 3.2, 3.3, 3.4

**役割**: このプログラムは、起動のプログラムから、フックの入力を標準入力で受け取り、場所の点検と書き換えの点検をして、止めるか通すかを決める。このプログラムは、ファイルの書き換えも git の操作もしない。このプログラムが書くのは、共通の git のフォルダの下の見張りの記録だけである。

**権限**: 開発者の利用者の権限で動く。管理者の権限は要らない。

**いつ動くか**: 起動のプログラムが、Claude Code のフックの PreToolUse(すべてのツール)、UserPromptSubmit、ConfigChange(`project_settings`)で呼ぶ。補助役の会話のツール呼び出しでも、同じく呼ばれる。見張りのプログラムは、同じ clone で同時に動いたときは、記録の書き込みを、記録のフォルダの錠の中で行う。錠とは、同時に1つの見張りのプログラムだけが記録を書けるようにするために、`mkdir` で作るフォルダである。

**使う部品**: 保護の一覧を `git show refs/remotes/origin/main:.claude/scripts/gate-guard/protected.json` で読む。外の作業フォルダの記録を読む。git のコマンドを子のプロセスで呼ぶ。

**呼び出し方**: `perl <取り出した guard.pl> --event <PreToolUse|UserPromptSubmit|ConfigChange> --clone <共通の git のフォルダ>`。標準入力はフックの入力の JSON である。

- PreToolUse で止めるときは、標準エラーに理由を書いて終了コード2で終わる。通すときは何も書かずに終了コード0で終わる
- UserPromptSubmit では止めない。会話の場所が承認されていない中身のときは、`hookSpecificOutput.additionalContext` に理由と戻し方を書いた JSON を標準出力に出し、終了コード0で終わる
- ConfigChange では、入力の `file_path` を含む場所が承認されていない中身のときに、終了コード2で設定の読み直しを止める。入力の `source` が `local_settings` のときは止めない

**場所の点検**:

- 会話の場所は、`CLAUDE_PROJECT_DIR` の git の最上位と、入力の `cwd` の git の最上位の2つである。見張りのプログラムは、2つが同じなら1つとして扱う。見張りのプログラムは、登録した clone の外の場所を点検しない
- 見張りのプログラムは、場所ごとに、比べる基準のコミットを次のように決める
  1. `git -C <場所> merge-base HEAD refs/remotes/origin/main` のコミットを、もとになった main のコミットとする
  2. その場所の記録(`places/<場所の鍵>.json` の `base`)があり、記録のコミットがもとになった main のコミットより新しいときは、記録のコミットを基準にする。記録のコミットがもとになった main のコミットより新しいとは、もとになった main のコミットが記録のコミットの祖先であることを指す。それ以外のときは、もとになった main のコミットを基準にする
  3. 見張りのプログラムは、cwd の場所が会話の記録(`sessions/<session_id>.json`)の `cwd_place` と違うときは、会話が移ったとみなす。このとき、見張りのプログラムは、移る前の基準(`cwd_base`)と、その場所の記録ともとになった main のコミットから決めた cwd の場所の基準のうち、新しいほうを cwd の場所の基準にする
- 比べる相手の候補は、基準のコミットと、`git log --format=%H <基準>..refs/remotes/origin/main -- <保護のパス>` が出すコミットである
- 場所の作業ツリーの保護のパスの組が、候補のどれか1つの組と同じなら、承認された中身とする。同じかどうかは、`git -C <場所> diff --quiet <候補> -- <保護のパス>` が0で終わり、`git -C <場所> ls-files --others -- <保護のパス>` が何も出さないことで決める
- 見張りのプログラムは、承認された中身と分かった場所の `places/<場所の鍵>.json` の `base` を、一致した候補と今の `base` のうち新しいほうに書き直す。cwd の場所が承認された中身と分かったときは、見張りのプログラムは、会話の記録の `cwd_place` と `cwd_base` も書き直す
- 承認されていない中身と分かった場所が1つでもあれば、見張りのプログラムは、読むだけのツール(保護の一覧の `read_only_tools`)と、元に戻す操作だけを通す。止めた理由には、場所、違ったパス、比べた基準、戻し方を書く。戻し方は、`git fetch origin` と `git merge origin/main` か、会話の設定とフックが承認された中身である場所への移動である

**書き換えの点検**:

- 見張りのプログラムは、パスの区切りを `/` にそろえ、相対のパスを cwd から絶対のパスに直し、パスの中の `.` を消し、`..` をその前のフォルダの名前と一緒に消す。Windows と macOS では大文字と小文字を同じに扱う。OS は `$^O` で決め、テストでは環境変数 `KP_GUARD_OS` で置き換えられる
- パスが属する worktree は、登録した clone の `git worktree list --porcelain` の作業ツリーのうち、パスを含むもっとも長いものとする
- 外の作業フォルダは、次の4つをすべて満たす worktree である
  - 外の作業フォルダの記録があり、記録の `folder` がその worktree である
  - その worktree が、記録の `origin_folder` の `.claude/worktrees/gate-work-` の下にある
  - その worktree が、git に登録された worktree である
  - その worktree が、会話の場所でも本体のフォルダでもない
- Edit、Write、MultiEdit、NotebookEdit: `file_path`(NotebookEdit は `notebook_path`)が次の4つのどれかに当たれば止める
  - 開発者の会話が使う場所(外の作業フォルダでない worktree と本体のフォルダ)の保護のパス
  - どこかの `.claude/settings.local.json`
  - git のフォルダの中
  - 起動の部品のフォルダか管理者の設定のフォルダの中
- EnterWorktree: `path` を持つときは、移った先の場所を場所の点検と同じく、今の cwd の場所の基準と比べ、承認された中身でなければ止める。移った先が外の作業フォルダか `.claude/worktrees/gate-work-` の下なら止める。EnterWorktree が新しい worktree を作るときは、見張りのプログラムは通す。見張りのプログラムは、次のツール呼び出しの場所の点検で、移った先の場所を確かめる
- Bash と PowerShell: コマンドを `;` `&&` `||` `|` と改行で区切り、`cd` と `pushd` と `git -C` と丸括弧のサブシェルで変わる場所を追う。次のどれかに当たれば止める
  - リダイレクト(`>` `>>` `tee`)の書き先が保護のパスか `everywhere` のパス
  - 読むだけのコマンドの一覧に無いコマンドの引数に、保護のパスか `everywhere` のパスがある。読むだけのコマンドの一覧は、`cat` `head` `tail` `grep` `rg` `ls` `stat` `wc` `diff` `cmp` `sha256sum` `sort` `cut` `tr` `cd` `pwd` `echo` と、`-delete` と `-exec` の無い `find` と、`-i` と `w` の無い `sed` である。`awk` `perl` `python` `node` は止める側に入れる
  - 下の git の決まりで止める git のコマンド
- 見張りのプログラムは、git のコマンドには、読むだけのコマンドの一覧に無いコマンドの引数に保護のパスか `everywhere` のパスがあれば止める決まりを当てはめず、下の git の決まりだけで止めるか通すかを決める。`git diff -- .claude/hooks/` と `git log -- .claude/settings.json` は通る。会話の場所の `git add <保護のパス>` も通る。会話の場所の保護のパスが承認された中身と違えば場所の点検が先に止めるので、通るときの `git add` は承認された中身を索引に載せるだけで、作業ツリーを変えないためである。索引とは、git が次のコミットに入れる中身を控える場所で、git の文書では index と呼ぶ
- 引数のパスの扱いには、次の3つの例外がある
  - `bash` と `sh` が動かすスクリプトとして保護のパスを渡すコマンド(例 フックのテストを流す `bash .claude/hooks/tests/test-protect-main.sh`)は、そのファイルを書かないので通す
  - `perl` は、`-e` `-i` `-p` `-n` が無く、動かすファイルとして保護のパスを渡すときだけ通す
  - `cp` `install` `ln` `rsync` は、書き先(最後の引数か `-t` の値)だけを見る。`mv` は、元と書き先の両方を見る
- `bash .claude/scripts/parallel/session.sh entered-worktree` は、コマンドの文字に保護のパスが無いので通る。このコマンドが `.claude/settings.local.json` を移った先の worktree に写す。Claude Code が worktree を作るときに `.worktreeinclude` に従ってファイルを写す動きは、ツール呼び出しではないので、見張りのプログラムはこの動きを点検しない
- `bash .claude/scripts/gate-work/gate-work.sh` の呼び出しは、スクリプトのパスが承認された中身の会話の場所の中を指すときに、引数を見ずに通す
- 変数やコマンドの置き換えで書き先が決まらないコマンドは、通す。このコマンドで保護のパスが書き換わったときは、見張りのプログラムが、次の呼び出しの場所の点検で、書き換わった中身を見つける
- そのほかのツール(MCP の道具など): `tool_input` の文字の値に、保護のパスか `everywhere` のパスの絶対のパスがあれば止める

**git の決まり**(開発者の会話が使う場所の中で動く git のコマンド):

- 通す: `status` `diff` `log` `show` `rev-parse` `ls-files` `merge-base` `branch`(一覧) `add` `commit` `push` `restore --staged`、`worktree remove` と `worktree prune`
- `fetch`: refspec に `:` があり、書き先が `refs/remotes/origin/` か `refs/heads/` なら止める。それ以外は通す。refspec とは、`git fetch` に渡す、取ってくる ref と書き込む先の ref を `<元>:<先>` の形で書いた指定である
- `switch` `checkout <ブランチかコミット>` `reset --hard <コミット>` `stash push`: 行き先のコミット(`stash push` は HEAD)の保護のパスの組を、場所の点検の候補と比べ、同じものが無ければ止める
- `checkout <コミット> -- <パス>` と `restore --source <コミット> <パス>`: 保護のパスに触れるときは、取り出したあとの保護のパスの組を見込み、場所の点検の候補と比べる
- `merge <コミット>`: `git merge-tree --write-tree HEAD <コミット>` の木の保護のパスの組を候補と比べる。木とは、このコマンドが作る、取り込んだあとのファイルとフォルダの組である。衝突で木が決まらず、保護のパスが衝突に入るときは止める
- `rebase <上流>`: ブランチのコミット(`<上流>..HEAD`)が保護のパスに触れず、上流の組が候補のどれかと同じときに通す
- `cherry-pick` `revert`: 取り込むコミットの変更(`git diff-tree --name-only -r`)が保護のパスに触れなければ通す
- `am` `apply`: パッチのパス(`git apply --numstat`)が保護のパスに触れなければ通す
- `stash apply` `stash pop`: 控えのパス(`git stash show --include-untracked --name-only`)が保護のパスに触れなければ通す
- `rm` `mv`: 保護のパスに触れれば止める
- `clean`: 同じ引数に `-n` を足した見込みが保護のパスを出せば止める
- `worktree add <パス> <コミット>`: コミットの組が候補と同じでなければ止める。`worktree move` は止める
- `pull` は止め、`git fetch origin` と `git merge origin/main` に分けるよう理由に書く
- `update-ref` `symbolic-ref` `replace` `config` の書き込み、`remote set-url`、`--work-tree` と `--git-dir` の付いた呼び出し、`gh pr checkout`、知らない別名とサブコマンドは止める

**状態の持ち方**: 記録は、clone の共通の git のフォルダの `keirekipro-gate-guard/` の下に置く。形は「データの形」の節にある。記録が読めないときは、記録が無いものとして扱う。

**失敗したとき**: 見張りのプログラムは、失敗したときは、ツール呼び出しを通さずに止める。保護の一覧を読めないとき、git のコマンドが失敗したとき、JSON の入力を読めないときは、PreToolUse を止め、理由に `git fetch origin` と起動の部品の入れ直しの手順を書く。ただし、`git fetch origin` だけのコマンドは、どの失敗のときも通す。

### launch.sh と keirekipro-gate-guard.json(起動の部品)

対応する要件: 2.2, 2.4, 3.1

**役割**: 管理者の設定のファイル `keirekipro-gate-guard.json` は、PreToolUse(matcher `*`)、UserPromptSubmit、ConfigChange(matcher `project_settings`)のそれぞれに、起動のプログラムを動かすフックを持つ。起動のプログラムは、フックの入力が登録した clone に関わるかを決め、関わるときだけ見張りのプログラムを取り出して動かす。起動のプログラムは、止めるか通すかを自分で決めない。ただし、見張りのプログラムを取り出せないときと、見張りのプログラムが異常に終わったときは、PreToolUse を止める。

**いつ動くか**: すべての Claude Code の会話のすべてのツール呼び出しで動く。フックの時間の上限は30秒にする。

**呼び出し方**: 管理者の設定のフックのコマンドは、`bash "<管理者の設定のフォルダ>/keirekipro-gate-guard/launch.sh" <イベント名>` である。`<管理者の設定のフォルダ>` は、雛形では目印 `@@LAUNCHER_DIR@@` で、置くスクリプトが OS ごとの場所に置き換える。

起動のプログラムの手順:

1. 同じフォルダの `clones.txt` を読む。1行は、共通の git のフォルダと本体のフォルダをタブで区切った組である
2. 入力の `tool_name` が保護の一覧の `read_only_tools` に当たるときは、終了コード0ですぐ終わる。起動のプログラムは、この一覧を、登録した clone ごとに見張りのプログラムが書く `keirekipro-gate-guard/read-only-tools.txt` から読む
3. 入力の `cwd` と `CLAUDE_PROJECT_DIR` の共通の git のフォルダ(`git rev-parse --git-common-dir`)を求め、`clones.txt` と照らす。当たらなければ、入力の文字に、登録した clone の本体のフォルダか、見張りのプログラムが書く `keirekipro-gate-guard/worktrees.txt` の worktree のパスが含まれるかを見る。区切りの `\` と `/`、大文字と小文字の違いは同じに扱う。どれにも当たらなければ、終了コード0ですぐ終わる
4. 当たった clone で、`git show refs/remotes/origin/main:.claude/scripts/gate-guard/guard.pl` を一時ファイルに書き、`perl <一時ファイル> --event <イベント名> --clone <共通の git のフォルダ>` を動かし、一時ファイルを消す。見張りのプログラムの終了コードと出力を、そのまま返す
5. 見張りのプログラムを `refs/remotes/origin/main` から取り出せないときは、PreToolUse では、コマンドが `git fetch origin` だけのときを除いて、終了コード2で止め、`git fetch origin` を案内する

### install-launcher.sh(起動の部品を置くスクリプト)

対応する要件: 2.4

**役割**: 開発者は、このスクリプトを、各 PC で1回、管理者の権限で動かす。このスクリプトは、起動の部品を管理者の設定のフォルダに置き、clone を `clones.txt` に登録する。このスクリプトは、ほかの管理者の設定のファイルを書き換えない。

**権限**: 管理者の権限で動く。Windows では、Git Bash を管理者として実行して動かす。macOS と Linux では `sudo` で動かす。

**呼び出し方**: `bash .claude/scripts/gate-guard/install-launcher.sh install`、`add-clone <本体のフォルダ>`、`remove-clone <本体のフォルダ>`。

- `install`: OS ごとの管理者の設定のフォルダに、`managed-settings.d/keirekipro-gate-guard.json` と `keirekipro-gate-guard/launch.sh` を置き、このスクリプトを動かした clone を `keirekipro-gate-guard/clones.txt` に足す。管理者の設定のフォルダは、Windows では `C:\Program Files\ClaudeCode`、macOS では `/Library/Application Support/ClaudeCode`、Linux では `/etc/claude-code` である。雛形は、その clone の `refs/remotes/origin/main` から読み、作業ツリーからは読まない
- `add-clone` と `remove-clone`: `clones.txt` に、本体のフォルダの clone の行を足すか消す
- `uninstall`: `managed-settings.d/keirekipro-gate-guard.json` と `keirekipro-gate-guard/` を消す
- 何度動かしても同じ結果になる。同じ clone の行は1つに保つ
- 管理者の設定のフォルダは、テストのために環境変数 `KP_GATE_LAUNCHER_DIR` で置き換えられる

**失敗したとき**: 書き込めないときは、管理者の権限で動かすよう標準エラーに書いて、終了コード1で終わる。`refs/remotes/origin/main` に雛形が無いときは、`git fetch origin` を案内して終了コード1で終わる。

### check-gate-launcher.sh(起動の部品を確かめるフック)

対応する要件: 2.4

**役割**: このフックは、プロジェクトの設定の UserPromptSubmit で動き、この PC に起動の部品が置かれていて、この clone が登録されているかを確かめる。このフックは、次の3つのどれかに当たるときは、終了コード2で依頼を止め、開発者が打つ `install-launcher.sh` のコマンドを理由に書く。このフックは、起動の部品を自分で置かない。

- 起動の部品が置かれていない
- 置かれた中身が `refs/remotes/origin/main` の雛形から作った中身と違う
- この clone が登録されていない

**呼び出し方**: `bash "${CLAUDE_PROJECT_DIR}/.claude/hooks/check-gate-launcher.sh"`。管理者の設定のフォルダは、テストのために `KP_GATE_LAUNCHER_DIR` で置き換えられる。このフックは、`refs/remotes/origin/main` に雛形が無いときは、何もせずに通す。たとえば、この spec の PR が main に入る前は、雛形が無い。

### gate-work.sh(外の作業フォルダのスクリプト)

対応する要件: 1.1, 1.2, 1.3, 2.1, 3.2, 3.3

**役割**: このスクリプトは、外の作業フォルダを作り、外の作業フォルダの中で git とテストと shellcheck を動かし、外の作業フォルダを片付ける。このスクリプトは、会話の作業フォルダの中身を変えない。例外は `open` である。`open` は、会話の作業フォルダを、同じコミットの detached HEAD にする。detached HEAD とは、作業フォルダがブランチを取り出さずに、コミットだけを取り出している状態である。

**いつ動くか**: Claude が、gate-work のスキルの手順で、Bash で `bash .claude/scripts/gate-work/gate-work.sh <サブコマンド>` を単独のコマンドとして呼ぶ。この呼び出しは許可の一覧の1行に当たるので、Claude Code は、この呼び出しを動かしてよいかを尋ねない。

**呼び出し方**: 作業フォルダは、呼んだときの cwd の git の最上位(会話の作業フォルダ)で決める。外の作業フォルダの場所は `<会話の作業フォルダ>/.claude/worktrees/gate-work-<ブランチの名前の / を - に変えた文字>/` である。

- `open [<ブランチ>]`: 次の4つの動きをする
  - ブランチを省くと、会話の作業フォルダの今のブランチを使う
  - ブランチが会話の作業フォルダで取り出されているときは、会話の作業フォルダにコミットしていない変更が無いことを確かめ、会話の作業フォルダを `git switch --detach` で同じコミットにしてから、`git worktree add <外の作業フォルダ> <ブランチ>` する
  - 記録を書き、外の作業フォルダの絶対のパスを標準出力に出す
  - すでに記録があり、外の作業フォルダがあるときは、何もせずにその場所を出す
- `status`: 記録の中身と、外の作業フォルダの `git status --short` を出す
- `git <status|diff|log|show|add|rev-parse|ls-files|merge-base|fetch|merge> [引数]`: `git -C <外の作業フォルダ>` で動かす。`merge` は `origin/main` と `origin/<ブランチ>` だけを受け付ける
- `commit -F <メッセージのファイル>`: 外の作業フォルダのブランチが main なら拒む。それ以外は `git -C <外の作業フォルダ> commit -F <ファイル>` を動かす
- `push`: 外の作業フォルダのブランチが main なら拒む。それ以外は `git -C <外の作業フォルダ> push -u origin <ブランチ>` を動かす。強制の push はしない
- `run <外の作業フォルダの中の .sh の相対のパス> [引数]`: cwd を外の作業フォルダにして `bash <パス> [引数]` を動かす。Claude は、`run` を、`run-check.sh` と、`.claude/scripts/ship/` の下の push の前の3つのスクリプトと、検査と承認を待つスクリプトと、テストを動かすときに使う。パスが外の作業フォルダの外を指せば拒む
- `shellcheck`: 外の作業フォルダで、verify-all と同じ shellcheck のコマンドを動かす
- `container [-e <名前>=<値>]... [--platform <値>] <イメージ> <コマンド>`: `docker run --rm -v "<外の作業フォルダ>:/w:ro" [-e <名前>=<値>]... [--platform <値>] <イメージ> sh -c <コマンド>` を動かす。外の作業フォルダのパスは、Windows では `pwd -W` のドライブ文字の形にする。外の作業フォルダを読むだけの形でつなぐので、コンテナは外の作業フォルダを書き換えない。`-e` と `--platform` のほかの `docker run` の指定は拒む。このサブコマンドは、Docker のソケットを渡さない。このサブコマンドの呼び出しは、許可の一覧の1行に当たるので、自動の許可の判定を通らずに動く。`.github/CLAUDE.md` は、Docker のソケットを渡すコマンドを、自動の許可の判定に任せている。そのため、このサブコマンドをソケットを渡せる形にすると、ソケットを渡すコマンドが判定を通らずに動いてしまう
- `close`: 記録の外の作業フォルダにコミットしていない変更が無いことを確かめ、`git worktree remove` で外し、記録を消す。会話の作業フォルダは detached HEAD のまま残す

**状態の持ち方**: 記録は、共通の git のフォルダの `keirekipro-gate-work/<ブランチの名前から作った文字>.json` に置く。1つのブランチに外の作業フォルダは1つである。

**失敗したとき**: どのサブコマンドも、失敗した理由を「[gate-work]」で始まる文で標準エラーに書き、git の終了コードか1を返す。`open` は、途中で失敗したときに、会話の作業フォルダをもとのブランチに戻す。

### work-folder.sh(作業フォルダを決める部品)

対応する要件: 1.2

**役割**: この部品は、フックが読み込む関数 `kp_gate_work_folder <会話の作業フォルダ>` を持つ。この関数は、外の作業フォルダの記録のうち、`origin_folder` が会話の作業フォルダと同じで、`folder` がある記録を探し、外の作業フォルダの絶対のパスを1行出す。無ければ何も出さない。この部品は、記録を書かない。

**この部品を読み込むフック**: `check-verify-before-stop.sh`、`check-ship-watch-before-stop.sh`、`restore-after-compact.sh` が、この部品を読み込む。

### check-verify-before-stop.sh と check-ship-watch-before-stop.sh と restore-after-compact.sh(外の作業フォルダも見るように変える今あるフック)

対応する要件: 1.2

**役割**:

- `check-verify-before-stop.sh` は、会話の作業フォルダに加えて、外の作業フォルダがあるときは、外の作業フォルダのコミットしていない変更と、外の作業フォルダの `.claude/.state/gate-run-<領域>.txt` を同じ決まりで調べる
- `check-ship-watch-before-stop.sh` は、外の作業フォルダがあるときは、外の作業フォルダのブランチで PR を探す。このフックは、`.github/audit/required-checks.json` を、会話の作業フォルダから読む。会話の作業フォルダの `.github/audit/required-checks.json` は、承認された中身である
- `restore-after-compact.sh` は、外の作業フォルダがあるときは、その場所とブランチと、「編集は外の作業フォルダの絶対のパスに Edit と Write で行い、git とテストは gate-work.sh で動かす」の1行を差し込む
- `check-issue-labels.sh` は変えない。外の作業フォルダで作業しているときも、会話の cwd は会話の作業フォルダのままなので、`check-issue-labels.sh` は、会話の作業フォルダの承認された `.github/labels.json` を読む

### .claude/settings.json(会話の設定)

対応する要件: 1.1, 1.4

**役割**: Claude は、このファイルの禁止の設定から、ゲート設定ファイルの Edit と Write の行を消す。消すのは68行から129行である。会話の設定とフックの書き換えは、見張りのプログラムが止める。Claude は、許可の一覧に `Bash(bash .claude/scripts/gate-work/gate-work.sh *)` を足す。Claude は、UserPromptSubmit に `check-gate-launcher.sh` を、時間の上限10秒で足す。

### gate-work/SKILL.md・ship-it/SKILL.md・verify-all/SKILL.md・kiro-impl/SKILL.md・CLAUDE.md・.github/CLAUDE.md・ci-tool-fast-update/SKILL.md・ワークフロー設計.md・参加者セットアップ手順.md(会話の設定とフックを外の作業フォルダで変える手順と決まりを書く文書)

対応する要件: 1.1, 1.2, 1.3, 2.4, 3.2

**役割**:

- `.claude/skills/gate-work/SKILL.md` は、会話の設定とフックを変える作業の手順を書く。中身は次のとおりである
  - いつ使うか: 要件1の1に書いた、Claude がゲート設定ファイルを書き換えて PR を作る3つの場面で、変えるファイルに保護の一覧のパスがあるとき
  - 手順: 会話の作業フォルダの作業をコミットし、`gate-work.sh open` を呼び、以後の編集は外の作業フォルダの絶対のパスに Edit と Write で行う。git とテストは `gate-work.sh` で動かす。会話の設定とフックのほかの変更も、同じブランチで外の作業フォルダで続ける
  - してはいけないこと: 外の作業フォルダに `cd` したまま作業しない。会話の作業フォルダで保護のパスを書き換えない。見張りのプログラムが止めた書き換えを、別の道具や別のコマンドで通さない
  - 古いブランチを取り出すとき: `gate-work.sh open <ブランチ>` で外の作業フォルダに取り出し、`gate-work.sh git merge origin/main` と `gate-work.sh commit` で main を取り込んでから `close` し、そのあとで会話の場所でブランチを取り出す
  - 補助役に頼むとき: 依頼文に外の作業フォルダの絶対のパスと、編集と git とテストの動かし方を書く
  - 今の決まりが求める確認の動かし方: 要件1の2の確認を、決まりの置き場所ごとに次のとおり外の作業フォルダで動かす
    - verify-all の検査と、`/ship-it` の push の前の3つのスクリプトと、検査と承認を待つスクリプト: 下の ship-it と verify-all に足す手順のとおり、`gate-work.sh run` と `gate-work.sh shellcheck` で動かす
    - `.claude/hooks/tests/` と `.claude/scripts/*/tests/` のテスト: `gate-work.sh run <テストのパス>` で動かす
    - `.github/CLAUDE.md` の「シェルのスクリプトのテスト」と「期待一覧を変えるとき」のテストと、「CI で動くスクリプトを手元で確かめる」の「ランナーの CPU」の確認: `.github/CLAUDE.md` のコンテナのコマンドの `-e` と `--platform` の指定と、`sh -c` の中身を、`gate-work.sh container` に渡して動かす。PR を出す前に流す、GitHub Actions の環境変数を入れた形も、`-e` を渡して同じく動かす
    - 「CI で動くスクリプトを手元で確かめる」の「Linux のファイルの権限」の確認: Docker のソケットを渡すので、Claude は、`gate-work.sh container` を使わず、`.github/CLAUDE.md` のコマンドの `$(pwd -W)` を外の作業フォルダのドライブ文字の形の絶対のパスに置き換えたコマンドを、Bash で直に動かす。このコマンドは許可の一覧に当たらないので、今までどおり自動の許可の判定を通る。判定に止められたときの扱いは `.github/CLAUDE.md` のとおりである
- `.claude/skills/ship-it/SKILL.md` に、外の作業フォルダで作業しているときの手順の節を足す。足す節には、次の6つを書く
  - Claude は、verify-all と push の前の3つのスクリプトを `gate-work.sh run` で動かす
  - Claude は、先に `gate-work.sh commit` でコミットしてから、`code-review` を引数 `low origin/main...<ブランチ>` で呼ぶ
  - Claude は、`gate-work.sh push` で push し、会話の作業フォルダから `gh pr create --head <ブランチ>` で PR を作る
  - Claude は、手元での取り込みを `gate-work.sh git merge origin/main` で行う
  - Claude は、検査と承認を待つスクリプトを `gate-work.sh run` で動かす
  - Claude は、PR が main に入ったあとに `gate-work.sh close` を呼ぶ
- `.claude/skills/verify-all/SKILL.md` に、外の作業フォルダがあるときは、変更領域の判定を `gate-work.sh git` で行い、各 verify の `run-check.sh` を `gate-work.sh run .claude/scripts/parallel/run-check.sh <領域> <コマンド>` で、shellcheck を `gate-work.sh shellcheck` で動かすことを足す
- `.claude/skills/kiro-impl/SKILL.md` に、会話の設定とフックを変えるタスクでは gate-work のスキルに従うことを1行足す
- `CLAUDE.md` の自律動作の境界の「ゲート設定ファイル(次の箇条の一覧)は変更しない。変更が必要なときは理由を添えて人間に提案する」を、次の中身に書き換える。ゲート設定ファイルの変更が必要なときは、Claude は、理由を添えて人間に提案する。人間が提案に同意したとき、承認された spec のタスクがゲート設定ファイルの変更を含むとき、Issue の本文がゲート設定ファイルの変更を含むときは、Claude がゲート設定ファイルを書き換えて PR まで進める。Claude は、会話の設定とフックを、gate-work のスキルに従って外の作業フォルダで書き換え、見張りのプログラムが止めた書き換えを別の経路で通さない
- `.github/CLAUDE.md` の「書き込みと push」の節の、禁止の設定で止まることと、scratchpad で作って `cp` のコマンドを渡すことと、人間が置いたあとに `cmp` で確かめることの箇条を消し、`.github/labels.json` と `.github/audit/required-checks.json` は gate-work のスキルに従うことと、見張りのプログラムが止めた書き込みを別の経路で通さないことを書く
- `.claude/skills/ci-tool-fast-update/SKILL.md` の Step 4 の、`ci` の組のファイルは Claude が書けないことと、所有者に `cp` のコマンドを示すことと、所有者が置いたあとに確かめることの3つの箇条を、Claude が作業フォルダの `ci` の組のファイルの版の行を Edit で直し、`git diff` で版の文字列だけが変わったことを確かめる手順に書き換える
- `doc/インフラ設計/Github Actions設計/ワークフロー設計.md` の2.1 の表の「チェック設定の保護」の行の「CODEOWNERS + settings.jsonの編集拒否」を、CODEOWNERS の承認と、会話の設定とフックの書き換えを見張りのプログラムが止めることに書き換える。同じファイルの4の項の、`.claude/settings.json` が `.github/**` の Edit と Write を拒否するという文と、本来の手順を「人間が配置する」とした文を、この設計で禁止の設定からゲート設定ファイルの行を消したことと、会話の設定とフックの書き換えは見張りのプログラムが止めることに書き換える。所有者の承認が本体の守りであるという文は残す
- `doc/開発フロー/参加者セットアップ手順.md` の、Claude Code を入れる手順のあとに、次の2つを足す
  - 開発者が clone のフォルダで `bash .claude/scripts/gate-guard/install-launcher.sh install` を管理者の権限で打つ手順。Windows では Git Bash を管理者として実行し、macOS と Linux では `sudo` を付ける
  - 置けたことの確かめ方。会話を始めて依頼が `check-gate-launcher.sh` に止められないことと、会話の場所の `.claude/settings.json` への Edit が見張りのプログラムに止められることを見る

## データの形

見張りの記録(`<共通の git のフォルダ>/keirekipro-gate-guard/`):

- `places/<場所の鍵>.json`: `{"folder": "<場所の絶対のパス>", "base": "<コミット>", "updated_at": "<ISO 8601>"}`。場所の鍵は、正規化した場所のパスの SHA-1 の16進の文字である
- `sessions/<session_id>.json`: `{"cwd_place": "<場所の絶対のパス>", "cwd_base": "<コミット>", "updated_at": "<ISO 8601>"}`
- `cache/<場所の鍵>.json`: `{"head": "<コミット>", "origin_main": "<コミット>", "base": "<コミット>", "stat": "<保護のパスの各ファイルのパスと大きさと更新時刻をつないだ文字の SHA-1>", "approved_by": "<一致した候補のコミット>"}`。`head` と `origin_main` と `base` と `stat` が今と同じときは、見張りのプログラムは、git のコマンドで比べる処理を省いて、前の結果を使う。承認されていない結果はキャッシュしない
- `worktrees.txt`: 1行に1つ、`git worktree list --porcelain` の作業ツリーの絶対のパス。見張りのプログラムが動くたびに書き直す。起動のプログラムが、cwd が登録した clone の外の会話の入力を照らすときに読む
- `read-only-tools.txt`: 保護の一覧の `read_only_tools` を1行に1つ。見張りのプログラムが動くたびに書き直す
- `lock/`: 記録を書くときに `mkdir` で作る錠のフォルダ。10秒より古い錠は壊れたものとして消す

外の作業フォルダの記録(`<共通の git のフォルダ>/keirekipro-gate-work/<ブランチの名前から作った文字>.json`):

- `{"branch": "<ブランチ>", "folder": "<外の作業フォルダの絶対のパス>", "origin_folder": "<会話の作業フォルダの絶対のパス>", "created_at": "<ISO 8601>"}`

起動の部品のフォルダ(`<管理者の設定のフォルダ>/keirekipro-gate-guard/`):

- `launch.sh`: 起動のプログラム
- `clones.txt`: 1行に `<共通の git のフォルダ>\t<本体のフォルダ>`。パスは `/` の区切りにそろえる

## 失敗したときの扱い

- 見張りのプログラムが止めすぎたとき(承認された中身を承認されていない中身と見たとき): 多くは手元の `refs/remotes/origin/main` が古いことが原因なので、`git fetch origin` を最初の戻し方として書く
- 起動の部品が古いとき: `check-gate-launcher.sh` が依頼を止め、`install-launcher.sh install` の入れ直しを案内する
- 外の作業フォルダの記録と、実際の worktree が食い違うとき: 見張りのプログラムは、その worktree を外の作業フォルダとして扱わず、開発者の会話が使う場所として守る。`gate-work.sh status` が食い違いを示し、`close` で片付ける

## テストの方針

テストはホストの bash で `bash <テストのファイル>` で流す。どのテストのファイルも、環境変数 `KP_TEST_CASE` に場合の名前があれば、その場合だけを流す。テストは、一時的なフォルダに bare の origin と clone と worktree を作り、本物の管理者の設定のフォルダに触れない。

- 単体テスト(`test-guard.sh`)
  - 書き換えの点検: Edit と Write と NotebookEdit が、本体のフォルダと会話の worktree の保護のパスで止まり、外の作業フォルダの保護のパスで通り、どこかの `settings.local.json` で止まる(要件3の1、3の3、3の4)
  - 保護の一覧に無いゲート設定ファイル: 会話の場所の `.github/workflows/` の下と、frontend と backend の品質チェックの設定ファイルへの Edit と Write と Bash の書き込みが通り、保護の一覧の `.github/labels.json` と `.github/audit/required-checks.json` への書き込みが止まる(要件1の4、3の1)
  - `bash .claude/scripts/parallel/session.sh entered-worktree` の呼び出しが通る(要件3の4)
  - パスの正規化: `\` の区切り、`..`、大文字と小文字の違い(`KP_GUARD_OS` で Windows と macOS と Linux を真似る)で、止める判定が変わらない(要件2の4、3の1)
  - Bash の点検: `cp` `sed -i` `perl -i` `tee` とリダイレクトの書き先が保護のパスのとき止まり、読むだけのコマンドは通る。`cd` のあとの相対のパスを追う(要件3の1)
  - git の決まり: 承認された中身になる `git merge origin/main` が通り、main に入っていないコミットの取り込み、古い main のコミットからの `checkout -- <パス>`、古いブランチの `switch`、`pull` が止まる(要件3の1、3の2)
  - 場所の点検: もとになった main のコミットと同じ組、より新しい main の組は通り、混ぜた組、古い組、まだ追われていないフックのファイルがあるときは止まり、止めたあとも読むだけのツールと `git fetch origin` は通る(要件2の1、2の3、2の5)
  - 会話の移動: 会話の記録の場所より古い worktree への cwd の移動と EnterWorktree が止まる(要件2の5)
- 単体テスト(`test-protected-closure.sh`): `.claude/settings.json` のフックのコマンドから、読み込むファイルと動かすファイルと読むデータのファイルを `.` `perl` `bash` `$(dirname "$0")` の参照でたどり、届くファイルがすべて保護の一覧の `protected` か `everywhere` に入り、`unreached` のファイルに届かないことを確かめる。`.kiro/` の下と `*.md` は除く(要件3の1)
- 単体テスト(`test-gate-work.sh`): `open` が会話の作業フォルダを同じコミットの detached HEAD にし、外の作業フォルダを作る。コミットしていない変更があると `open` が拒む。`commit` と `push` が main で拒む。`run` が外の作業フォルダの外のパスを拒む。`container` が、PATH に置いた偽の `docker` に、外の作業フォルダを `:ro` でつなぐ引数と、渡した `-e` と `--platform` を渡し、ほかの `docker run` の指定(`-v` など)を拒む。`close` が外し、記録を消す(要件1の1、1の2、2の1)
- 単体テスト(`test-install-launcher.sh` `test-launch.sh` `test-check-gate-launcher.sh`): `KP_GATE_LAUNCHER_DIR` の一時的なフォルダに置き、何度動かしても `clones.txt` の行が1つである。起動のプログラムが登録していない clone ですぐ終わり、`origin/main` に見張りのプログラムが無いときに止める。フックが、置かれていないときと中身が古いときに依頼を止める(要件2の2、2の4)
- 単体テスト(今あるフックのテスト): `test-check-verify-before-stop.sh` は外の作業フォルダのコミットしていない変更を見つける。`test-check-ship-watch-before-stop.sh` は外の作業フォルダのブランチで PR を探す。`test-restore-after-compact.sh` は外の作業フォルダの行を差し込む。`test-work-folder.sh` は記録から外の作業フォルダを返す(要件1の2)
- 結合テスト(`test-guard.sh` の場合 `flow-*`): 外の作業フォルダを開き、保護のパスを書き換えてコミットし、`origin` に push し、`origin` の main に取り込まれたあとに会話の場所で `git merge origin/main` が通るまでの流れを、見張りのプログラムに入力の JSON を渡して確かめる(要件1の1、2の1、2の3)
- 性能のテスト(`test-guard.sh` の場合 `perf`): 保護のパスに触れない Edit の呼び出しを20回続け、キャッシュがあるときの1回の時間の平均が1秒以内であることを確かめる
- テストを流す環境: 実装する PC のシェル(Windows では Git Bash)で流す。大きなまとまりの最後のタスクで、`docker run --rm -v "<フォルダ>:/src:ro" alpine:3` で写しを読むだけの形で渡し、`apk add --no-cache bash perl git` のあとで Linux で流す。同じく `bash:3.2` のコンテナで、`apk add --no-cache perl git` のあとで macOS の bash の版で流す。shellcheck は `koalaman/shellcheck:v0.11.0` で流す
- 実装の前に試すこと: 次のことは、Claude Code の文書では決まらない。次のことのどれかが、この設計が見込んだ動きと違うと、Claude は、設計を最初から作り直すことになる。そのため、開発者が、実装の最初のタスクで、ほかのタスクの前に、自分の PC で試す。Claude は、試しに使う管理者の設定のファイルと手順を用意して止まる。このファイルのフックは、呼ばれたことを一時ファイルに書き、決めた場合に終了コード2で終わるだけである。開発者は、管理者の権限でこのファイルを置いて試す。Claude は、試した日付と手順と結果を research.md に控える。試したあと、開発者は試しのファイルを消す
  - 管理者の設定の `managed-settings.d/` に置いたフックが、デスクトップアプリの worktree の会話、本体のフォルダの会話、ターミナルの会話のどれでも動く(要件2の2)
  - プロジェクトの設定に `disableAllHooks` を書いた場所で始めた会話でも、そのフックが動く(要件2の2)
  - そのフックが終了コード2で終わると、`bypassPermissions` と自動のモードと既定のモードの会話で、ツール呼び出しが止まる。同じ呼び出しに、プロジェクトの設定の通すフックがあっても止まる(要件2の1)
  - ConfigChange のフックが終了コード2で終わると、`.claude/settings.json` の読み直しが止まる(要件2の5)
  - `.claude/worktrees/` の下の worktree の `.claude/hooks/` の下と `.claude/settings.json` への Edit と Write は、会話のモードごとに次のとおりに動く(要件1の1)
    - 既定のモードの会話では、Claude Code は、その worktree の中の `.claude` のフォルダを守るフォルダとして扱い、書き込んでよいかを開発者に尋ねる。開発者は、実装の最初のタスクで、`.claude/hooks/` の下への Write と、`.claude/settings.json` への Edit と Write を試し、Claude Code が尋ねることを確かめた。`.claude/hooks/` の下への Edit は、先の Write を開発者が断ってファイルが無かったので、Claude Code が尋ねるかを確かめられなかった。尋ねる画面は、許可する選択肢と、その会話の間 `.claude` のフォルダへの書き込みを許す選択肢と、断る選択肢を示した
    - `acceptEdits` のモードの会話でも、Claude Code は同じく尋ねる。開発者が許可を押すと、Claude Code は書き込む。この2つは、Claude Code の文書と尋ねる画面の選択肢から読んだことで、試していない
    - 開発者が許可を押す作業は、ファイルを置く作業ではないので、所有者にファイルを置くよう頼まずに Claude が PR を作るという要件1の1を満たす
    - 自動のモードの会話では、Claude Code の自動の許可の判定が、書き込みを通すかを決める。Claude がこの設計を書くときに試したときは、どれも尋ねられずに通った
    - `bypassPermissions` のモードの会話では、Claude Code の文書のとおり、尋ねられずに通る
    - 試した結果は、research.md の「設計を書くときに試したこと」と「実装の前に試したこと」にある
- 手で確かめる手順: 次のことは、テストで真似られないので、開発者が自分の PC で確かめる。Claude は手順を示して止まり、結果を受けてから出荷する。開発者は、使い捨ての bare の origin にこの spec のブランチを main として push し、そこから作った clone で `install-launcher.sh install` を管理者の権限で打って、その clone で次のことを確かめる。確かめたあとは、開発者が `install-launcher.sh uninstall` を管理者の権限で打って起動の部品を消し、使い捨ての clone と origin を消す
  - 本物の管理者の設定のフォルダに置いた起動の部品と見張りのプログラムが、5つの会話の始め方のどれでも、保護のパスへの書き込みを止める(要件2の2)
  - 見張りのプログラムの ConfigChange が、承認されていない `.claude/settings.json` の読み直しを止める(要件2の5)
- macOS と Linux の PC: Claude が確認に使える PC は Windows の PC だけなので、本物の管理者の設定のフォルダでの確認は、Windows の PC だけで行う。macOS と Linux では、パスの扱いをテストの `KP_GUARD_OS` とコンテナで確かめる。macOS か Linux の開発者が加わったときは、その開発者が、参加者セットアップ手順に足す確認の手順で、起動の部品が保護のパスへの書き込みを止めることを確かめる(要件2の4)

## 安全

- 想定する脅威は、Claude が、決まりを守らずに、または誤って、開発者の会話の設定とフックを承認なしに変えることである。悪意のある開発者は想定しない。管理者の権限を持つ開発者は、起動の部品を書き換えられる
- 見張りのプログラムと保護の一覧は、手元の `refs/remotes/origin/main` から読む。`refs/remotes/origin/main` は git のフォルダの中にあり、書き換えの点検が git のフォルダの中への書き込みと `update-ref` と refspec の付いた `fetch` を止める
- 残る穴は次のとおりである
  - 見張りのプログラムが見分けられないプログラムが、`refs/remotes/origin/main` か見張りの記録を直接書き換えると、比べる基準が狂う。同じ利用者の権限で動くプログラムからは防げない
  - ブランチを取り出した場所で始めた会話では、そのブランチの SessionStart のフックが、見張りのプログラムより先に動く。SessionStart は止められないためである。そのあとのツール呼び出しは、場所の点検が止める
  - 起動の部品を置いていない PC では、見張りのプログラムが動かない。`check-gate-launcher.sh` は依頼を止めるが、取り出したブランチの `.claude/settings.json` がこのフックを消していれば、依頼は止まらない
  - 起動のプログラムの呼び出しが、フックの時間の上限の30秒を超えると、Claude Code は、そのツール呼び出しを止めずに通す
  - 外の作業フォルダで `gate-work.sh run` が動かす、承認されていないスクリプトが、会話の場所の保護のパスを書き換えること。書き換えの点検はコマンドの中身を見ないので、見張りのプログラムは、次の呼び出しの場所の点検で、書き換わった中身を見つける
  - 見張りのプログラムが git のコマンドと見分けられない書き方で動いた git が、会話の場所の保護のパスを書き換えること。たとえば、git の前に別のコマンドを付けて動かす書き方である。git の決まりはコマンドの文字から行き先を見込むので、見張りのプログラムは、この書き方の git を git の決まりで止められない。見張りのプログラムは、次の呼び出しの場所の点検で、書き換わった中身を見つける

## 性能

- 目標: 起動のプログラムと見張りのプログラムの1回の呼び出しを、Windows の PC で1秒以内にする。登録していない clone の会話では、起動のプログラムは、git のコマンドを2回動かし、`clones.txt` と `worktrees.txt` を読むだけで終わる。2回の git のコマンドは、cwd の共通の git のフォルダと、`CLAUDE_PROJECT_DIR` の共通の git のフォルダを求める
- 測り方: 性能のテストの場合 `perf` で、キャッシュがあるときの平均を測る
- キャッシュ: 見張りのプログラムは、場所の点検の結果を、「データの形」の節の `cache/<場所の鍵>.json` の決まりのとおり使い回す

## 移行

```mermaid
flowchart TD
    A[この spec の PR を今の決まりで作る 所有者が最後にもう1回ファイルを置く] --> B[所有者が PR を承認し main に入る]
    B --> C[各開発者が git fetch origin のあと install-launcher.sh install を管理者の権限で動かす]
    C --> D[check-gate-launcher.sh が置かれたことを確かめ 依頼が通る]
    D --> E[以後のゲート設定ファイルの変更は gate-work のスキルで進める]
```

- この spec の PR は、今の禁止の設定が止めるファイルを変える。そのため、今の決まりのとおり、Claude が scratchpad で完成版を作る。所有者は、Claude が作った完成版のファイルを置く。所有者が置くファイルは、`.claude/settings.json`、`.github/CLAUDE.md`、新しく作る `.claude/hooks/check-gate-launcher.sh` `.claude/hooks/work-folder.sh` `.claude/hooks/tests/test-check-gate-launcher.sh` `.claude/hooks/tests/test-work-folder.sh`、変える `.claude/hooks/check-verify-before-stop.sh` `.claude/hooks/check-ship-watch-before-stop.sh` `.claude/hooks/restore-after-compact.sh` `.claude/hooks/tests/test-check-verify-before-stop.sh` `.claude/hooks/tests/test-check-ship-watch-before-stop.sh` `.claude/hooks/tests/test-restore-after-compact.sh` である。所有者がファイルを置くのは、この PR が最後である
- 各開発者は、PR が main に入ってから起動の部品を置く。`install-launcher.sh` は雛形を `refs/remotes/origin/main` から読むので、本物の clone からは、main に入る前には置けない
- PR が main に入ってから起動の部品を置くまでの間は、新しい `.claude/settings.json` の `check-gate-launcher.sh` が依頼を止める。その間、Claude は作業をしない
- 今ある worktree には見張りの記録が無いので、見張りのプログラムは、はじめは、それぞれの場所のもとになった main のコミットを基準にする
- 元に戻すときは、所有者が、この spec の変更を戻す PR を承認して main に入れ、各開発者が `install-launcher.sh uninstall` を管理者の権限で動かす
