# タスク

Claude は、design.md の「移行」の節の8つの PR に合わせて、大タスク1つにつき PR を1つ出す。大タスクの番号は、PR を出す順番と同じである。

大タスク2から8の小タスクには、前の大タスクの PR が main に入るまで Claude がその小タスクを進めないことを示す `_保留:_` の行がある。タスク2.4には、Dependabot の定期の実行を待つための、別の `_保留:_` の行がある。

この spec の進め方は、末尾の「実装のメモ」に書いてある。

- [x] 1. 1つ目の PR で、基準を記録し、比べる E2E のテストと、まだ確かめていない動きのテストを入れる
- [x] 1.1 比べる E2E のテストの土台を作る

  Claude は、比べる E2E のテストの土台として、`frontend/e2e/regression/regression.spec.ts` と `fixtures.ts` と `operations.ts` を作る。比べる E2E のテストとは、入れ替えの前とあとで、画面が backend に送る要求と Google Analytics に送る情報を操作ごとに記録して比べ、19の行き先の画面の写真を撮る E2E のテストを指す。土台は、画面を `https://app.keirekipro.click` で開き、`/api/` で始まる要求に `fixtures.ts` の決めた答えを返して記録し、ほかの要求には、手元の 4173 番のポートで動かした、組み立てたあとの画面から取った答えを返す。土台は、Cookie `XSRF-TOKEN` を決めた値で入れておき、Google の測定の仕組みの読み込みに空の答えを返し、`window.dataLayer` の値を読む。土台は、design.md の「比べる E2E のテストの記録」の形で、操作ごとに要求を記録する。土台は、multipart の本文を部分ごとに記録し、ファイルの部分を SHA-256 の値で記録し、境界の文字列を記録しない。multipart の本文とは、画像のファイルと文字の欄のように種類の違う部分を、1つの要求にまとめて送る本文を指す。SHA-256 の値は、ファイルの中身から計算する決まった長さの文字列で、中身が同じなら同じ値になる。境界の文字列は、部分と部分の間に置く区切りの文字列で、送るたびに変わる。土台は、記録を `baseline/requests.json` と比べ、違えば失敗し、基準のファイルが無ければ記録を Playwright の報告に添えて失敗する。Claude は、このタスクでは、比べる E2E のテストに、最初の画面を開く操作だけを1つ入れる。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec playwright test --list` が、比べる E2E のテストの「最初の画面を開く」の場合を一覧に出す
  - 受入基準とテストの対応: 要件1の受入基準8の4つ目(要求をブラウザが送り出した形のまま操作ごとに記録し、前とあとで比べる)は、このタスクの土台を使うタスク1.2から1.4の場合で確かめる。このタスクは道具を作るタスクなので、受入基準を直接確かめる場合は無い
  - _要件: 1.8_

- [x] 1.2 ログインと2段階認証と会員の操作を比べる E2E のテストに足す

  Claude は、`operations.ts` と `fixtures.ts` に、ログイン、2段階認証、会員の登録、メールの確認、メールとパスワードの設定、パスワードの再設定の依頼と再設定と変更、ログアウトの操作を足す。Claude は、ログインの期限切れの操作を2つ足す。1つ目は、要求に 401 が返ったあとに、トークンの取り直しが成功し、画面が元の要求を送り直す操作である。2つ目は、取り直しが失敗し、ログインの画面に移って知らせを出す操作である。取り直しの間に別の要求にも 401 が返る操作は、design.md の「変わる動きの一覧」の動きなので、Claude は、この操作を比べる E2E のテストの基準に入れない。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec playwright test --list` が、足した操作の場合を一覧に出す。記録が基準と同じかは、基準の記録を足して PR を出すタスク1.13で、CI が確かめる
  - 受入基準とテストの対応: 要件1の受入基準2(同じ要求を同じ回数だけ送る)は、`regression.spec.ts` の足した操作ごとの場合で確かめる。要件1の受入基準3(期限切れで1回取り直し、取り直せなければログインの画面に移る)は、`regression.spec.ts` の「期限切れで取り直して送り直す」「期限切れで取り直せずにログインの画面に移る」で確かめる。要件1の受入基準4の 403 の扱いは、`regression.spec.ts` の「403 で最初の画面に移る」で確かめる
  - _要件: 1.2, 1.3, 1.4_
  - _依存: 1.1_

- [x] 1.3 経歴書の操作を比べる E2E のテストに足す

  Claude は、`operations.ts` と `fixtures.ts` に、経歴書の一覧と検索、作成、編集、自動の保存、保存、削除、PDF と Markdown の書き出し、PDF のプレビュー、バックアップ、戻しの操作を足す。書き出しとバックアップの操作では、答えにヘッダ Content-Disposition を付ける場合と付けない場合を動かし、保存させたファイルの名前を Playwright のダウンロードの記録から読んで確かめる。Claude は、400 の答えの本文を入力欄のそばに出す操作と、500 と 503 の答えの操作も足す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec playwright test --list` が、足した操作の場合を一覧に出す
  - 受入基準とテストの対応: 要件1の受入基準2(同じ要求を同じ回数だけ送る)は、`regression.spec.ts` の足した操作ごとの場合で確かめる。要件1の受入基準4(エラーの答えの画面の動き)は、`regression.spec.ts` の「400 の文を入力欄のそばに出す」「500 で通知を出す」「503 でメンテナンスの画面に移る」で確かめる。要件1の受入基準5(保存するファイルの名前)は、`regression.spec.ts` の「ヘッダの名前で保存させる」「ヘッダが無ければ既定の名前で保存させる」で確かめる
  - _要件: 1.2, 1.4, 1.5_
  - _依存: 1.1_

- [x] 1.4 利用者の設定と問い合わせと Google Analytics を比べる E2E のテストに足す

  Claude は、`operations.ts` と `fixtures.ts` に、利用者の情報の更新(画像のファイルを付けた multipart の本文)、認証の方法の解除、問い合わせの操作を足す。Claude は、画面の移動ごとに `window.dataLayer` に入った値を記録に加え、問い合わせの文字列と `#` の付いたパスに移る操作と、パスワードの再設定の画面に移る操作を足す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec playwright test --list` が、足した操作の場合を一覧に出す
  - 受入基準とテストの対応: 要件1の受入基準2(multipart の本文を含む同じ要求)は、`regression.spec.ts` の「利用者の情報を更新する」の場合で確かめる。要件1の受入基準7(Google Analytics に今と同じ情報を送る)は、`regression.spec.ts` の「問い合わせの文字列と # のあとを送らない」「再設定の画面では /password/reset/:token を送る」と、操作ごとの `window.dataLayer` の記録で確かめる
  - _要件: 1.2, 1.7_
  - _依存: 1.1_

- [x] 1.5 19の行き先の画面の写真と、2段階認証の枠の大きさを比べる E2E のテストに足す

  Claude は、比べる E2E のテストに、`frontend/src/config/paths.ts` の19の行き先の画面を、幅 1280px と 390px で開いて写真を撮り、Playwright の報告に添える場合を足す。写真の場合は、写真が違っても失敗しない。Claude は、2段階認証の画面で、番号の6つの枠の大きさと間隔を、幅 390px と 1280px で読んで確かめる場合を足す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec playwright test --list` が、38枚の写真の場合と、枠の大きさの2つの場合を一覧に出す
  - 受入基準とテストの対応: 要件1の受入基準1(19の行き先の画面で今より悪い結果を返さない)と受入基準8の3つ目(2つの幅で写真を撮って比べる)は、`regression.spec.ts` の「行き先と幅ごとに写真を撮る」で確かめる。要件1の受入基準6の7つ目(枠の大きさと間隔が幅 600px の前後で変わる)は、`regression.spec.ts` の「狭い幅の枠の大きさと間隔」「広い幅の枠の大きさと間隔」で確かめる
  - _要件: 1.1, 1.6, 1.8_
  - _依存: 1.1_

- [x] 1.6 2段階認証の番号の入力欄の、まだ確かめていない動きのテストを書く (並行可)

  Claude は、design.md の「消す部品の動きの一覧」の react-verification-input の動きのうち、今のテストが確かめていない動きの場合を、新しいテストのファイル `TwoFactorForm.input.test.tsx` に、今のコードのまま書いて通す。今の `TwoFactorForm.test.tsx` は react-verification-input を差し替えているので、Claude は、新しいファイルでは部品を差し替えない。Claude は、テストを、利用者の操作と読み上げの名前で書き、部品の中の作りに頼らない形にする。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/auth/components/__tests__/TwoFactorForm.input.test.tsx` が成功する
  - 受入基準とテストの対応: 要件1の受入基準6(番号の入力欄の7つの動き)のうち1つ目から6つ目と、要件1の受入基準10(消す部品の動きのうち確かめていない動きのテスト)は、`TwoFactorForm.input.test.tsx` の「6つの枠に1文字ずつ出す」「数字のほかを受け付けない」「6桁の貼り付けを6つの枠に入れる」「7桁と数字でない文字を含む貼り付けを受け付けない」「数字のキーボードと番号の候補の属性を持つ」「入力欄の文字は iPhone で拡大しない大きさである」「6桁がそろうまで認証のボタンを押せない」「どの枠を押しても入力欄に移る」「読み上げの名前は verification input である」で確かめる
  - _要件: 1.6, 1.10_
  - _対象の部品: 2段階認証の番号の入力欄_

- [x] 1.7 ファイルのドロップの欄の、まだ確かめていない動きのテストを書く (並行可)

  Claude は、`RestoreSection.test.tsx` に、react-dropzone の動きのうち、今のテストが確かめていない動きの場合を、今のコードのまま書いて通す。場合は、欄を押すと選ぶ画面が開くこと、消すボタンでは開かないこと、Tab で移って Enter とスペースで開くこと、ドラッグの間の2つの文、2つ以上のファイルを受け付けないこと、`.DS_Store` と `Thumbs.db` を無視すること、欄の外に落としたファイルをブラウザが開かないこと、欄の役割と隠した入力欄に Tab で移れないことである。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/resume/components/backup/__tests__/RestoreSection.test.tsx` が成功する
  - 受入基準とテストの対応: 要件1の受入基準10(マウス、キーボード、受け付けないファイルを選んだときの動きを含む)は、`RestoreSection.test.tsx` の足した場合「欄を押すと選ぶ画面が開く」「消すボタンでは選ぶ画面が開かない」「Tab で移って Enter で開く」「受け付けない種類のドラッグで文を出す」「2つ以上のファイルを受け付けない」「.DS_Store を無視する」「欄の外に落としたファイルを開かない」で確かめる
  - _要件: 1.10_
  - _対象の部品: ファイルのドロップの欄_

- [x] 1.8 色を選ぶ欄の、まだ確かめていない動きのテストを書く (並行可)

  Claude は、`ResumePdfPreviewModal.test.tsx` に、react-colorful の動きのうち、今のテストが確かめていない動きの場合を、今のコードのまま書いて通す。場合は、四角と帯を押した位置となぞった位置に値が移ること、主のボタンのほかを受け付けないこと、矢印のキーで帯が 18 ずつ、四角が 5% ずつ動くこと、読み上げの名前と値、値が `#rrggbb` の小文字で変わったときだけ知らせることである。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/resume/components/export/__tests__/ResumePdfPreviewModal.test.tsx` が成功する
  - 受入基準とテストの対応: 要件1の受入基準10(マウス、指、キーボード、読み上げの名前)は、`ResumePdfPreviewModal.test.tsx` の足した場合「四角を押した位置に値が移る」「帯をなぞると値が追う」「主のボタンのほかを受け付けない」「矢印のキーで帯と四角が決めた幅で動く」「帯と四角の読み上げの名前と値」「値は小文字の #rrggbb で変わったときだけ知らせる」で確かめる
  - _要件: 1.10_
  - _対象の部品: 色を選ぶ欄_

- [x] 1.9 入力が止まるまで待つ処理の、まだ確かめていない動きのテストを書く (並行可)

  Claude は、use-debounce を差し替えずに、偽の時計で待つ時間を確かめる場合を書いて通す。偽の時計とは、テストの中で時刻を思いどおりに進める仕組みで、実際の時間を待たずに、待つ時間を確かめられる。今の `useAutoSave.test.ts` は use-debounce を差し替えているので、Claude は、自動の保存の場合を新しいテストのファイル `useAutoSave.debounce.test.ts` に書く。場合は、`useAutoSave.debounce.test.ts` で入力が5000ミリ秒止まってから保存すること、`useResumePdfPreview.test.tsx` で入力が500ミリ秒止まってから作り直すこと、`resumeList.integration.test.tsx` で検索の入力が500ミリ秒止まってから送ることと、待つ間に呼ばれると待ち直すこと、画面が消えると動かないこと、PDF のプレビューで作り直しと元に戻す操作と画面を閉じる操作が待っている呼び出しを取り消すことである。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run` に3つのファイルを渡して成功する
  - 受入基準とテストの対応: 要件1の受入基準10(消す部品の動きのうち確かめていない動き)は、`useAutoSave.debounce.test.ts` の「入力が5000ミリ秒止まってから保存する」「待つ間の入力で待ち直す」「画面が消えると保存しない」、`useResumePdfPreview.test.tsx` の「500ミリ秒止まってから作り直す」「作り直しと元に戻す操作と閉じる操作で待ちを取り消す」、`resumeList.integration.test.tsx` の「検索は入力が500ミリ秒止まってから送る」で確かめる
  - _要件: 1.10_
  - _対象の部品: 入力が止まるまで待つ処理_

- [x] 1.10 Google Analytics の送信と公式の記号の、まだ確かめていない動きのテストを書く (並行可)

  今の `useGoogleAnalytics.test.tsx` は react-ga4 を差し替えているので、Claude は、react-ga4 を差し替えずに `window.dataLayer` と足された script を読む場合を、新しいテストのファイル `useGoogleAnalytics.dataLayer.test.tsx` に書いて通す。場合は、測定の ID が無いときに何も読み込まないこと、script の属性、`gtag` の初めの呼び出しの順と引数、画面の移動ごとの `set` と `event page_view` の順と引数、最初の画面と利用規約と個人情報の扱いの画面で送らないこと、問い合わせの文字列と `#` のあとを送らないこと、再設定の画面で `/password/reset/:token` を送ることである。Claude は、`authForms.integration.test.tsx` と `userParts.test.tsx` に、GitHub と Google の記号が読み上げられないことと、記号の大きさの場合を足す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run` に3つのファイルを渡して成功する
  - 受入基準とテストの対応: 要件1の受入基準7(Google Analytics に今と同じ情報を送る)は、`useGoogleAnalytics.dataLayer.test.tsx` の「測定の ID が無ければ何も読み込まない」「初めの呼び出しの順と引数」「画面の移動で set と page_view を送る」「問い合わせの文字列と # のあとを送らない」「再設定の画面では /password/reset/:token を送る」で確かめる。要件1の受入基準10(消す部品の動きのうち確かめていない動きのテスト)は、`authForms.integration.test.tsx` と `userParts.test.tsx` の「記号は読み上げられない」「記号の大きさ」で確かめる
  - _要件: 1.7, 1.10_
  - _対象の部品: Google Analytics の送信、GitHub と Google の公式の記号_

