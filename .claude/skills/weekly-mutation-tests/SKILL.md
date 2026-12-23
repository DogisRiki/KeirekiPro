---
name: weekly-mutation-tests
description: Claude が週に1回、frontend の全体の変異テストの結果から価値の高い箇所を多くても20か所選び、テストを足す PR を1つ出す手順。次の3つの場面で必ず使う。アプリの定期タスクが、週1回のテスト足しを始めたとき。開発者が「週1回のテスト足しをこの PC に登録して」のように、登録を頼んだとき。ラベル mutation-survivors の Issue に着手するとき。
---

# weekly-mutation-tests

変異テストは、コードを1か所だけ書き換えてテストを流し、テストが失敗するかを見る検査である。書き換えてもテストが失敗しない箇所は、壊れても気づけない。
Claude は、このスキルで、毎週土曜の全体の測定(`.github/workflows/mutation-report.yaml`)の結果から箇所を選び、壊れたら気づくテストを足す。箇所を選ぶこと、足したテストが気づくかを確かめること、記録を書くことは、プログラム `mutation-tests.pl` が行う。

開発者が登録を頼んだときは、下の「登録」の節だけを行う。ラベル `mutation-survivors` の Issue に着手したときは、「途中で止まった Issue に着手したとき」の節を読む。それ以外のときは、「テスト足しの手順」を手順1から順に行う。

## 守ること

- Claude は、テストのファイルだけを変える。アプリのコードと設定のファイルは、テストを書きやすくするためでも変えない
- 今の動きが誤りに見える箇所では、Claude は、その動きに合わせたテストを足さず、不具合として起票する。誤った動きをテストが正しいものとして固めると、あとで直す人が、テストの失敗を見て直しをやめるためである
- まだ直していないセキュリティの穴を見つけたら、Claude は、Issue にも PR にも記録にも書かず、最後のチャットにだけ書く
- 選ばなかった箇所の一覧を、Claude は、Issue にも PR にも書かない。次の週の測定で選び直すためである
- `mutation-tests.pl` が 2 で終わったときは、決まりに合わないので進めないという判定である。Claude は、標準エラーの理由を読み、直せるなら直し、直せないなら止まる。判定を避けて別の方法で進めない
- `mutation-tests.pl` か `gh` が同じ失敗を3回続けたら、Claude は止まり、何が失敗したかをチャットに書く

`mutation-tests.pl` は `perl .claude/scripts/mutation/mutation-tests.pl` を指す。`<W>` は `frontend/reports/weekly-mutation-tests` を指す。

## テスト足しの手順

### 手順1 箇所を選ぶ

1. Claude は、作業フォルダが worktree であることを `bash .claude/scripts/parallel/session.sh folder-kind` で確かめてから、`mutation-tests.pl pick` を打つ。品質チェックの順番待ちで長くかかることがあるので、Bash の `run_in_background` で動かす
2. 2 で終わったときは、今週の分が終わっているか、ほかの会話か PC が進めているか、frontend を測り終えた新しい測定が無い。Claude は、理由をチャットに書いて終える
3. 選んだ箇所が0のときは、Claude は、`{"rows":[]}` を `<W>/plan.json` に書いて `mutation-tests.pl check` を打ち、手順6へ進む
4. Claude は、`git switch --no-track -c test/weekly-mutation-tests-<今日の日付 YYYYMMDD> origin/main` でブランチを作る

### 手順2 箇所ごとに決める

Claude は、`<W>/picked.json` の `spots` の箇所と、その `mutants` の書き換えを1つずつ読む。`original` が今のコード、`replacement` が書き換えたあとのコードである。Claude は、コードと、そのコードを使う側と、今あるテストを読み、書き換えごとに、次のどれかに決める。

| `kind` | 決め方 |
|---|---|
| `test` | 書き換えるとアプリの動きが変わり、今の動きが正しい。テストを足す |
| `same` | 書き換えても、利用者から見える動きも、サーバーに送るものも変わらない |
| `look` | 変わるのが、見た目の指定か表示の文言だけである |
| `bug` | 今の動きが誤りに見える。セキュリティの穴を除く |
| `held` | まだ直していないセキュリティの穴に関わる |

見た目の指定だけか文言だけの箇所は、テストを足す箇所に選ばない。プログラムは、ほかのファイルの部品に渡した先で見た目にだけ使われる値などを外しきれないので、Claude が次のとおりに替える。