- [x] 1.11 ブラウザに保存する状態の、まだ確かめていない動きのテストを書く (並行可)

  Claude は、`themeStore.test.ts` と `userAuthStore.test.ts` に、Zustand の保存の動きの場合を、今のコードのまま書いて通す。場合は、保存の名前 `theme-storage` と `auth-storage`、保存の形 `{"state":…,"version":0}`、保存した値を開き直したときに戻すこと、読めない値を無視すること、localStorage が使えないときに続けて動くことである。テストは、状態の置き場を自前の状態の仕組みに替えるタスク6.2のあとも残るフックと `getState` と `setState` と localStorage だけを使い、Zustand の `persist` の関数を使わない。開き直したときの動きは、`vi.resetModules` のあとに状態の置き場を読み込み直して確かめる。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run` に2つのファイルを渡して成功する
  - 受入基準とテストの対応: 要件1の受入基準1の5つ目(ブラウザに保存した設定が失われない)と受入基準10は、`themeStore.test.ts` と `userAuthStore.test.ts` の「保存の名前と形が今と同じ」「保存した値を戻す」「読めない値を無視する」「localStorage が使えなくても動く」で確かめる
  - _要件: 1.1, 1.10_
  - _対象の部品: 状態の仕組み_

- [x] 1.12 入れ替えの前の時間を測って記録する

  Claude は、design.md の「時間の測り方」の節のとおりに、`build`、`format`、`lint`、`typecheck`、`coverage` の時間を、慣らしの1回のあとに5回ずつ測り、`.kiro/specs/frontend-modernization/timing.md` に書く。Claude は、測った PC の OS、CPU、メモリ、`docker info --format '{{.MemTotal}}'` の値を添える。
  - 完了の確かめ方: `timing.md` に、5つのコマンドの5回の値と真ん中の値と、測った PC の4つの値がある
  - 受入基準とテストの対応: 要件10の受入基準1(5つの時間を前に測る)と受入基準2(同じ PC のコンテナの中で5回ずつ測る)は、テストでなく、`timing.md` の表を読んで確かめる
  - _要件: 10.1, 10.2_

- [x] 1.13 frontend のテストをすべて流し、基準の記録を足して PR を出す

  Claude は、`/verify-frontend` を流したあと、この spec の文書を入れて PR を出す。入れる文書は、spec.json、requirements.md、design.md、research.md、tasks.md、timing.md、reviews/ である。基準のファイルが無いので、CI の E2E のテストは失敗する。Claude は、`gh run download` で CI の成果物 `e2e-smoke-report` を取り出し、記録を `frontend/e2e/regression/baseline/requests.json` に、写真を `baseline/screenshots/` に置いてコミットする。Claude は、このコミットを、実装のメモの「新しく書いた E2E のテストの完了条件4」の順で、一時のコミットと一緒に同じ PR に push する。
  - 完了の確かめ方: `/verify-frontend` が成功し、実装のメモの「新しく書いた E2E のテストの完了条件4」の3つの push で、1つ目と2つ目の push の CI の E2E のテストがメモに書いた場合だけ失敗し、3つ目の push の CI の E2E のテストを含むすべての検査が成功する。PR の本文に `Spec: .kiro/specs/frontend-modernization` と `Refs: #1110` がある
  - 受入基準とテストの対応: 要件1の受入基準8の1つ目(単体のテストを前に流して通す)は、`/verify-frontend` の `coverage` で確かめる。要件1の受入基準8の2つ目から4つ目の基準(前の記録と写真)は、CI の E2E のテストの成功と、PR に入れた `baseline/` のファイルで確かめる
  - _要件: 1.8_

- [ ] 2. 2つ目の PR で、Node.js を 26 に、pnpm を 11.29.0 に上げる
- [x] 2.1 開発者のコンテナを Node.js の 26 にし、pnpm の版を1か所に書く

  Claude は、`docker/frontend/Dockerfile` を、`node:26.14.0-bookworm-slim` にダイジェストを付けたイメージにし、`frontend/package.json` の `packageManager` の値を読んで `npm install -g --ignore-scripts` で pnpm を入れる形にする。Claude は、`packageManager` を `pnpm@11.29.0` にする。ダイジェストは、イメージの中身から計算した値で、書いた値と同じ中身のイメージだけが使われる。Claude は、ダイジェストに、`docker buildx imagetools inspect` で読んだ値を書く。
  - 完了の確かめ方: `docker compose build frontend` が成功し、`run-check.sh frontend node --version` が `v26.14.0` を、`run-check.sh frontend pnpm --version` が `11.29.0` を返す。`pnpm-lock.yaml` を変えたときは、ファイルに `---` の行が無い
  - 受入基準とテストの対応: 要件2の受入基準1(コンテナを Node.js の 26 にする)と要件12の受入基準4(pnpm の版を `packageManager` の1か所に書く)は、テストでなく、2つのコマンドの出力と、`git grep -n 11.29.0 -- ':!.kiro'` が `frontend/package.json` の1行だけを出すことで確かめる。要件2の受入基準2(同じ pnpm の版)は、所有者に置いてもらって PR を出すタスク2.3で、CI が使う pnpm の版で確かめる。要件2の受入基準3と4(pnpm と Node.js を別の道具に替えない)は、Dockerfile と `frontend/package.json` を読んで確かめる
  - _要件: 2.1, 2.2, 2.3, 2.4, 12.4_

- [x] 2.2 CI の Node.js の版と Dependabot の説明を書き換えたファイルを置き場に作る

  Claude は、`.github/actions/frontend-setup/action.yml`、`.github/workflows/claude-auto-fix-target.yaml`、`.github/workflows/frontend-vuln-fix.yaml` の Node.js の版を 26.14.0 にした完成版を、置き場 `place-2/` に作る。Claude は、`.github/dependabot.yml` の pnpm に対する説明の文を、design.md の「版の更新と脆弱性の警告」の節のとおりに書き直した完成版を、同じ置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`.github/scripts/check-ci-tool-placement.sh` と、そのテスト `test-check-ci-tool-placement.sh` が成功する
  - 受入基準とテストの対応: 要件2の受入基準1(CI とコンテナが同じ Node.js の版)と要件12の受入基準3(今の仕組みで Node.js の版が上がる)は、検査用の写しで `check-ci-tool-placement.sh` が成功することで確かめる。要件12の受入基準5(Dependabot の説明を事実に合わせる)は、テストでなく、置き場の `dependabot.yml` の説明の文を読み、グループの設定に ESLint と Prettier の部品の名前が無いことを `grep -n -i -e eslint -e prettier` で確かめる
  - _要件: 2.1, 12.3, 12.5_

- [x] 2.3 所有者に置いてもらい、テストをすべて流して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに、置き場のファイルを所有者に本来の場所へ置いてもらったあと、`.github/scripts/tests/test-check-ci-tool-placement.sh` を Linux のコンテナで流し、actionlint を流す。Claude は、`/verify-frontend` を流して PR を出す。
  - 完了の確かめ方: テストと actionlint と `/verify-frontend` が成功し、CI のすべての検査が成功し、CI の frontend の準備の手順の記録に Node.js の 26.14.0 と pnpm の 11.29.0 が出る。PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」の欄がある
  - 受入基準とテストの対応: 要件2の受入基準2(CI とコンテナが同じ pnpm の版)は、`gh run view --log` で読んだ CI の pnpm の版で確かめる。要件1の受入基準8の2つ目と4つ目(E2E のテストを流すことと、前とあとの要求を比べること)は、CI の E2E のテストの成功で確かめる
  - _要件: 1.8, 2.2, 12.3_

- [ ] 2.4 Dependabot が frontend の部品の版を上げる PR を作ったことを確かめる

  Claude は、`gh pr list --author app/dependabot --state all` で、大タスク2の PR が main に入った時刻より後に、Dependabot が frontend の部品の版を上げる PR を作ったことを確かめる。作られていなければ、Claude は所有者に報告する。
  - 完了の確かめ方: `gh pr list` の出力に、大タスク2の PR が main に入った時刻より後に作られた、`frontend/` の部品の PR がある
  - 受入基準とテストの対応: 要件12の受入基準1(Dependabot が frontend の PR を作る)は、テストでなく、`gh pr list` の出力で確かめる
  - _要件: 12.1_
  - _保留: Issue #696 の「#1110 frontend の部品と道具を入れ替える」の項目で確かめる。確かめたら、Claude がこのタスクにチェックを付ける_

- [x] 3. 3つ目の PR で、lint の道具を oxlint に、書式の道具を oxfmt に替える
- [x] 3.1 oxlint と oxfmt を入れ、lint の決まりに反する見本を作る

  Claude は、開発のときだけ使う部品に oxlint、oxlint-tsgolint、oxfmt、`@types/node` を足す。Claude は、design.md の「lint の決まりの確認」の節のとおりに、9つの決まりのそれぞれに反する見本を `frontend/lint-samples/src/` に置く。見本を読んで確かめるテスト `lintRules.test.ts` は、oxlint の設定と一緒にタスク3.2で作る。Claude が設定の無いうちにテストを作るとテストが失敗したまま残り、タスクで変えたファイルを使うテストがすべて成功するという完了条件の2つ目を満たせないためである。
  - 完了の確かめ方: `run-check.sh frontend pnpm install --frozen-lockfile` が成功し、`frontend/lint-samples/src/` に9つの決まりごとの見本があり、`pnpm-lock.yaml` に `---` の行が無い
  - 受入基準とテストの対応: 要件8の受入基準2(決まりに反するコードで lint が失敗することを確かめる)は、このタスクの見本を使うタスク3.2の `lintRules.test.ts` で確かめる。このタスクは見本を作るタスクで、テストは書かない
  - _要件: 8.2_

- [x] 3.2 lint の決まりの確認のテストと、oxlint と oxfmt の設定を作り、所有者に先に置いてもらう

  Claude は、見本ごとに oxlint の終わりの番号と出た決まりの名前を比べるテスト `frontend/src/test/lintRules.test.ts` を作る。Claude は、次の6つのファイルの完成版を置き場 `place-3/` に作り、このタスクの終わりに、実装のメモの「所有者に置いてもらう」のとおりに置いてもらう。Claude は、`frontend/.oxlintrc.json` に、design.md の「lint と書式」の節のとおりに、決まりの組を入れずに127の決まりを名前で書き、9つの決まりを節のとおりに書き、`ignorePatterns` に `src/lib/api/generated/**` を書く。今の lint では、型の置き場 `src/types` に機能のまとまりを読み込ませない決まりが `src/providers` を対象にしているので、Claude は、この決まりを `src/types` を対象に書く。Claude は、今の lint の設定にある全体の変数の名前 `myCustomGlobal` を、oxlint の設定に写さない。Claude は、`frontend/.oxfmtrc.json` に、同じ節の値と、`ignorePatterns` の `src/lib/api/generated/**` を書く。Claude は、`frontend/lint-samples/tsconfig.json` に、型を使う決まりの見本のための設定を書く。Claude は、`frontend/tsconfig.node.json` の `include` に `lintRules.test.ts` を足し、`frontend/tsconfig.app.json` の `exclude` に `lintRules.test.ts` を書く。Claude は、`frontend/package.json` のコマンド `lint`、`lint:fix`、`format`、`format:fix` を oxlint と oxfmt に替える。
  - 完了の確かめ方: 所有者が置いたあと、`cmp` で置き場と本来の場所が同じで、`run-check.sh frontend pnpm exec vitest run src/test/lintRules.test.ts` と `run-check.sh frontend pnpm run typecheck` が成功する
  - 受入基準とテストの対応: 要件4の受入基準2(9つの決まりを引き続き見つける)と要件8の受入基準2(決まりに反するコードで lint が失敗することを確かめる)は、`lintRules.test.ts` の9つの決まりごとの場合で確かめる。要件15の受入基準1と2(すぐ直せる不具合を同じ PR で直し、テストを入れる)は、`lintRules.test.ts` の「型の置き場から機能のまとまりを読み込むと失敗する」で確かめる。要件4の受入基準1、3、4(oxlint と oxfmt に替え、動かない決まりを design の一覧のとおりに消す)は、テストでなく、置いた `.oxlintrc.json` の決まりの名前が design.md の「消す lint の決まりの一覧」に無いことと、置いた `.oxfmtrc.json` が読み込みの行を並べ替える設定を持つことを読んで確かめる
  - _要件: 4.1, 4.2, 4.3, 4.4, 8.2, 15.1, 15.2_

- [x] 3.3 新しい lint が見つけた違反を直し、書式を整える

  Claude は、新しい lint が今のコードで見つけた違反を画面のコードで直し、`format:fix` で `src/` の書式を整える。
  - 完了の確かめ方: `run-check.sh frontend pnpm run lint` と `run-check.sh frontend pnpm run format` と `run-check.sh frontend pnpm run typecheck` と `run-check.sh frontend pnpm exec vitest run` が成功する
  - 受入基準とテストの対応: 要件4の受入基準1(書式の道具を oxfmt にし、読み込みの行も並べ替える)は、テストでなく、`pnpm run format` の成功と、`format:fix` の差分が空白と読み込みの順だけであることを `git diff --stat` と差分を読んで確かめる
  - _要件: 4.1_

- [x] 3.4 ESLint と Prettier と5つの部品の差分ファイルを消す

  Claude は、ESLint と Prettier とそれらの追加の決まりの部品を `frontend/package.json` から消し、`frontend/patches/` の5つのファイルを消す。Claude は、`pnpm-workspace.yaml` の `patchedDependencies` と、minimatch の版の上書きとその説明の文を消し、jest-dom の追加の決まりが求める eslint を任意の依存にする `packageExtensions` を足す。Claude は、`knip.json` の `entry` から `eslint.config.js` を消した完成版を置き場 `place-3/` に作る。`frontend/eslint.config.js` と `frontend/.prettierrc` は Claude が書き換えないファイルなので、所有者に置いてもらって PR を出すタスク3.8で、所有者が消す。
  - 完了の確かめ方: `run-check.sh frontend pnpm install --frozen-lockfile` と `run-check.sh frontend pnpm run lint` が成功し、`run-check.sh frontend pnpm why eslint` が jest-dom の追加の決まりのほかを出さず、`pnpm why minimatch` に 11.0.1 より古い版が無く、`pnpm-lock.yaml` に `---` の行が無い
  - 受入基準とテストの対応: 要件4の受入基準5(ESLint の 10、Biome、両方使う案を採らない)と要件7の受入基準1(要らなくなった差分ファイルと上書きを消す)は、テストでなく、`frontend/package.json` と `pnpm-workspace.yaml` を読んで確かめる。要件8の受入基準3(pnpm の2つの設定を残す)は、`pnpm-workspace.yaml` に `minimumReleaseAge: 4320` と `allowBuilds` が残っていることを読んで確かめる
  - _要件: 4.5, 7.1, 8.3_

- [x] 3.5 escape-hatch が4つの注釈と新しい設定のファイルを見つけるようにする (並行可)

  Claude は、`.github/scripts/check-escape-hatches.sh` とそのテスト `test-check-escape-hatches.sh` の完成版を、置き場 `place-3/` に作る。スクリプトは、`oxlint-disable`、`eslint-disable`、`oxfmt-ignore`、`prettier-ignore` の4つの注釈と、design.md の「道具ごとの設定のファイルの一覧」の名前の変更を見つける。
  - 完了の確かめ方: 検査用の写しで、`test-check-escape-hatches.sh` が足した場合を含めて成功する
  - 受入基準とテストの対応: 要件9の受入基準1(4つの注釈を見つける)は、`test-check-escape-hatches.sh` の「oxlint-disable を見つける」「eslint-disable を見つける」「oxfmt-ignore を見つける」「prettier-ignore を見つける」で確かめる。要件9の受入基準2の2つ目(escape-hatch の設定のファイルの一覧)は、同じテストの「.oxlintrc.json の変更を見つける」「.oxfmtrc.json の変更を見つける」「orval.config.ts の変更を見つける」で確かめる
  - _要件: 9.1, 9.2_
  - _対象の部品: 品質を守る検査の仕組みの書き換え_

- [x] 3.6 設定のファイルの一覧の残りの4か所と、道具の名前の文書を書き換える

  Claude は、`.github/CODEOWNERS`、`.claude/settings.json`、`.github/claude-auto-fix/prompt.md`、`.claude/skills/verify-frontend/SKILL.md` の完成版を置き場 `place-3/` に作る。Claude は、`.github/CODEOWNERS`、`.claude/settings.json`、`.github/claude-auto-fix/prompt.md` の完成版で、design.md の「道具ごとの設定のファイルの一覧」の名前を足し、`eslint.config.*`、`.prettierrc*`、`prettier.config.*` を消す。Claude は、`SKILL.md` の完成版で、道具の名前をコマンドの名前の説明に替える。Claude は、ルートの `CLAUDE.md` の frontend の品質チェックの設定のファイルの一覧を `frontend/CLAUDE.md` に移して指す形にし、`frontend/CLAUDE.md` の lint と書式の道具の名前を書き換える。
  - 完了の確かめ方: 置き場の3つのファイルと `frontend/CLAUDE.md` の一覧が、design.md の「道具ごとの設定のファイルの一覧」の名前をすべて持ち、ルートの `CLAUDE.md` を `git grep -n -i -e eslint -e prettier -e oxlint -e oxfmt -e vitest -e playwright -e stryker -e knip -e 'vite\.config' -e tsconfig` で探して行が出ず、置き場の `SKILL.md` を `grep -n -i` と同じ8つの道具の名前と2つの設定のファイルの名前で探して行が出ない
  - 受入基準とテストの対応: 要件9の受入基準2(5か所に設定のファイルを足す)と要件11の受入基準1から3(道具の名前を書いてよい文書と、依存しない書き方にする文書と、Node.js の名前を残す文)は、テストでなく、5か所の一覧と `git grep` の出力を読んで確かめる
  - _要件: 9.2, 11.1, 11.2, 11.3_

- [x] 3.7 CI の lint の手順の名前と試しの PR の文とワークフローの文書を書き換える

  Claude は、`.github/workflows/ci.yaml` の手順「Run ESLint」を「Run lint」に替えた完成版と、`.github/scripts/create-canary-prs.sh` の試しの PR の文から道具の名前を消した完成版を、置き場 `place-3/` に作る。Claude は、README のワークフローの一覧の表とつながりの図と、`doc/インフラ設計/Github Actions設計/ワークフロー設計.md` の手順の名前を書き換える。
  - 完了の確かめ方: 検査用の写しで actionlint と `test-check-canary-results.sh` が成功し、置き場の `ci.yaml` の検査とジョブの名前が今の `ci.yaml` と同じである
  - 受入基準とテストの対応: 要件9の受入基準3(コマンドの名前を変えない)と受入基準4(必須の検査の名前を変えない)は、`frontend/package.json` のコマンドの名前と、置き場の `ci.yaml` のジョブの名前を `.github/audit/required-checks.json` と比べて確かめる。要件9の受入基準5の1つ目(試しの PR の仕組みが働く)は、`test-check-canary-results.sh` で確かめる。要件11の受入基準4(README の表と図)は、テストでなく、README を読んで確かめる
  - _要件: 9.3, 9.4, 9.5, 11.1, 11.4_

- [x] 3.8 所有者に置いてもらい、テストをすべて流して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに、置き場のファイルを所有者に本来の場所へ置いてもらう。同じコマンドで、所有者は `git rm frontend/eslint.config.js frontend/.prettierrc` を打つ。Claude は、`run-check.sh frontend pnpm exec knip` を流し、`.github/scripts/tests/` の変えたスクリプトのテストを Linux のコンテナで流し、shellcheck v0.11.0 と actionlint を流し、`/verify-frontend` を流して PR を出す。
  - 完了の確かめ方: knip とテストと shellcheck と actionlint と `/verify-frontend` が成功し、CI の E2E のテストを含むすべての検査が成功し、PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」の欄がある
  - 受入基準とテストの対応: 要件9の受入基準5の4つ目(CI の品質チェックと E2E のテストが働く)と要件1の受入基準8の2つ目と4つ目(E2E のテストを流すことと、前とあとの要求を比べること)は、CI の検査の成功で確かめる。要件8の受入基準5(品質の基準を下げてよい例外の範囲)は、テストでなく、PR の差分で消した決まりが design.md の「消す lint の決まりの一覧」の決まりだけであることを読んで確かめる
  - _要件: 1.8, 8.5, 9.5_

- [x] 4. 4つ目の PR で、TypeScript を 7 に替え、道具と残す部品を最新の版に上げる
- [x] 4.1 TypeScript の 7 と組み立ての道具とテストの道具の版を上げる

  Claude は、TypeScript を 7 に替え、Vite と React のための Vite の追加の道具、Vitest と割合を測る追加の道具、happy-dom、Testing Library と jest-dom と user-event、Playwright、Stryker、knip を最新の版に上げる。版は、公開から72時間が経った最新の版にする。
  - 完了の確かめ方: `run-check.sh frontend pnpm install --frozen-lockfile` が成功し、`pnpm-lock.yaml` に `---` の行が無く、`frontend/package.json` に React Compiler と Vite+ の部品が無い
  - 受入基準とテストの対応: 要件3の受入基準3と4(TypeScript の 7 と Vite の 8 の最新の版)と要件5の受入基準1(6つの道具を最新の版にする)は、テストでなく、`pnpm outdated` の出力に上げた部品が出ないことで確かめる。要件3の受入基準5(React Compiler と Vite+ を入れない)は、`frontend/package.json` を読んで確かめる
  - _要件: 3.3, 3.4, 3.5, 5.1_

- [x] 4.2 新しい版に合わせた設定のファイルを、所有者に先に置いてもらう

  Claude は、`frontend/vite.config.ts`、`tsconfig.app.json`、`tsconfig.node.json`、`stryker.config.json` の完成版を置き場 `place-4/` に作る。design.md の「書き換えるファイルの一覧」の `tsconfig.json`、`knip.json`、`playwright.config.ts` は、上げた版で書き方が変わったときだけ、同じ置き場に完成版を作る。Claude は、`vite.config.ts` の完成版で、`defineConfig` を `vitest/config` から読み込んで型の付け足しを消し、組み立ての分け方を `codeSplitting.groups` の3つの組に書き直し、`thresholds: {` の下限と junit の出力を今のまま残す。Claude は、`tsconfig` の2つの完成版に `types` を書き、`stryker.config.json` の完成版に `"tsconfigFile": "no-tsconfig-rewrite"` を書く。Claude は、このタスクの終わりに、実装のメモの「所有者に置いてもらう」のとおりに置いてもらう。
  - 完了の確かめ方: 所有者が置いたあと、`cmp` で置き場と本来の場所が同じで、`run-check.sh frontend pnpm exec vite build --mode production` が vendor-mui、vendor-query、vendor の3つの組を出す
  - 受入基準とテストの対応: 要件7の受入基準5(公式の文書が勧める書き方のうち、TypeScript の 7 の `types`、Vitest の `defineConfig`、Vite の `codeSplitting`)は、テストでなく、置いた設定を読んで確かめる。要件8の受入基準1(割合の下限を下げない)は、`vite.config.ts` の下限が 79、59、80、80 のままであることを読んで確かめる
  - _要件: 3.3, 3.4, 7.5, 8.1_

- [x] 4.3 TypeScript の 7 で型のチェックと組み立てが通るように画面のコードを直す

  Claude は、TypeScript の 7 の型のチェックが見つけた誤りを、画面のコードと `src/vite-env.d.ts` で直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm run typecheck` と `run-check.sh frontend pnpm run build` が成功する
  - 受入基準とテストの対応: 要件3の受入基準3(型のチェックと組み立ての前の型のチェックに TypeScript の 7 を使う)は、テストでなく、`pnpm exec tsc --version` が 7 の版を出し、2つのコマンドが成功することで確かめる
  - _要件: 3.3_

- [x] 4.4 テストを Vitest の 5 の書き方に合わせる

  Claude は、ブロックの中の `vi.mock` を外に出し、待たずに書いた確認の文に `await` を付け、`clearMocks` が初めから有効になったことに合わせてテストと `vitest-setup.ts` を直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run` が成功し、`git diff` で消した `expect` の行が無い
  - 受入基準とテストの対応: 要件8の受入基準4(確かめる中身を減らさない)は、テストでなく、`git diff origin/main -- frontend/src` の消した行に `expect` を含む行が無いことで確かめる。要件5の受入基準1(テストの道具を最新の版にする)は、`pnpm exec vitest run` が Vitest の 5 で成功することで確かめる。要件7の受入基準5(Vitest の 5 の `vi.mock` の書き方)は、`git grep -n 'vi.mock' frontend/src` の行がブロックの外にあることで確かめる
  - _要件: 5.1, 7.5, 8.4_

- [x] 4.5 残す画面の部品と React と React Router を最新の版に上げる

  Claude は、MUI と Emotion と MUI の絵の記号の集まり、MUI X の日付の部品、dayjs、TanStack Query とその開発用の画面を最新の版に上げる。Claude は、React の 19 と React Router の 8 に新しい版が出ていれば上げる。Claude は、上げた版で変わった書き方を画面のコードで直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm run typecheck` と `run-check.sh frontend pnpm exec vitest run` が成功し、`pnpm-lock.yaml` に `---` の行が無い
  - 受入基準とテストの対応: 要件3の受入基準1と2(React の 19 と React Router の 8 の最新の版)と要件6の受入基準1(4つの部品を残して最新の版にする)は、テストでなく、`pnpm outdated` の出力に上げた部品が出ないことで確かめる
  - _要件: 3.1, 3.2, 6.1_

- [x] 4.6 frontend のテストをすべて流し、E2E のテストを基準と比べて PR を出す

  Claude は、`/verify-frontend` と、`run-check.sh frontend pnpm exec stryker run --dryRunOnly` と、`run-check.sh frontend pnpm exec knip` を流して PR を出す。
  - 完了の確かめ方: 3つが成功し、CI の比べる E2E のテストを含むすべての検査が成功し、PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」の欄がある
  - 受入基準とテストの対応: 要件8の受入基準1(割合の下限)は、`/verify-frontend` の `coverage` で確かめる。要件9の受入基準5の2つ目から4つ目(割合を集める仕組み、変異テストの週1回の報告、CI の検査)は、`coverage` の `json-summary` の出力と、Stryker の空の実行と、CI の成功で確かめる。要件13の受入基準1(配信の形)は、`git diff origin/main --stat` に本番に画面を配るワークフローと `terraform/` が無いことで確かめる。要件1の受入基準8(受入基準1から7を4つの方法で確かめる)は、CI の比べる E2E のテストの成功で確かめる
  - _要件: 1.8, 8.1, 9.5, 13.1_

- [x] 5. 5つ目の PR で、orval と apiClient を入れ、axios と手で書いた API の関数と型を消す
- [x] 5.1 apiClient の要求の組み立てと CSRF の対策のヘッダを作る

  Claude は、design.md の「apiClient」の節のとおりに、`frontend/src/lib/apiClient.ts` の `protectedFetch`、`publicFetch`、`ApiError`、`isApiError`、`isAbortError` と、`frontend/src/lib/csrf.ts` を作り、テストを書く。このタスクでは、宛先の作り方、Accept と Content-Type と本文と Cookie の付け方、`X-XSRF-TOKEN` の付け方、答えの本文の読み方、成功のときの戻り値と失敗のときの `ApiError` を作る。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/lib/__tests__/apiClient.test.ts src/lib/__tests__/csrf.test.ts` が成功する
  - 受入基準とテストの対応: 要件1の受入基準2の1つ目(同じ宛先、方法、本文、Cookie、CSRF の対策のヘッダ、Accept)は、`apiClient.test.ts` の「本文が FormData、無し、JSON のときのヘッダと本文」「accept を渡したときと渡さないときの Accept」「ログインが要る要求には XSRF-TOKEN があればいつも付ける」「ログインが要らない要求は同じ宛先のときだけ付ける」と、`csrf.test.ts` の「XSRF-TOKEN で始まる別の名前を読まない」で確かめる。要件1の受入基準2の3つ目と4つ目(送り直さず、待つ時間に上限を設けない)は、`apiClient.test.ts` の「503 と答えが返らないときに送り直さない」「待つ時間の上限を設けない」で確かめる
  - _要件: 1.2, 6.3_