1. Claude は、すべての書き換えが `look` になる箇所を集め、`mutation-tests.pl look --id <箇所の ID>,<箇所の ID>` を打つ。プログラムは、その箇所を外し、次の候補を `<W>/picked.json` に足して、足した箇所の ID を `added` に出す
2. Claude は、足した箇所も同じように読み、すべての書き換えが `look` になる箇所が無くなるまで繰り返す
3. 選んだ箇所が0になったら、Claude は、手順1の3のとおりに進める

今の動きが正しいかは、書き換える前のコードからではなく、画面の目的、関わる Issue、文書、サーバーの決まりから決める。`bug` に決めたら、Claude は、file-issue のスキルの「Claude が見つけた問題を起票するとき」のとおりに起票し、番号を控える。`held` に決めたら、Claude は、起票せず、テストも足さず、最後のチャットに書く。`held` が1つでもある箇所は、すべての書き換えを `held` にする。プログラムは、`held` の箇所を PR の本文にも記録にも書かない。

### 手順3 テストを書く

1. Claude は、`test` に決めた書き換えに気づくテストを書く。今あるテストのファイルに足し、無いときだけ新しいファイルを作る。書き方は `frontend/CLAUDE.md` に従う
2. 1つのテストが、同じ動きの書き換えをいくつ見つけてもよい。Claude は、書き換えの数だけテストを増やさない
3. Claude は、利用者から見える結果か、サーバーに送るものを確かめる。コードの中の値や、呼んだ順番だけを確かめるテストを書かない
4. Claude は、変えたテストのファイルを `bash .claude/scripts/parallel/run-check.sh frontend pnpm exec vitest run <ファイル>` で流し、通ることを確かめる

### 手順4 テストが気づくかを確かめる

Claude は、選んだ箇所のすべての書き換えの結果を、次の形で `<W>/plan.json` に書き、`mutation-tests.pl check` を Bash の `run_in_background` で動かす。プログラムは、作業フォルダの外の写しでコードを1つずつ書き換え、足したテストが失敗することを確かめる。気づかないテストがあれば、Claude は、テストを直してから動かし直す。

```json
{"rows": [
  {"id": "<箇所の ID>", "mutant": 1, "kind": "test", "file": "src/features/x/__tests__/y.test.ts", "name": "<describe の名前> > <it の名前>"},
  {"id": "<箇所の ID>", "mutant": 2, "kind": "same", "reason": "<理由>"},
  {"id": "<箇所の ID>", "mutant": 1, "kind": "bug", "reason": "<理由>", "issue": 123}
]}
```

`test` に決めた書き換えが1つも無いときは、Claude は、手順5を行わず、PR を出さずに手順6へ進む。

### 手順5 PR を出す

1. Claude は、file-issue のスキルで Issue を1つ起票する。ラベルには、`mutation-survivors` を足す。「きっかけ」には「週1回のテスト足しで、AI が全体の変異テストの結果から選んだ」と書く。「どうなれば解決か」には、次の項目を書く。この項目はこのスキルが決めた終わりの形なので、所有者に尋ねない
   - PR が変えたのは、テストのファイルだけである
   - PR の本文の「足したテスト」の表のテストは、表の箇所を書き換えると失敗する
   - PR の本文の「テストを足さなかった変異」に、1つずつ理由がある
2. Claude は、`bash .claude/scripts/parallel/session.sh claim <Issue の番号> --branch <ブランチ> --session <このセッションの ID>` で記録し、`/ship-it` で出荷する
3. Claude は、`/ship-it` の push の直前に `mutation-tests.pl body --out <ファイル>` を打ち、出たファイルの中身を PR の本文の最初に入れる。`/ship-it` の途中でテストを直したときは、`check` を動かし直してから打つ。2 で終わり、理由が今週の PR がすでにあることだったときは、Claude は、push も PR の作成もせず、起票した Issue にそのことをコメントして閉じ、今週の PR の番号をチャットに書いて終える。選んだ箇所は、次の測定で選び直される
4. Claude は、PR を作ったら、マージを待たずに手順6と手順7を行い、そのあとで `/ship-it` の見届けを続ける

### 手順6 記録する

Claude は、`mutation-tests.pl publish --pr <PR の番号>` を打つ。PR を出さなかったときは `--pr` を付けない。このプログラムは、結果の数を Issue「週1回のテスト足しの記録」のコメントに書く。記録された箇所は、次の週から選ばれない。