- [x] 5.2 apiClient のトークンの取り直しとエラーの扱いを作る

  Claude は、apiClient に、design.md の「処理の流れ」と「apiClient」の節のトークンの取り直しを作り、`frontend/src/lib/apiErrorHandler.ts` に共通のエラーの扱いの6つの場合を作って、テストを書く。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/lib/__tests__/apiClient.test.ts src/lib/__tests__/apiErrorHandler.test.ts` が成功する
  - 受入基準とテストの対応: 要件1の受入基準3(1回だけ取り直して送り直し、取り直せなければログインの画面に移る)は、`apiClient.test.ts` の「401 で取り直しを1回だけ送り、元の要求を1回送り直す」「取り直しの間の 401 でも取り直しは1回で、どちらも送り直す」「取り直しの間に始まった要求は取り直しを待つ」「取り直せなければ知らせを残してログインの画面に移る」「送り直した要求の 401 では取り直さない」「skipAuthRefresh の要求は取り直さない」で確かめる。要件1の受入基準4(6つのエラーの扱い)は、`apiErrorHandler.test.ts` の6つの場合と「本文が JSON の Blob の 400 でエラーの文を入れる」で確かめる
  - _要件: 1.3, 1.4_

- [x] 5.3 orval の設定を作って型と関数を作る

  Claude は、開発のときだけ使う部品に orval を足し、`compose.yaml` の frontend のサービスに `./backend/api` を `/home/node/backend/api` へ読み取りだけでつなぐ。Claude は、次の5つのファイルの完成版を置き場 `place-5/` に作り、所有者に置いてもらう。Claude は、`frontend/orval.config.ts` を、design.md の「orval が作る型と関数」の節のとおりに作る。Claude は、`knip.json` の `entry` に `orval.config.ts` を書き、`ignore` に `src/lib/api/generated/` を書く。Claude は、`tsconfig.node.json` の `include` に `orval.config.ts` を書く。Claude は、`vite.config.ts` で、割合の計算から `src/lib/api/generated/` を外す。Claude は、`frontend/package.json` に、コマンド `generate:api` を足す。所有者が置いたあと、Claude は型と関数を作る。Claude は、作った関数が利用者の情報の更新の multipart の本文をどう作るかを読む。その作り方が design.md の「orval が作る型と関数」の節の今の形と違えば、Claude は `src/lib/api/formData.ts` を作る。そのとき、Claude は、`output.override.formData` を足した `orval.config.ts` の完成版を置き場に作り直し、所有者にもう一度置いてもらってから、型と関数を作り直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm run generate:api` が `src/lib/api/generated/` に auth、users、resumes、masters のディレクトリを作り、`run-check.sh frontend pnpm run typecheck` が成功する
  - 受入基準とテストの対応: 要件14の受入基準1から3(orval で型と関数を作る)は、テストでなく、作ったファイルが `apiClient` と TanStack Query のほかを読み込まないことを `git grep -n '^import' frontend/src/lib/api/generated` で確かめる。要件14の受入基準4(openapi-typescript を使わない)は、`frontend/package.json` を読んで確かめる。要件14の受入基準8(作ったファイルを検査から外す)は、置いた `vite.config.ts`、`knip.json`、`.oxlintrc.json`、`.oxfmtrc.json` を読んで確かめる
  - _要件: 14.1, 14.2, 14.3, 14.4, 14.8_

- [x] 5.4 認証の機能のまとまりを、作った関数に替える (並行可)

  Claude は、`frontend/src/features/auth/` のフックと `LoginContainer.tsx` を、作った関数で backend に要求を送る形に替え、`frontend/src/features/auth/api/` の手で書いた関数と、auth の機能のまとまりだけが使う手で書いた型を消す。`LoginContainer.tsx` は、ログインの失敗が 409 かを、`ApiError` の `status` と `data` の `kind` で読む。Claude は、axios の部品を差し替えていたテストを、`protectedFetch` と `publicFetch` を差し替えて宛先、方法、本文、Accept を確かめる形に書き直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/auth` が成功し、`git grep -n axios frontend/src/features/auth` が行を出さない
  - 受入基準とテストの対応: 要件14の受入基準1と2(作った型と関数に替え、手で書いた型を消す)は、`src/features/auth` の書き直したテストの宛先と方法と本文の確認で確かめる。要件1の受入基準4の 400 の扱いと 409 の扱いは、`LoginContainer.test.tsx` の今の 409 の場合で確かめる
  - _要件: 14.1, 14.2_
  - _対象の部品: auth の機能のまとまり_

- [x] 5.5 利用者の機能のまとまりを、作った関数に替える (並行可)

  Claude は、`frontend/src/features/user/` のフックを作った関数に替え、`frontend/src/features/user/api/` と、user の機能のまとまりだけが使う手で書いた型を消し、テストを書き直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/user` が成功し、`git grep -n axios frontend/src/features/user` が行を出さない
  - 受入基準とテストの対応: 要件14の受入基準1と2(作った型と関数に替え、手で書いた型を消す)は、`src/features/user` の書き直したテストの宛先と方法と本文の確認で確かめる。要件1の受入基準2(multipart の本文が今と同じ)は、所有者に置いてもらって PR を出すタスク5.11で、CI の比べる E2E のテストの「利用者の情報を更新する」で確かめる
  - _要件: 14.1, 14.2_
  - _対象の部品: user の機能のまとまり_

- [x] 5.6 経歴書の一覧と編集を、作った関数に替える (並行可)

  Claude は、`frontend/src/features/resume/` のうち、経歴書の一覧、作成、編集、保存、削除、マスタの取得のフックを作った関数に替え、`notFoundError.ts` を `ApiError` で読む形にし、テストを書き直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run` に、替えたフックのテストと `resumeEditor.integration.test.tsx` と `resumeList.integration.test.tsx` を渡して成功する
  - 受入基準とテストの対応: 要件14の受入基準2(要求を送る関数も OpenAPI の定義から作る)は、替えたフックの書き直したテストの宛先と方法と本文の確認で確かめる。要件1の受入基準4の 404 の扱いは、`notFoundError` のテストで確かめる
  - _要件: 14.2_
  - _対象の部品: resume の機能のまとまりの一覧と編集のフック_

- [x] 5.7 経歴書の書き出しとバックアップと戻しを、作った関数に替える

  Claude は、書き出し、PDF のプレビュー、バックアップ、戻しのフックを作った関数に替え、Accept と `responseType: "blob"` を作った関数の第2引数で渡し、ファイルの名前を答えのヘッダ Content-Disposition から取る。Claude は、`frontend/src/features/resume/api/` の残りと、resume の機能のまとまりだけが使う手で書いた型を消し、テストを書き直す。Claude は、`useResumePdfPreview.test.tsx` に、file-saver の `saveAs` を差し替えて、PDF を保存させるときの名前を確かめる2つの場合を足す。PDF のプレビューのフックがヘッダを読む処理はこのタスクで替わるので、Claude は、替える PR の中で名前を確かめる。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/features/resume` が成功し、`git grep -n axios frontend/src/features/resume` が行を出さない
  - 受入基準とテストの対応: 要件1の受入基準2の1つ目(書き出しとバックアップの Accept)は、`useExportResume.test.ts` と `useBackupResume.test.ts` の「Accept を今と同じ値で送る」で確かめる。要件1の受入基準5(ファイルの名前)は、`useExportResume.test.ts`、`useBackupResume.test.ts`、`useResumePdfPreview.test.tsx` の「ヘッダの名前で保存させる」「ヘッダが無ければ既定の名前で保存させる」で確かめる。`useResumePdfPreview.test.tsx` の既定の名前は `resume.pdf` である。要件14の受入基準1(型を OpenAPI の定義から作り、手で書いた型を消す)は、`git grep` の出力と `src/features/resume/api/` が無いことで確かめる
  - _要件: 1.2, 1.5, 14.1_
  - _依存: 5.6_

- [x] 5.8 共通のフックと画面の読み込みを替え、axios の部品を消す

  Claude は、`frontend/src/hooks/` の `useGetUserInfo` と `useLogout`、`AppLoader.tsx`、`AppProvider.tsx`、`frontend/src/test/testUtils.tsx` を apiClient と作った関数に替える。Claude は、`GET /api/users/me` を `skipAuthRefresh` を付けて送る形にする。Claude は、axios と axios-auth-refresh を `frontend/package.json` から消す。Claude は、ほかに次の4つを消す。1つ目は `frontend/src/lib/` の axios の部品の5つのファイルとそのテスト、2つ目は `frontend/src/types/axios.d.ts`、3つ目は follow-redirects の版の上書き、4つ目は2つ以上の機能のまとまりが使っていた手で書いた型のうち作った型で置き換えられる型である。Claude は、`e2e/smoke.spec.ts` の axios の名前を書いた説明の文を直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm run typecheck` と `run-check.sh frontend pnpm exec vitest run src/hooks src/providers src/routes` が成功し、`run-check.sh frontend pnpm why axios` が何も出さず、`pnpm-lock.yaml` に `---` の行が無い
  - 受入基準とテストの対応: 要件6の受入基準3の2つ目(axios と axios-auth-refresh を消して fetch の共通の部品から送る)は、`pnpm why axios` の出力と、`git grep -n -e axios -e "fetch(" -- frontend/src ":!*.test.*" ":!frontend/src/test"` が `apiClient.ts` のほかを出さないことで確かめる。要件1の受入基準3の `GET /api/users/me` の扱いは、`useGetUserInfo` のテストの「skipAuthRefresh を付けて送る」で確かめる
  - _要件: 1.3, 6.3, 7.1_

- [x] 5.9 型と関数を作る手順と、axios の名前を書いた文書を書き換える

  Claude は、`frontend/CLAUDE.md` と `.kiro/steering/tech.md` に、型と関数を作る手順を書く。手順には、`pnpm run generate:api` を打つこと、作ったファイルに手でコードを書かないこと、定義が実際の答えと食い違うときに止まって所有者に報告することの3つを書く。Claude は、2つの文書の axios の名前と、axios を前提にした決まりを書き換える。
  - 完了の確かめ方: 2つの文書に型と関数を作る手順があり、`git grep -n -i axios -- frontend/CLAUDE.md .kiro/steering/tech.md` が行を出さない
  - 受入基準とテストの対応: 要件14の受入基準7(作る手順を2つの文書に書く)と要件11の受入基準7(消す部品の名前を書いた文書を書き換える)は、テストでなく、2つの文書と `git grep` の出力を読んで確かめる。要件14の受入基準6(定義が答えと食い違えば止まって報告する)は、テストでなく、文書の手順と、この PR までに食い違いを見つけたときの所有者への報告の記録で確かめる
  - _要件: 11.1, 11.7, 14.6, 14.7_

- [x] 5.10 作り直しの検査と、脆弱性を直すスクリプトの作り直しの手順を置き場に作る

  Claude は、`.github/workflows/ci.yaml` の frontend の品質チェックに、部品を入れたあと、書式の確認の前に `pnpm run generate:api` と `git diff --exit-code -- src/lib/api/generated` を動かす手順を足し、動かす条件のパスに `backend/api/openapi.yaml` を足した完成版を、置き場 `place-5/` に作る。Claude は、`.github/scripts/frontend-vuln-fix.sh` に部品を入れたあとに型と関数を作り直す手順を足し、テスト `test-frontend-vuln-fix.sh` の説明の文から道具の名前を消した完成版を同じ置き場に作る。Claude は、`vite.config.ts` のテストの設定から `axios-auth-refresh` の外の扱いを消した完成版を同じ置き場に作る。
  - 完了の確かめ方: 検査用の写しで、`test-frontend-vuln-fix.sh` と actionlint が成功する。実装のメモの「作り直しの検査を確かめる写し」で、定義を変えずに作り直すと `git diff` の終わりの番号が 0 になり、`backend/api/openapi.yaml` の1つの要求の名前を変えてから作り直すと 1 になる
  - 受入基準とテストの対応: 要件14の受入基準5(作り直していない型と関数が残る PR を止める)は、作り直しの検査を確かめる写しで定義を変えたときに `git diff` の終わりの番号が 1 になることで確かめる。要件9の受入基準5の4つ目(CI の品質チェックが働く)は、`test-frontend-vuln-fix.sh` の「部品を入れたあとに型と関数を作り直す」で確かめる
  - _要件: 9.5, 14.5_

- [x] 5.11 所有者に置いてもらい、テストをすべて流して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに置いてもらったあと、`test-frontend-vuln-fix.sh` を Linux のコンテナで流し、shellcheck と actionlint を流す。Claude は、README のワークフローの一覧の表とつながりの図と、`doc/インフラ設計/Github Actions設計/ワークフロー設計.md` を書き換え、`/verify-frontend` を流して PR を出す。Claude は、`gh api repos/{owner}/{repo}/dependency-graph/compare/main...<PR のブランチ>` で部品の差分を取る。
  - 完了の確かめ方: テストと shellcheck と actionlint と `/verify-frontend` が成功し、CI の比べる E2E のテストを含むすべての検査が成功する。部品の差分に、`manifest` が `frontend/pnpm-lock.yaml` の行があり、axios と axios-auth-refresh の消した行の `scope` が `runtime`、orval の足した行の `scope` が `development` である。PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」の欄がある
  - 受入基準とテストの対応: 要件1の受入基準2(要求の中身と回数)と受入基準8の4つ目(要求を記録して前とあとで比べる)は、CI の比べる E2E のテストの成功で確かめる。要件12の受入基準1と2(Dependabot が書き直した部品の版の一覧を読み、本番で動く部品と開発のときだけ使う部品を分ける)は、テストでなく、部品の差分の API の出力で確かめる。要件11の受入基準4(README のワークフローの一覧の表とつながりの図を書き換える)は、README を読んで確かめる
  - _要件: 1.2, 1.8, 11.4, 12.1, 12.2_

- [x] 6. 6つ目の PR で、消す部品を自前の部品に替え、使っていない部品と回り道を消す
- [x] 6.1 自前の状態の仕組みを作る

  Claude は、design.md の「状態の仕組み」の節のとおりに、`frontend/src/lib/store.ts` の `createStore` と `persist` を作り、テストを書く。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/lib/__tests__/store.test.ts` が成功する
  - 受入基準とテストの対応: 要件6の受入基準3の10個目(ブラウザに保存した値を同じ名前と同じ形で読み書きする)は、`store.test.ts` の「保存の名前と形」「保存した値を同期で読んで戻す」「読めない値と version が違う値を無視する」「localStorage が使えなくても動く」「React の外から getState と setState で読み書きでき、フックを使う画面が描き直される」で確かめる
  - _要件: 6.3_

- [x] 6.2 状態の置き場を自前の状態の仕組みに替える

  Claude は、`frontend/src/stores/` の5つのファイルと `resumeStore.ts` と `testUtils.tsx` の状態を戻す処理を、自前の状態の仕組みに替える。外から見える関数の名前は変えない。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/stores src/features/resume/stores` が、ブラウザに保存する状態のテストを書くタスク1.11で足した場合を変えずに成功する
  - 受入基準とテストの対応: 要件1の受入基準1の5つ目(ブラウザに保存した設定が失われない)は、タスク1.11で書いた `themeStore.test.ts` と `userAuthStore.test.ts` の場合が、書き換えずに通ることで確かめる。要件8の受入基準4(テストが確かめる中身を減らさない)は、`git diff` で消した `expect` の行が無いことで確かめる
  - _要件: 1.1, 6.3, 8.4_

- [x] 6.3 ファイルを保存させる処理を自前で作る (並行可)

  Claude は、`frontend/src/lib/saveFile.ts` を作ってテストを書き、`useExportResume.ts`、`useBackupResume.ts`、`useResumePdfPreview.ts` の file-saver の呼び出しを替える。Claude は、file-saver を差し替えていた `useExportResume.test.ts`、`useBackupResume.test.ts`、`useResumePdfPreview.test.tsx`、`resumeBackup.integration.test.tsx`、`resumeEditor.integration.test.tsx` を、自前の処理を差し替える形に書き直す。`resumeEditor.integration.test.tsx` では、file-saver の差し替えと、`saveAs` が呼ばれたことと渡した中身を確かめる行を、自前の処理を確かめる行に書き直す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/lib/__tests__/saveFile.test.ts src/features/resume/hooks src/features/resume/components/__tests__/resumeBackup.integration.test.tsx src/features/resume/components/__tests__/resumeEditor.integration.test.tsx` が成功する
  - 受入基準とテストの対応: 要件1の受入基準5(今と同じ名前で保存させる)は、`saveFile.test.ts` の「渡した名前で保存させる」と、`useExportResume.test.ts`、`useBackupResume.test.ts`、`useResumePdfPreview.test.tsx` の「ヘッダの名前で保存させる」「ヘッダが無ければ既定の名前で保存させる」で確かめる
  - _要件: 1.5, 6.3_
  - _対象の部品: ファイルの保存_

- [x] 6.4 入力が止まるまで待つ処理を自前で作る

  Claude は、`frontend/src/hooks/useDebounce.ts` の `useDebouncedCallback` と `useDebouncedValue` を作ってテストを書き、use-debounce の3か所の呼び出しを替える。Claude は、use-debounce を差し替えていた `useAutoSave.test.ts` と `resumeEditor.integration.test.tsx` を、自前の処理を差し替える形に書き直す。ファイルを保存させる処理を自前で作るタスク6.3も `resumeEditor.integration.test.tsx` を書き直すので、Claude は、このタスクをタスク6.3のあとに行う。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/hooks/__tests__/useDebounce.test.ts` と、書き直した2つのファイルと、入力が止まるまで待つ処理のテストを書くタスク1.9の3つのファイルが、タスク1.9で足した場合を変えずに成功する
  - 受入基準とテストの対応: 要件1の受入基準10(消したあとも同じテストが通る)は、タスク1.9で書いた場合が書き換えずに通ることで確かめる。要件6の受入基準3の8つ目(use-debounce を消し、入力が止まるまで待つ処理を自前で作る)は、`useDebounce.test.ts` の「止まってから最新の中身で1回動く」「待つ間に呼ばれると待ち直す」「画面が消えると動かない」「取り消すと動かない」で確かめる
  - _要件: 1.10, 6.3_
  - _依存: 6.3_

- [x] 6.5 2段階認証の番号の入力欄を自前で作る (並行可)

  Claude は、design.md の「2段階認証の番号の入力欄」の節のとおりに `frontend/src/components/ui/OtpInput.tsx` を作ってテストを書き、`TwoFactorForm.tsx` の react-verification-input を替え、部品の中身を取り出す書き方を消す。`OtpInput.tsx` は、入力欄の属性を、MUI の公式の文書が勧める `slotProps.htmlInput` で渡す。Claude は、`TwoFactorForm.test.tsx` の react-verification-input の差し替えを消し、design.md の「消すテストの場合の一覧」の「コード入力部品が包まれた形で届いても…」の場合を消す。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/components/ui/__tests__/OtpInput.test.tsx src/features/auth/components/__tests__` が、タスク1.6で書いた `TwoFactorForm.input.test.tsx` を変えずに成功する
  - 受入基準とテストの対応: 要件1の受入基準6(2段階認証の番号の入力欄が今と同じに動く)は、タスク1.6で書いた `TwoFactorForm.input.test.tsx` の場合が書き換えずに通ることと、`OtpInput.test.tsx` の「入力欄の文字の大きさと inputMode と autoComplete」で確かめる。要件7の受入基準3の2つ目(中身を取り出す書き方を消す)と要件8の受入基準4と5(消してよいテストの場合だけを消す)は、テストでなく、`git diff` で消した場合が design.md の一覧の1件だけであることを読んで確かめる
  - _要件: 1.6, 6.3, 7.3, 8.4, 8.5_
  - _対象の部品: 2段階認証の番号の入力欄_

- [x] 6.6 エラーを受け止める部品を自前で作る (並行可)

  Claude は、`frontend/src/components/errors/ErrorBoundary.tsx` を作ってテストを書き、`AppProvider.tsx` の react-error-boundary を替える。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/components/errors src/providers src/components/__tests__/errors.integration.test.tsx` が成功する
  - 受入基準とテストの対応: 要件6の受入基準3の4つ目(react-error-boundary を消し、エラーを受け止める部品を自前で作る)は、`ErrorBoundary.test.tsx` の「エラーを受け止めて alert の画面と Refresh のボタンを出す」と、`errors.integration.test.tsx` の今の場合で確かめる
  - _要件: 6.3_
  - _対象の部品: エラーを受け止める部品_

- [x] 6.7 Google Analytics に送る処理を自前で作る

  Claude は、`frontend/src/lib/analytics.ts` の `initAnalytics` と `trackPageView` を作ってテストを書き、`useGoogleAnalytics.tsx` の react-ga4 を替え、`AppProvider.tsx` の react-ga4 の初期化を `initAnalytics` に替える。Claude は、react-ga4 を差し替えていた `useGoogleAnalytics.test.tsx` と `src/providers/__tests__/AppProvider.test.tsx` を、自前の `analytics.ts` を差し替える形に書き直す。エラーを受け止める部品を自前で作るタスク6.6も `AppProvider.tsx` とそのテストを変えるので、Claude は、このタスクをタスク6.6のあとに行う。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/lib/__tests__/analytics.test.ts src/hooks/__tests__ src/providers` が、タスク1.10で書いた `useGoogleAnalytics.dataLayer.test.tsx` を変えずに成功する
  - 受入基準とテストの対応: 要件1の受入基準7(Google Analytics に今と同じ情報を送る)は、タスク1.10で書いた `useGoogleAnalytics.dataLayer.test.tsx` の場合が書き換えずに通ることで確かめる。要件6の受入基準3の6つ目(react-ga4 を消し、自前のコードで画面の移動を送る)は、`analytics.test.ts` の「測定の ID が無ければ何も読み込まない」「script を1つだけ足す」で確かめる
  - _要件: 1.7, 6.3_
  - _依存: 6.6_

- [x] 6.8 色を選ぶ欄を自前で作る (並行可)

  Claude は、design.md の「色を選ぶ欄」の節のとおりに `frontend/src/components/ui/ColorPicker.tsx` を作ってテストを書き、`ResumePdfPreviewModal.tsx` の react-colorful を替える。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/components/ui/__tests__/ColorPicker.test.tsx src/features/resume/components/export` が、色を選ぶ欄のテストを書くタスク1.8で足した場合を変えずに成功する
  - 受入基準とテストの対応: 要件1の受入基準10(消す部品の動きのうち確かめていない動きのテスト)は、色を選ぶ欄のテストを書くタスク1.8で書いた場合が書き換えずに通ることで確かめる。要件6の受入基準3の5つ目(react-colorful を消し、色を選ぶ欄を自前で作る)は、`ColorPicker.test.tsx` の「なぞっている間は欄の外でも追い、端で止める」「欄に移ったときにつまみを大きくする」で確かめる
  - _要件: 1.10, 6.3_
  - _対象の部品: 色を選ぶ欄_

- [x] 6.9 ファイルのドロップの欄を自前で作る (並行可)

  Claude は、design.md の「ファイルのドロップの欄」の節のとおりに `frontend/src/components/ui/FileDropZone.tsx` を作ってテストを書き、`RestoreSection.tsx` の react-dropzone を替える。Claude は、`RestoreSection.tsx` の型を `any` にした配列を正しい型にする。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/components/ui/__tests__/FileDropZone.test.tsx src/features/resume/components/backup src/features/resume/components/__tests__/resumeBackup.integration.test.tsx` が、ファイルのドロップの欄のテストを書くタスク1.7で足した場合を変えずに成功し、`git grep -n any frontend/src/features/resume/components/backup/RestoreSection.tsx` が型の `any` を出さない
  - 受入基準とテストの対応: 要件1の受入基準10(消す部品の動きのうち確かめていない動きのテスト)は、ファイルのドロップの欄のテストを書くタスク1.7で書いた場合が書き換えずに通ることで確かめる。要件6の受入基準3の9つ目(react-dropzone を消し、ファイルのドロップの欄を自前で作る)は、`FileDropZone.test.tsx` の「欄を押すと選ぶ画面が開く」「Enter とスペースで開く」で確かめる。要件15の受入基準2(すぐ直せる不具合を直してテストを入れる)は、`pnpm run typecheck` が `any` を直した型で成功することで確かめる
  - _要件: 1.10, 6.3, 15.2_
  - _対象の部品: ファイルのドロップの欄_

- [x] 6.10 GitHub と Google の公式の記号を出す部品を作る (並行可)

  Claude は、GitHub と Google が配る公式の記号のファイル3つを `frontend/src/assets/brand/` に置き、`frontend/src/components/ui/BrandIcon.tsx` を作ってテストを書き、`LoginForm.tsx` と `AuthProviderField.tsx` の react-icons を替える。
  - 完了の確かめ方: `run-check.sh frontend pnpm exec vitest run src/components/ui/__tests__/BrandIcon.test.tsx` と、タスク1.10で記号の場合を足した2つのファイルが成功する
  - 受入基準とテストの対応: 要件6の受入基準3の7つ目(公式の素材を形と色を変えずに使う)は、`BrandIcon.test.tsx` の「画面の色の設定に合う記号のファイルを img で出す」で確かめる。要件1の受入基準10(消す部品の動きのうち確かめていない動きのテスト)は、Google Analytics の送信と公式の記号のテストを書くタスク1.10で書いた「記号は読み上げられない」「記号の大きさ」が書き換えずに通ることで確かめる
  - _要件: 1.10, 6.3_
  - _対象の部品: GitHub と Google の公式の記号_

- [x] 6.11 使わなくなった部品と、使っていない部品を消す

  Claude は、タスク6.2から6.10で替えた zustand、file-saver、use-debounce、react-verification-input、react-error-boundary、react-ga4、react-colorful、react-dropzone、react-icons の9つの部品と、file-saver の型の部品 `@types/file-saver`、dnd-kit の4つの部品、mui-file-input を `frontend/package.json` から消す。Claude は、どこからも使われていない `frontend/src/components/dnd/` を消す。Claude は、タスク6.5、6.8、6.9、6.10で作った `OtpInput`、`ColorPicker`、`FileDropZone`、`BrandIcon` の4つの部品を書き出す行を `frontend/src/components/ui/index.ts` に足し、4つの部品を使う画面の読み込みを `@/components/ui` からの読み込みにそろえる。Claude は、4つのタスクを並べて行うので、4つのタスクでは部品をそれぞれのファイルから直接読み込み、同じ `index.ts` を変えない。
  - 完了の確かめ方: `run-check.sh frontend pnpm install --frozen-lockfile` と `run-check.sh frontend pnpm exec knip` と `run-check.sh frontend pnpm run typecheck` と `run-check.sh frontend pnpm exec vitest run` が成功し、`git grep -n -e file-saver -e use-debounce -e react-ga4 -e react-verification-input -e react-error-boundary -e react-colorful -e react-dropzone -e react-icons -e zustand -e @dnd-kit -e mui-file-input frontend/src` が行を出さず、`pnpm-lock.yaml` に `---` の行が無い
  - 受入基準とテストの対応: 要件6の受入基準2と3(部品を消す)は、テストでなく、`frontend/package.json` を読んで確かめる。要件15の受入基準2(使っていない部品のファイルを消す)は、`pnpm exec knip` の成功で確かめる
  - _要件: 6.2, 6.3, 15.2_

- [x] 6.12 要らなくなった版の上書きを消し、残る回り道を確かめる

  Claude は、`pnpm-workspace.yaml` の版の上書きを1つずつ外し、`pnpm why` で上書きした版より古い版が入らなければ消す。Claude は、残った上書きと `packageExtensions` が design.md の「残る回り道の一覧」と同じかを確かめ、違えば一覧に足す変更を所有者に示して止まる。
  - 完了の確かめ方: 外した上書きごとに `pnpm why` の出力に上書きした版より古い版が無く、残った上書きが「残る回り道の一覧」の上書きと同じで、`pnpm-workspace.yaml` に `minimumReleaseAge: 4320` と `allowBuilds` が残っている
  - 受入基準とテストの対応: 要件7の受入基準1、2、6(要らない上書きを消し、残るものに理由がある)と要件8の受入基準3(pnpm の2つの設定を残す)は、テストでなく、`pnpm why` の出力と `pnpm-workspace.yaml` と design.md の一覧を読んで確かめる
  - _要件: 7.1, 7.2, 7.6, 8.3_

- [x] 6.13 消した部品の名前を書いた文書を書き換える

  Claude は、`frontend/CLAUDE.md` と `.kiro/steering/tech.md` の、Zustand と消した部品の名前と、それを前提にした状態の置き場の決まりを、自前の部品に合わせて書き換える。
  - 完了の確かめ方: `git grep -n -i -e zustand -e file-saver -e react-ga4 -e react-icons -e react-dropzone -e react-colorful -e use-debounce -e react-verification-input -e react-error-boundary -- frontend/CLAUDE.md .kiro/steering/tech.md` が行を出さない
  - 受入基準とテストの対応: 要件11の受入基準7(消す部品の名前を書いた文書を書き換える)は、テストでなく、`git grep` の出力と2つの文書の状態の置き場の決まりを読んで確かめる
  - _要件: 11.7_