### 手順7 上限の数を見直す

`publish` の出力の `review` が `null` のときは、Claude は、この手順を行わない。`review` には、動き始めてから4週間たったときに1度だけ、週ごとの数が入る。

1. Claude は、週ごとに、選んだ箇所の数、テストを足した箇所の数、足さなかった箇所の数、候補の数、PR が CI で落ちたかを読み、1回に扱う箇所の上限(`review` の `limit`)を増やす、減らす、変えない、のどれがよいかを決める
2. Claude は、file-issue のスキルで、題名を「週1回のテスト足しで1回に扱う箇所の上限を見直す」にして起票する。「## 調べた事実」に週ごとの数の表を、「## 案」に、推奨する数と理由と、数を変えるかは所有者が決めることを書く
3. Claude は、`mutation-tests.pl reviewed --issue <番号>` を打ち、最後のチャットにも、数の表と案を書く

### 手順8 チャットに書く

Claude は、テストを足した箇所の数、足さなかった箇所の数、PR、起票した不具合の Issue を、短く書いて終える。

## 途中で止まった Issue に着手したとき

ラベル `mutation-survivors` の Issue は、手順5で作られる。閉じずに残っているのは、PR を出す前か、マージの前に止まったときである。Claude は、Issue の「どうなれば解決か」を合格の条件にし、次のとおりに進める。

- PR があれば、Claude は、そのブランチのテストを使い、Issue の項目を満たすところから続ける
- PR が無く、作りかけのブランチと `<W>/picked.json` が作業フォルダに残っていれば、Claude は、続きから進め、手順5の3のとおりに PR を出す。`body` を打たずに PR を作らない。1週間に出す PR を1つまでにするためである
- どちらでもなければ、選んだ箇所の記録が残っていないので、Claude は、Issue にそのことをコメントし、PR を出さずに Issue を閉じる。同じ箇所は、次の週の測定で選び直される

## 登録

開発者が、アプリの Claude Code で会話を開き、登録を頼んだときに行う。2台以上の PC で登録しても、1週間に進めるのは、先に始めた1つの会話だけである。

1. Claude は、`list_scheduled_tasks` で、`keirekipro-weekly-mutation-tests` がすでにあるかを見る。あれば、登録済みであることと次に動く時刻を書いて終える
2. Claude は、会話の作業フォルダが本体のフォルダでも worktree でも、`create_scheduled_task` を次の中身で呼ぶ
   - `taskId`: `keirekipro-weekly-mutation-tests`、`title`: `KeirekiPro Weekly Mutation Tests`、`description`: `全体の変異テストの結果から箇所を選び、テストを足す PR を1つ出す`
   - `cronExpression`: `0 10 * * 0`
   - `prompt`: 次の文

     ```text
     KeirekiPro の週1回のテスト足しをしてください。所有者はこの会話を見ていないので、途中で尋ねずに最後まで進めてください。所有者に見せる文は日本語で書いてください。
     1. EnterWorktree に name として weekly-mutation-tests-<今日の日付 YYYYMMDD>-<6桁の乱数の16進数> を渡し、新しい worktree に移ります。
     2. bash .claude/scripts/parallel/session.sh entered-worktree --session <このセッションのID> を打ちます。
     3. git fetch origin を打ち、続けて git switch --detach origin/main を打ちます。
     4. .claude/skills/weekly-mutation-tests/SKILL.md を全文読み、「テスト足しの手順」のとおりに進めます。ファイルが無ければ、何もせずに終えます。
     どれかが失敗したら、先へ進まず、何が失敗したかを書いて終えます。
     ```

3. Claude は、ツールの出力に「saved in Auto mode」とあるかを見る。無ければ、テスト足しが許可を尋ねる画面で止まるので、Claude は、`doc/開発フロー/参加者セットアップ手順.md` の「権限を自動に変える」の手順を返事に全部写し、その操作を開発者に頼む。`update_scheduled_task` では権限の設定を変えられないためである
4. Claude は、`list_scheduled_tasks` で次に動く時刻を確かめ、開発者に次のことを書く
   - 毎週日曜の朝10時ごろに動くこと
   - その時刻に PC が眠っているかアプリが閉じていたときは、次にアプリを開いたあとに1回動くこと。7日より遅れた回は動かないこと