- [x] 6.14 テストの読み込み方の設定を消し、テストをすべて流して PR を出す

  Claude は、`vite.config.ts` のテストの設定から `deps.interopDefault` を消した完成版を置き場 `place-6/` に作り、実装のメモの「所有者に置いてもらう」のとおりに置いてもらう。Claude は、`/verify-frontend` を流して PR を出す。Claude は、design.md の「変わる動きの一覧」の動きと、この PR で変わった動きを、前とあとを並べて PR の本文と所有者への返事に書く。
  - 完了の確かめ方: `/verify-frontend` が成功し、CI の比べる E2E のテストを含むすべての検査が成功し、PR の本文に変わった動きの前とあとと、「承認が要る理由」と「main に入れたときに本番で起きること」の欄がある
  - 受入基準とテストの対応: 要件7の受入基準3の1つ目(テストのときの読み込み方の設定を消す)は、テストでなく、置いた `vite.config.ts` を読んで確かめる。要件6の受入基準4と5(新しい部品を入れない)は、`git diff origin/main -- frontend/package.json` に足した `dependencies` の行が無いことで確かめる。要件1の受入基準9と11(悪くなるときは消さずに報告し、変わった動きを示す)は、テストでなく、PR の本文の前とあとの一覧で確かめる。要件8の受入基準1(割合の下限を下げない)は、`/verify-frontend` の `coverage` で確かめる
  - _要件: 1.8, 1.9, 1.11, 6.4, 6.5, 7.3, 8.1_

- [x] 7. 7つ目の PR で、画面のコードを公式の文書が勧める書き方に合わせ、文書を書き換える
- [x] 7.1 TypeScript の公式の文書が勧める設定と書き方に合わせる

  Claude は、`tsconfig.app.json` と `tsconfig.node.json` に、design.md の「公式の文書が勧める書き方の一覧」の TypeScript の設定を書いた完成版を置き場 `place-7/` に作り、このタスクの終わりに所有者に置いてもらう。書く設定は、`verbatimModuleSyntax`、`erasableSyntaxOnly`、`tsconfig.node.json` の `module` の `nodenext` と `target` の `es2023` である。Claude は、`enum UserState` を定数のオブジェクトとその値の型の組に書き換え、`src/vite-env.d.ts` の三重のスラッシュの型の読み込みを消す。
  - 完了の確かめ方: 所有者が置いたあと、`run-check.sh frontend pnpm run typecheck` が成功し、`git grep -n -w enum frontend/src` が行を出さない
  - 受入基準とテストの対応: 要件7の受入基準5(一覧の書き方に書き換える)は、テストでなく、置いた設定と `git grep` の出力で確かめる
  - _要件: 7.5_

- [x] 7.2 React の 19 と MUI の公式の文書が勧める書き方に合わせる

  Claude は、`TextField.tsx`、`BottomMenu.tsx`、`ErrorBunner.tsx` を、`forwardRef` を使わず `ref` を引数で受ける形にし、`resume/utils/index.ts`、`BottomMenu.tsx`、`ErrorBunner.tsx` の `import React` を使う名前だけの読み込みにする。タスク6.5で2段階認証の画面の `inputProps` は無くなっているので、Claude は、テストでないコードに `inputProps` が残っていないことを確かめる。
  - 完了の確かめ方: `run-check.sh frontend pnpm run lint` が `typescript/no-deprecated` の警告とエラーを出さずに成功し、替えた部品を使うテストのファイルが成功し、`git grep -n -e forwardRef -e "import React" -e inputProps -- frontend/src ":!*.test.*"` が行を出さない
  - 受入基準とテストの対応: 要件7の受入基準4(使うのをやめる書き方を使わない)は、`pnpm run lint` の `typescript/no-deprecated` の結果で確かめる。要件7の受入基準5(公式の文書が勧める書き方に書き換える)は、`git grep` の出力で確かめる
  - _要件: 7.4, 7.5_

- [x] 7.3 残りの道具の名前を書いた文書と設定を書き換える

  Claude は、design.md の「書き換えるファイルの一覧」のうち、まだ書き換えていない `README.md` の使う技術の表、`.kiro/steering/tech.md`、`.kiro/steering/structure.md`、`REVIEW.md`、`.kiro/settings/templates/specs/design.md`、`.kiro/settings/templates/steering/tech.md`、`docker/frontend/.devcontainer/devcontainer.json` を書き換える。Claude は、`.claude/skills/spec-review/rules/design.md` の完成版を置き場 `place-7/` に作る。
  - 完了の確かめ方: 書き換えたファイルを `git grep -n -i -e eslint -e prettier` で探し、design.md の「書き換えないファイル」のほかに行が出ない。`devcontainer.json` が oxc のエディタの拡張を持つ
  - 受入基準とテストの対応: 要件11の受入基準1、2、5、6(書き換えるファイルの全部を一覧のとおりに書き換える)は、テストでなく、`git grep` の出力と design.md の一覧を突き合わせて確かめる
  - _要件: 11.1, 11.2, 11.5, 11.6_

- [x] 7.4 `.gitignore` の不足を直し、見つけた不具合の扱いをまとめる

  Claude は、`frontend/.gitignore` に `.stryker-tmp/`、`reports/`、`.vitest/` を足す。Claude は、大タスク1からこの大タスクまでで見つけた不具合を、すぐ直したものと、起票したものに分けて、PR の本文に書く。
  - 完了の確かめ方: `git check-ignore frontend/.stryker-tmp/a frontend/reports/a frontend/.vitest/a` が3つのパスを出す
  - 受入基準とテストの対応: 要件15の受入基準2(すぐ直せる不具合を PR の中で直し、テストを入れる)は、`git check-ignore` の出力で確かめる。要件15の受入基準3と4(今と同じと決めた動きを変える直しの扱いと、すぐ直せない不具合の起票)は、テストでなく、PR の本文の不具合の一覧と、起票した Issue の番号で確かめる
  - _要件: 15.2, 15.3, 15.4_

- [x] 7.5 所有者に置いてもらい、テストをすべて流して PR を出す

  Claude は、実装のメモの「所有者に置いてもらう」のとおりに置いてもらったあと、`/verify-frontend` を流して PR を出す。
  - 完了の確かめ方: `/verify-frontend` が成功し、CI の比べる E2E のテストを含むすべての検査が成功し、PR の本文に「承認が要る理由」と「main に入れたときに本番で起きること」の欄がある
  - 受入基準とテストの対応: 要件1の受入基準8の1つ目と2つ目(単体のテストと E2E のテストを流す)は、`/verify-frontend` と CI の E2E のテストの成功で確かめる。要件8の受入基準1(割合の下限を下げない)は、`/verify-frontend` の `coverage` で確かめる
  - _要件: 1.8, 8.1_

- [x] 8. 8つ目の PR で、あとの時間を測り、前とあとの写真を比べる
- [x] 8.1 入れ替えのあとの時間を測り、前とあとを並べる

  Claude は、入れ替えの前の時間を測ったタスク1.12と同じ PC で、同じ手順で5つのコマンドの時間を測り、`timing.md` に前とあとを並べた表を書く。長くなった項目には理由を添える。
  - 完了の確かめ方: `timing.md` に、5つのコマンドの前とあとの5回の値と真ん中の値の表と、測った PC の4つの値と、長くなった項目の理由がある
  - 受入基準とテストの対応: 要件10の受入基準1から4(時間を前とあとに同じ条件で測り、表にして示す)は、テストでなく、`timing.md` の表を読んで確かめる
  - _要件: 10.1, 10.2, 10.3, 10.4_

- [x] 8.2 前とあとの写真を比べて所有者に示す

  Claude は、大タスク7の PR を main に入れたときの CI の実行の成果物 `e2e-smoke-report` を `gh run download` で取り出す。成果物の保存の期間が過ぎていれば、Claude は、`gh run rerun` でその実行の E2E のジョブを動かし直してから取り出す。Claude は、取り出した写真を `baseline/screenshots/` の写真と中身で比べ、違う画面の前とあとの写真を並べて所有者に示す。所有者が写真を確かめて答えるまで、Claude は、配信の形が変わっていないことを確かめて PR を出すタスク8.3に進まない。
  - 完了の確かめ方: 19の行き先と2つの幅の38組を比べた結果と、違う画面の写真の組を所有者に示し、所有者が答えている
  - 受入基準とテストの対応: 要件1の受入基準1と受入基準8の3つ目(写真を比べて違う画面を示す)は、テストでなく、所有者に示した写真の組と所有者の答えで確かめる
  - _要件: 1.1, 1.8_

- [x] 8.3 配信の形が変わっていないことを確かめて PR を出す

  Claude は、`git log` で、本番に画面を配るワークフロー `.github/workflows/release.yaml` と `terraform/` を、この spec の PR のどれも変えていないことを確かめる。Claude は PR を出し、PR の本文に `timing.md` の表を写す。
  - 完了の確かめ方: `git log origin/main -- .github/workflows/release.yaml terraform/` に、この spec の PR のコミットが無く、CI のすべての検査が成功し、PR の本文に時間の表がある
  - 受入基準とテストの対応: 要件10の受入基準3(前とあとの表を残す)は、テストでなく、PR の本文の表で確かめる。要件13の受入基準1と2(配信の形を変えない)は、テストでなく、`git log` の出力で確かめる
  - _要件: 10.3, 13.1, 13.2_

## 実装のメモ

- PR の分け方と進め方: 次の5つのとおりに進める。
  - 1回の起動で進める範囲: `/kiro-impl` は、1回の起動で、`_保留:_` の無い大タスクだけを進め、最後の `/kiro-validate-impl` と `/ship-it` で1つの PR を出す
  - 保留の条件の確かめ方: 所有者が次の PR のために `/kiro-impl frontend-modernization` を打ったら、親の会話の Claude は、Step 3 でタスクを1つずつ実装する繰り返しを始める前に、`gh pr list` と `gh pr view` で、次の大タスクの `_保留:_` の条件が満たされたかを確かめる
  - 条件を満たしたときと満たしていないとき: 満たされていれば、親の会話の Claude は、main から新しいブランチを作り、次の大タスクの小タスクの `_保留:_` の行だけを消してコミットしてから進める。満たされていなければ、何が足りないかを所有者に示して止まる
  - タスク2.4の進め方: 親の会話の Claude は、大タスク3からあとの `/kiro-impl` の起動のたびに、Step 3 でタスクを1つずつ実装する繰り返しを始める前に、タスク2.4の `_保留:_` の条件を確かめる。条件を満たしていれば、親の会話の Claude はタスク2.4を行い、`_保留:_` の行を消し、tasks.md のタスク2.4の行の `- [ ]` を `- [x]` に書き換えて、その会話の PR に入れる
  - 大タスク1のブランチ: 大タスク1は、今のブランチ `refactor/frontend-modernization` で進める
- `/kiro-validate-impl` の範囲: `/kiro-validate-impl` は、その PR で進めた大タスクだけを判定する。`_保留:_` のまま残した大タスクとタスク2.4は、未完了として扱わない
- 受入基準の確かめ方: 要件の受入基準のうち、Claude の進め方の決まりと、文書と PR の本文と所有者への返事で満たすものは、テストのコードでなく、「受入基準とテストの対応」の行に書いた文書か記録を読んで確かめる
- コマンドの書き方: タスクの `run-check.sh frontend` は、`bash .claude/scripts/parallel/run-check.sh frontend` を指す
- 置き場: Claude は、CLAUDE.md の「ゲート設定ファイル」に当たるファイルと、design.md の「道具ごとの設定のファイルの一覧」のファイルの完成版を、会話の scratchpad の `place-<大タスクの番号>/` に、本来のパスと同じフォルダの形で作る。ゲート設定ファイルに当たるのは、`.github/` と `.claude/` の下のファイル、frontend の lint と書式と型のチェックとテストと Stryker と knip の設定のファイル、`frontend/package.json` の依存の版と `packageManager` のほかの欄である。許可の設定の `Write(.github/**)` は、作業フォルダの中の置き場の下の `.github/` にも当たるためである。scratchpad は会話ごとのフォルダなので、Claude は、置き場に作ったファイルを所有者に置いてもらうまで、同じ会話で進める。`frontend/package.json` の依存の版は、Claude が `pnpm add` と `pnpm remove` で直接変える。置き場の `package.json` は、置いてもらう直前の本来の `package.json` から作る
- 所有者に置いてもらう: Claude は、所有者に、置き場から本来の場所への `cp -r <置き場>/. <本来の場所>/` を、絶対パスで書き、`&&` でつないだ1つのコマンドで示し、置く理由を添える。消すファイルがあるときは、同じコマンドに `git rm <パス>` をつなぐ。所有者が置いたあと、Claude は `cmp` で置き場と本来の場所を比べる。`cmp` が止められたら、Read で両方を読んで比べる。比べて同じだと分かったら、Claude は、置いてもらったファイルを置き場から消す。置き場に残すと、あとで同じ置き場を置いてもらうときに、古いファイルが、そのあとに Claude が変えた本来の場所のファイルを上書きするためである。置いたファイルをあとのタスクで直すときは、Claude は、もう一度置き場に完成版を作って置いてもらう
- 検査用の写し: Claude は、作業フォルダを `git archive HEAD` で scratchpad の一時フォルダに写し、まだコミットしていないファイルと置き場のファイルを本来のパスで重ねた写しで、置き場のファイルのテストを流す。まだリポジトリに無いファイルを `docker -v` で作業フォルダに重ねると、作業フォルダに0バイトのファイルが残るので、Claude はそうしない
- 作り直しの検査を確かめる写し: `run-check.sh` は git の作業フォルダの最上位を読み込むので、Claude は、タスク5.10の完了を確かめるときは、`.kiro/steering/tech.md` の「テストの完全性」と同じく、scratchpad に `git worktree add --detach <写し> HEAD` で写しを作る。Claude は、まだコミットしていないファイルと置き場のファイルを写しの本来のパスに重ね、写しの最上位で `git add -A` を打つ。Claude は、写しの最上位で `run-check.sh frontend pnpm run generate:api` と `git diff --exit-code -- frontend/src/lib/api/generated` を打つ。終わったら、Claude は `git worktree remove --force <写し>` で写しを消す
- テストを流す環境: 大タスクの途中の小タスクでは、Claude は、そのタスクで変えたファイルのテストだけを流す。シェルのテストは、この PC の Git Bash で流す。大タスクの最後の小タスクでは、Claude は、`docker run --rm -v "<フォルダ>:/src:ro" alpine:3` で写しを読むだけの形で渡し、コンテナの中で別のフォルダに写してから、`apk add --no-cache bash perl git curl jq` のあとで変えたスクリプトのテストを流す。shellcheck は `koalaman/shellcheck:v0.11.0` に変えた `.sh` を渡し、actionlint は `rhysd/actionlint:1.7.12` で流す
- E2E のテスト: frontend のコンテナには Playwright のブラウザが無いので、E2E のテストは CI でだけ流れる。途中の小タスクでは、Claude は `run-check.sh frontend pnpm exec playwright test --list` で、テストのファイルが読めて場合が一覧に出ることを確かめる。E2E のテストのファイルは `typecheck` の対象に入らず、Playwright が読み込むときに変換する
- 新しく書いた E2E のテストの完了条件4: E2E のテストは CI でだけ流れるので、Claude は、新しく書いた E2E のテストを、作業フォルダの外の写しでなく、一時のコミットを push して CI で失敗させて確かめる。PR を作ると `auto-merge.yaml` が自動のマージを予約し、必須の検査がすべて成功した時点で PR がマージされる。そのため、Claude は、一時のコミットを、正しいコミットだけの push より先に push し、CI が成功するのは、最後に一時のコミットを戻した push だけにする。比べる E2E のテストでは、Claude は、タスク1.13で次の順に push する。
  1. Claude は、基準を置いたコミットと、1つ目の一時のコミットを一緒に push する。1つ目の一時のコミットは、タスク1.2から1.6の場合のうち、画面の移り先、知らせの文、保存させたファイルの名前、2段階認証の枠の大きさと間隔、2段階認証の入力の位置の枠の描き分けをテストの中で確かめる場合ごとに、テストの期待の値を1つ変える。Claude は、CI の E2E のテストの報告で、期待の値を変えた場合がすべて失敗し、ほかの場合が成功したことを確かめる。基準は正しいので、ここで失敗した場合は、要求の記録を基準と比べる確認でなく、期待の値の確認で失敗している
  2. Claude は、1つ目の一時のコミットを `git revert` で戻したコミットと、2つ目の一時のコミットを一緒に push する。2つ目の一時のコミットは、操作ごとに `baseline/requests.json` の値を1つずつ変える。Claude は、CI の E2E のテストの報告で、`regression.spec.ts` の要求の記録を基準と比べる場合がすべて失敗し、`smoke.spec.ts` と `email-verification.spec.ts` の場合が成功したことを確かめる
  3. Claude は、2つ目の一時のコミットを `git revert` で戻して push し、CI のすべての検査が成功することを確かめる

  写真を撮る場合は、写真が違っても失敗しない場合なので、Claude は壊して確かめない。あとのタスクで足す E2E のテストも、Claude は、同じく、正しいコミットだけの push より先に一時のコミットを push し、1件につき1か所を壊して失敗を確かめてから戻す
- 比べる E2E のテストの基準: Claude は、大タスク2からあとで、`baseline/requests.json` と `baseline/screenshots/` を書き換えない。記録が基準と違って CI が失敗したときは、Claude は、違いが design.md の「変わる動きの一覧」の動きか、要件1の受入基準1の今より悪い結果かを確かめ、悪い結果ならコードを直す。どちらとも決められないときは、Claude は所有者に前とあとを示して止まる
- 横取りした要求の Cookie と本文: Chromium では、`context.route` で横取りして `route.fulfill` で答えた要求でも、`request.allHeaders()` にブラウザが付けた Cookie が出て、`credentials: "omit"` の要求では出ない(タスク1.1 で実測)。`FormData` に入れたファイルの中身も `postDataBuffer()` に入る。ディスクのファイルを `setInputFiles` で選んで送るときは、タスク1.4 でファイルの部分の中身の長さが0でないことを確かめる
- CI で動くスクリプト: CI のワークフローが呼ぶスクリプトを作るか直すときは、`.github/CLAUDE.md` の「CI で動くスクリプトを手元で確かめる」に従う
- ワークフローを変える PR: ワークフローを変えた PR では、Claude は、README のワークフローの一覧の表と Mermaid の図も直す
- 部品の版の一覧: Claude は、`pnpm-lock.yaml` を変えるすべての PR で、ファイルに文書の区切りの行 `---` が無いことを確かめる
- 作業中に見つけた不具合: Claude は、design.md の「作業中に見つけた不具合の扱い」の5つの条件を満たす不具合を、その時に作っている PR で直し、直したことを確かめるテストを入れ、直す前とあとの動きを PR の本文に書く。満たさない不具合は、`.claude/skills/file-issue/SKILL.md` に従って起票し、作業を続ける
- 止まって所有者に報告するとき: Claude は、次の4つのときに、変えずに止まって所有者に報告する。報告に書くことは、design.md のそれぞれの節の「失敗したとき」に従う
  - Claude が部品を消して自前で作ると今より悪い結果になり、自前のコードを直しても避けられないとき
  - Claude が、部品を入れないと作れないと分かったとき
  - Claude が、`backend/api/openapi.yaml` の定義が backend の答えと食い違うと分かったとき
  - Claude が、配信の形を変えるべきだと分かったとき
- PR の本文: この spec の PR の本文には、`Spec: .kiro/specs/frontend-modernization` と `Refs: #1110` を書く。所有者の承認が要る PR では、「承認が要る理由」と「main に入れたときに本番で起きること」の2つの欄を書き、PR を作ったときの所有者への返事に、この2つの欄をそのまま写す
- 公開のリポジトリ: Claude は、まだ直していないセキュリティの穴を、Issue、PR、コミット、spec の本文に書かない
- 2段階認証の番号の枠の今の大きさ: タスク1.5で、組み立てた今の画面を実際のブラウザで開いて測ると、枠の幅は design.md の「2段階認証の番号の入力欄」の節の 40px と 56px にならない。react-verification-input が、枠を幅 300px の箱に並べ、間隔を除いた幅を6つで等しく分けるためである。幅が 600px より狭いときは約 43.3px、600px 以上のときは約 36.7px になる。枠の高さ(48px と 56px)と間隔(8px と 16px)は design.md のとおりである。要件1の受入基準6の7つ目は「今と同じに変わる」なので、比べる E2E のテストの「狭い幅の枠の大きさと間隔」「広い幅の枠の大きさと間隔」は今の値を確かめる。タスク6.5で `OtpInput` を作るときは、枠の幅を今の値に合わせる。比べる E2E のテストは、読み上げの名前が `verification input` の入力欄のあとに、同じ親の下に並ぶ6つの要素を枠として測るので、`OtpInput` も枠をこの並びで描く
- 2段階認証の番号の入力欄のテストの場合: タスク1.6で、Claude は、`TwoFactorForm.input.test.tsx` に、受入基準とテストの対応の行の9つの名前のほかに「矢印のキーで文字の間を動かず、文字を最後に足す」を足し、「6桁の貼り付けを6つの枠に入れる」に間に空白を挟んだ番号の貼り付けの確かめを足した。また、`regression.spec.ts` の「2段階認証の番号の枠」に「入力の位置の枠をほかの枠と違う枠線で描く」を足した。どれも、design.md の「消す部品の動きの一覧」の react-verification-input の節にあり、今のテストが確かめていない動きで、要件1の受入基準10がテストを求めているためである。同じ節の「見た目」の3つの枠の描き分けは、単体のテストでは部品のクラス名に頼らないと確かめられないので、E2E のテストで、計算された枠線の色と太さを比べて確かめる。入力の済んだ枠とまだ入力していない枠は、背景の色の値が白と透明で違うが、枠が白い面の上にあるため見た目は同じである(タスク1.6で実測)。そのため、Claude は、この2つの描き分けを確かめない。この E2E のテストは、「新しく書いた E2E のテストの完了条件4」の1つ目の一時のコミットで、期待の枠の番号を1つ変えて失敗を確かめる。タスク6.5で `OtpInput` を作るときは、入力の位置の枠を今と同じにほかの枠と違う枠線で描く。また、「どの枠を押しても入力欄に移る」は枠そのものを押して確かめるので、`OtpInput` は、枠を押したときに入力欄へ移る処理を枠に付ける
- ファイルのドロップの欄のテストの場合: タスク1.7で、Claude は、`RestoreSection.test.tsx` に、受入基準とテストの対応の行の7つの名前のほかに、「受け付ける種類のドラッグで文を出す」「Thumbs.db を無視する」「拡張子だけが JSONのファイルを受け付ける」「種類だけが JSONのファイルを受け付ける」「拡張子が大文字のファイルを受け付ける」「欄の役割は presentation で、隠した入力欄には Tab で移れない」を足した。どれも design.md の「消す部品の動きの一覧」の react-dropzone の節の動きで、今のテストが確かめていないためである。消すボタンをマウスで押す場合と、2つのファイルを落とす場合は、前からある場合が確かめているので、「消すボタンでは選ぶ画面が開かない」はキーボードで押す場合を、「2つ以上のファイルを受け付けない」は3つのファイルを落とす場合と、選ぶ画面で1つしか選べないことを確かめる。種類の空いたファイルは、react-dropzone が使う file-selector が、拡張子から種類を補う(タスク1.7で、部品の中のコードを読んで確かめた)。そのため、タスク6.9で `FileDropZone` を作るときは、種類の空いたファイルを拡張子で、大文字と小文字を区別せずに受け付ける
- 色を選ぶ欄のテストの場合: タスク1.8で、Claude は、`ResumePdfPreviewModal.test.tsx` の「色を選ぶ欄」の場合で、四角と帯の位置を、画面の左上から幅 200、高さ 100 に決めて確かめる。happy-dom が部品の大きさを測らないためである。押す位置となぞる位置は、画面の上の位置とページの上の位置を同じ値で渡す。user-event は矢印のキーにキーの番号を付けないので、キーは、ブラウザと同じ名前と番号を付けて送る。そのため、タスク6.8で `ColorPicker` を作るときは、位置を部品の大きさと画面の上の位置から求め、なぞっている間の動きは欄の外の要素に届いても追い、矢印のキーでは画面を動かす普段の動きを取り消し、矢印のほかのキーでは取り消さない。また、これらの場合は、知らせた色の値を `bf8f8f` のように1文字まで比べるので、`ColorPicker` は、色の値への直し方と丸め方を react-colorful と同じにする。カラーコードの欄の処理が色の値を小文字にして先頭の `#` を除くので、これらの場合は、色を選ぶ欄が大文字や `#` の無い値を返しても失敗しない(タスク1.8で、大文字は react-colorful の写しを大文字を返すように壊して確かめ、`#` はカラーコードの欄の処理のコードを読んで確かめた)。そのため、タスク6.8では、`ColorPicker.test.tsx` で、`ColorPicker` が知らせる値が `#` で始まる小文字の6桁であることを確かめる。離したあとに追わないことは、react-colorful では、離したときに動きを受けるのをやめる処理と、ボタンを押していない動きを無視する処理の2つが守るので、片方だけを壊してもこれらの場合は失敗しない(両方を壊すと失敗する)。また、Claude は、受入基準とテストの対応の行の6つの名前のほかに、「指でなぞっても値が追い、指を離したあとのマウスの出来事では動かない」を足した。要件1の受入基準10が指での操作のテストを求め、design.md の「消す部品の動きの一覧」の react-colorful の節に指の動きがあるためである。user-event は指のポインターの出来事だけを送り、react-colorful が受ける指の出来事を送らないので、この場合は、ブラウザと同じく両方の出来事を送り、指を離したすぐあとのマウスの出来事を、ポインターの出来事を伴わずに送る。そのため、`ColorPicker` は、指の操作を Pointer Events で受ければ、この場合を書き換えずに通る
- 入力が止まるまで待つ処理のテストの場合: タスク1.9で、Claude は、`useResumePdfPreview.test.tsx` と `resumeList.integration.test.tsx` の場合では、最初の読み込みを本物の時計で待ってから偽の時計に切り替える。TanStack Query が画面への知らせを時計で遅らせて送り、`renderWithProviders` が用意する user-event が操作のたびに時計で待つので、初めから偽の時計にすると読み込みが終わらないためである。同じ理由で、一覧の検索の入力は `fireEvent.change` で入れる。今のコードの `close` は待っている呼び出しを取り消す処理を呼ばない。待っている呼び出しは時間が来ると動くが、そのときに動く最新の関数が、閉じたあとの経歴書の番号を空と見て何もしないので、作り直さない。そのため、タスク6.4で作る `useDebouncedCallback` は、時間が来たときに、呼ばれたときの関数でなく最新の関数を動かす。use-debounce の写しを、呼ばれたときの関数を動かすように壊すと、「作り直しと元に戻す操作と閉じる操作で待ちを取り消す」が閉じる操作の確かめで失敗することを、タスク1.9で確かめた
- Google Analytics の送信と公式の記号のテストの場合: タスク1.10で、Claude は、`useGoogleAnalytics.dataLayer.test.tsx` で、測定の ID を `vi.stubEnv` で決めたあとに `vi.resetModules` で読み込み直し、`AppProvider` と道筋を読み込んだときに react-ga4 の初期化が動くことを確かめる。そのため、タスク6.7で自前の送る処理に替えるときも、初期化を `AppProvider` の読み込みのときに動かし、`window.dataLayer` に `js` と `config` を積み、script を `document.body` に足す。happy-dom は足された script を読み込まない(読み込めないという知らせを出すだけで、外に通信しない)ので、テストは Google に何も送らない。記号の場合は、記号が役割も名前も持たないので、`testUtils.tsx` の `getBrandIcons` が要素を順にたどって `svg` と `img` を取り、`getIconSize` が `style` か `width` と `height` の属性から大きさを読む。そのため、タスク6.10で `BrandIcon` を作るときは、`<img>` の大きさを `style` か `width` と `height` の属性で、ログインのボタンでは `1em`、認証の方法の欄では 24px と 22px にする
- ブラウザに保存する状態のテストの場合: タスク1.11で、Claude は、`themeStore.test.ts` と `userAuthStore.test.ts` の「ブラウザへの保存」の場合で、`window.localStorage` を、書いた値を覚える代わりのものに差し替え、`vi.resetModules` のあとに `@/stores` を読み込み直した状態の置き場で確かめる。ファイルの先頭の読み込みは差し替えより先に動き、そのときに作られた状態の置き場は happy-dom の localStorage に書くためである。今のコードは、localStorage に書けないとき(容量を超えたときなど)に、書くときの例外を状態を変える処理の呼び出し元まで投げる。zustand 5.1.0 の `persist` が、読むときの例外は受け止めるが、書くときの例外は受け止めないためである(タスク1.11で、部品の中のコードを読んで確かめた)。タスク1.11は今のコードのまま通るテストを書くので、この場合を確かめない。タスク6.2で作る `persist` は、design.md の「失敗したときの扱い」のとおり、書けないときも例外を投げずに状態を変えて動き続ける
- 時間の測り方の pnpm の取り込み: タスク1.12で、Claude は、`run-check.sh` が毎回作る新しいコンテナで Corepack が pnpm を取り込み、その時間が `time pnpm run <コマンド>` の値に入ることを、測った出力で確かめた。取り込みの時間はネットワークで変わり、`format` の値が13秒から28秒まで揺れた。そのため、Claude は、`time` の前に `pnpm --version` を1回打って取り込みを済ませてから測った。タスク8.1であとの時間を測るときも、Claude は、同じく `pnpm --version` を先に打ってから測る。タスク2.1で pnpm を Corepack でなく `npm install -g` で入れると、取り込みが無くなるので、前とあとの条件が同じになる
- Node.js の 26 の localStorage とテスト: タスク2.3で、Node.js を 26 にすると、frontend の単体テストが 846件中 641件失敗した。Node.js は 25 から自前の localStorage を始めから用意し、保存先のファイルを渡さないと、その localStorage は使えない値になる。Vitest の 4.1.12 は、この値を happy-dom の localStorage に置き換えないので、状態の置き場が保存するところで例外が出る。Claude は、`vite.config.ts` のテストの設定に `execArgv: ["--no-experimental-webstorage"]` を足し、テストを動かす Node.js の自前の localStorage を切った(参照: https://nodejs.org/api/cli.html#--no-experimental-webstorage )。この指定は Vitest の 5 にするまでの一時の手当てである。Vitest は 5.0.0 で、happy-dom を使うテストで localStorage と sessionStorage を happy-dom のものに置き換えるようになった(参照: https://github.com/vitest-dev/vitest/pull/10293 )。タスク4.2で、Claude は、`vite.config.ts` の完成版からこの指定と説明の文を消し、所有者が置いたあと、指定なしで単体テストがすべて通ることを確かめる。通らないときは、Claude は、指定を戻して進めることをせず、所有者に報告する
- minimatch の上書きを残した理由: タスク3.4の本文は minimatch の版の上書きとその説明の文を消すと書くが、Claude は上書きを残し、説明の文を書き直した。上書きを外すと、@stryker-mutator/core の 9.6.1 が 11.0.1 より古い minimatch の 10.2.6 を入れ、タスク3.4の完了の確かめ方と、要件7の受入基準1と、design.md の「残る回り道の一覧」の「外しても古い版が入らなければ消す」に反するためである(タスク3.4で、上書きを外して `pnpm why minimatch` を打って確かめた)。上書きが要らなくなったかは、タスク6.12で確かめる
- escape-hatch のテストを流す場所: タスク3.5で、Claude の Git Bash で `test-check-escape-hatches.sh` を流すと、変える前のスクリプトでも21件が失敗した。スクリプトが `frontend/package.json` の設定の欄を比べるのに jq を使い、Git Bash に jq が無いためである。CI は Linux で流すので、Claude は、alpine のコンテナに bash、git、perl、jq と GNU の道具を入れ、置き場のファイルを写したフォルダでテストを流した。タスク3.7とタスク3.8で `.github/scripts/tests/` のテストを流すときも、Claude は同じ形のコンテナで流す
- タスク3.8で knip の指摘を片付けた: タスク3.8で knip を流すと、main の時点からある指摘が残って失敗した。所有者は、タスク6.11の本文が片付けると書いていない指摘があるので、この PR ですべて片付けると決めた。Claude は、dnd-kit の4つの部品と mui-file-input を `frontend/package.json` から消し、`frontend/src/components/dnd/` と `frontend/src/pages/index.ts` を消し、どこからも使われていない8つの書き出しをやめた。タスク6.11で、これらの部品とファイルはもう無いので、Claude は残りの部品だけを消す。knip の設定の助言(knip.json の入口の3つが重なっている)は、検査を失敗にしないので残した
- タスク3.8で ESLint と Prettier の名前の残りを書き換えた: `/ship-it` の決まりで、消した道具の名前の残りは同じ PR で消すので、Claude は、タスク7.3が書き換える文書と設定のうち、ESLint と Prettier の名前を書いた行を、タスク3.8で書き換えた。書き換えたのは、`README.md` の使う技術の表のリンターとフォーマッターの行、`.kiro/steering/tech.md`、`.kiro/steering/structure.md`、`REVIEW.md`、`.kiro/settings/templates/specs/design.md`、`.kiro/settings/templates/steering/tech.md`、`docker/frontend/.devcontainer/devcontainer.json` である。タスク7.3では、Claude は、これらのファイルの残りの部品の名前と、`.claude/skills/spec-review/rules/design.md` を書き換える
- orval の版: タスク5.3で、pnpm は design.md の orval 8.52.0 を入れなかった。8.52.0 は 2026-12-05T18:57Z に公開され、`pnpm-workspace.yaml` の `minimumReleaseAge` の72時間がまだ過ぎていないためである。Claude は 8.51.0 を入れた。8.51.0 も、research.md の「8.49.0 から TypeScript を読み込まない」を満たす。Claude は、タスク5.11の `/ship-it` の前に、2026-12-08T18:57Z を過ぎていれば `pnpm add -D orval@^8.52.0 --store-dir /pnpm-store` で上げ、`pnpm run generate:api` で作り直して差分が無いことを確かめる。過ぎていなければ、Claude は、食い違いと目的を満たす理由を PR の本文に書き、合否を所有者に決めてもらう。タスク5.11の `/ship-it` の時点(2026-12-07)では過ぎていなかった。所有者は、8.51.0 のまま出荷し、8.52 以降へは Dependabot の PR で上げると判断した
- 手元で部品を足すコマンド: `run-check.sh frontend` のコンテナで `pnpm add` を打つときは、`--store-dir /pnpm-store` を付ける。付けないと、pnpm が `node_modules` を作った置き場と違うと判断して失敗する
- 写しでテストを流すスクリプト: タスク5.2で、Claude は、壊した写しのテストを Python から流した。Python の `subprocess` に `bash` とだけ渡すと、Windows では WSL の bash が動き、テストが流れない。Claude は `shutil.which("bash")` で Git Bash を渡した。いくつかの写しを同時に流すときは、`run-check.sh` に `--wait` を付ける。付けないと、空きを待たずに失敗で終わる
- 起動のときの利用者の情報の取得だけに skipAuthRefresh を付けた: タスク5.8の本文は、`GET /api/users/me` を skipAuthRefresh を付けて送り、`useGetUserInfo` のテストで確かめると書く。Claude は、skipAuthRefresh を `AppLoader.tsx` の起動のときの取得だけに付け、`useGetUserInfo`(設定の画面の取得)には付けなかった。design.md の「apiClient」(220行)が skipAuthRefresh を起動のときの取得だけに付けると書き、要件1の受入基準3が、ログインの要る要求が 401 を返したらトークンを取り直して送り直すと書くためである。`useGetUserInfo` に付けると、設定の画面でログインの期限が切れたときにトークンを取り直さずエラーになり、今より悪くなる(要件1の受入基準1)。「skipAuthRefresh を付けて送る」のテストは `routeLoaders.test.ts` に置き、`useGetUserInfo.test.ts` には付けずに送ることのテストを置いた。タスクの本文との食い違いは所有者に報告し、所有者が 2026-12-07 にこの作り方で出荷してよいと判断した
- 書式の検査の範囲: `pnpm run format` は `./src` だけを見る。Claude は、oxfmt に `e2e` のパスを渡さない。渡すと、検査の対象外の `e2e/regression/` のファイルまで書き換わる
- useQuery のフックのテスト: 取った値の置き場(QueryClient)をテストどうしで共有すると、前のテストの値が残る。Claude は、`createQueryWrapper` をテストごとに作る
- gtag の呼び出しの積み方: タスク6.7で、Claude は、Google の測定の仕組み(gtag.js)が、`window.dataLayer` に関数の引数の一覧(arguments)の形で積んだものだけを命令として読み、ただの配列を読み捨てることを、実際のブラウザで確かめた(偽の測定の ID で、引数の一覧と、配列と、`Symbol.toStringTag` を "Arguments" にした物を積み、配列のぶんだけ Google に送られなかった)。Google の例の書き方 `dataLayer.push(arguments)` は lint の prefer-rest-params が拒むので、`analytics.ts` は、`Symbol.toStringTag` を "Arguments" にし、`length` を数え上げに出さない物を積む。gtag.js は `Object.prototype.toString` が "[object Arguments]" になるかで見分けている。`analytics.test.ts` の「呼び出しを、関数の引数の一覧と同じ形で積む」がこの形を確かめる
- 大文字の種類のテスト: タスク6.9で、Claude は、`new File([...], name, { type: "APPLICATION/JSON" })` で作ったファイルの種類が小文字になることを確かめた。File の作り方の決まりで、種類が小文字に直されるためである。そのため、種類を大文字と小文字を区別せずに比べる処理は、落としたファイルでは確かめられない。Claude は、ドラッグの間に渡す種類(素のオブジェクトの items)を大文字にして確かめた
- Google の G の記号のファイル: タスク6.10で、Claude は、Google の規約の頁が配る signin-assets.zip に G だけの SVG が無く、ログインのボタンの画像だけがあることを確かめた。Claude は、`Android + Web/SVG/Light/Theme=Light, Show text=No, Shape=Square, Platform=Android+Web.svg` から背景の四角と枠線の2つの path を除き、根の svg の viewBox を G の範囲(`10 10 20 20`)にして `google-g.svg` を作った。G の形と色の部分は変えていない。design.md の「そのまま置く」とはこの点が違うので、PR の本文の「AIが決めたこと」に書く。また、Vite は約4KB 未満の資産を中身を書いた URL にするので、記号のテストは src をファイル名で比べず、読み込んだ値と比べる
- タスク6.12で確かめた残す上書き: qs と minimatch の上書きは、外すと上書きした版より古い版が入るので残した。今の @stryker-mutator/core の 10.1.1 も、typed-rest-client の 2.3.1 を通して qs の 6.15.1 を固定で求め、minimatch を `~10.2.4` で求める。brace-expansion、js-yaml、postcss、browserslist の上書きは、外しても古い版が入らないので消した
- タスク6.14の品質チェックで直した誤り: タスク6.14の審査で lint と型の検査を流すと、タスク6.4、6.5、6.9で入った誤りが見つかった。テストを名前で選んで流す vitest は lint と型を調べないためである。oxlint の react(refs) は、ref を使う関数を描画の最中に `Object.assign` へ渡すと誤りにするので、Claude は `useDebouncedCallback` で、関数に `cancel` を足すのを代入の文に替えた。`getByDisplayValue` の返す型は `HTMLElement` なので、入力欄の `value` を spy するときは `getByDisplayValue<HTMLInputElement>` で取る
- 出荷の前に消した Zustand の名前: 大タスク6の出荷の前に、Claude は Zustand の名前の残りを探し、`README.md` の使う技術の表、`.kiro/steering/structure.md` の `stores/` の行、`.kiro/settings/templates/specs/design.md` の状態の持ち方の行、`.claude/skills/spec-review/rules/design.md` の申告しないものの行を、自前の状態の置き場に書き換えた。Zustand を消した PR に名前を残さないためである。タスク7.3では、これらのファイルの lint と書式の道具の名前だけを書き換える。`.kiro/specs/email-ownership-verification/design.md` の行は、承認済みの spec の記録なので書き換えていない
- タスク8.2の写真の比べの結果: Claude は、大タスク7の PR #1135 を main に入れたときの CI の成果物 `e2e-smoke-report` の写真を、`baseline/screenshots/` の38枚と中身で比べた。32組は同じだった。ログインと利用者の設定の画面の4組は、GitHub と Google の記号が、design.md の「変わる動きの一覧」のとおりに公式の形に変わった。2段階認証の画面の2組は、「変わる動きの一覧」に書いていない違いがあった。パソコンの幅では、番号の6つの枠と「認証」のボタンの間が 27px から 33px に広がり、カードが 6px 縦に長くなった。スマートフォンの幅では、カードの縦の長さが 2px ほど変わった。6つの枠の大きさと枠の間隔は前と同じだった。この画面にこの spec で加えた変更は、番号の入力欄の部品を自前の `OtpInput`(PR #1134)に替えたことだけである。所有者は、2026-12-08 に、開発用サーバで画面を見て、この違いを直さずに受け入れると答えた。余白がたまたま変わることは、要件1の受入基準1が反しないと決めている見た目の変化に当たる
- タスク2.4を Issue #696 に移した理由: 大タスク2の PR #1116 は 2026-12-07 10:47(日本時間)に main に入り、その日の Dependabot の frontend の PR #1112 は 09:17 に作られていた。そのため、タスク2.4は 2026-12-14 の Dependabot の実行まで確かめられない。所有者は、2026-12-08 に、マージのあとに仕組みが動くのを待って確かめる項目をまとめた Issue #696 にタスク2.4を移し、Issue #1110 を閉じると決めた

## 完了条件(全タスク共通)

Claude は、どのタスクでも、タスクの箇条書きの欄を書いたうえで、次の4つを満たしたときにタスクを完了とする。

1. Claude は、タスクが満たす requirements.md の受入基準(要件の番号付きの項目)ごとに、それを確かめるテストのファイル名とテスト名を「受入基準とテストの対応」の行に書く。Claude は、確かめるテストの無い受入基準を残さない。
2. タスクで変えたファイルを使うテストが、すべて成功している。`1.` や `2.` の見出しのタスクを大きなまとまりと呼ぶ。大きなまとまりの最後のタスクでは、加えて、そのまとまりのタスクで変えた領域の verify のスキル(`/verify-frontend` `/verify-backend` `/verify-terraform`)が、すべて成功している。
3. Claude は、テストを飛ばす設定、アサーションの削除、カバレッジや lint の対象からの除外を足して、完了条件を満たしたように見せない。CI の escape-hatch の検査が、これらの追加を機械で見つける。
4. Claude は、新しく書いたテストについて、テストの対象のコードを一時的に壊してテストが失敗することを確かめる。Claude は、新しいテスト1件につき1か所だけを、作業フォルダの外の写しで壊し、そのテストだけを流す。壊した写しの作り方と流し方は、`.kiro/steering/tech.md` の「テストの完全性」に従う。
