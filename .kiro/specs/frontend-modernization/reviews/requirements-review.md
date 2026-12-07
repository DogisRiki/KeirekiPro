## サイクル1 往復1(2026-12-06)

### 審査の範囲

範囲: 全体

### 実ファイルで確かめた文

- はじめに「部品の差分ファイル: … 5つの道具を書き換える5つのファイル」: frontend/pnpm-workspace.yaml 46-51行、frontend/patches/ の5つのファイル / 合っていた
- はじめに「版の上書き: … 今は9つある」: frontend/pnpm-workspace.yaml 24-40行 / 合っていた
- はじめに「テストのときの読み込み方の設定」: frontend/vite.config.ts 82-86行 / 合っていた
- はじめに「コードの中の回り道」: frontend/src/features/auth/components/TwoFactorForm.tsx 5-11行 / 合っていた
- 範囲の前提「開発環境の Node.js の版を変える PR と、pnpm-workspace.yaml を変える PR は、dependency-gate が見つけ」: .github/scripts/check-dependency-additions.sh 7-18行 / 合っていた
- 範囲の前提「品質チェックの設定のファイルの一覧と承認の決まりは CLAUDE.md の自律動作の境界」: CLAUDE.md の「自律動作の境界」のゲート設定ファイルの箇条 / 合っていた
- 要件1の1「paths.ts に書かれた19の行き先」: frontend/src/config/paths.ts 4-32行(19個) / 合っていた
- 要件1の2「X-XSRF-TOKEN に XSRF-TOKEN の値を写す」「Cookie を付けて送る」: frontend/src/lib/protectedApiClient.ts 11-14行、24-33行、frontend/src/lib/publicApiClient.ts 7-10行 / 合っていた
- 要件1の2「今の backend は、Content-Type、Cookie、CSRF のヘッダ、Origin、Access-Control-Request- のほかを読まない」: backend の *.go を `Header.Get(` `.Header[` `.Cookie(` で検索。backend/internal/httpapi/middleware/cors.go 36-67行、csrf.go 32-35行、internal/auth/middleware.go 37行、internal/httpapi/users.go 93行(マルチパートの部分のヘッダ)、生成コードの Cookie の読み取り / 合っていた
- 要件1の3「401 でトークンを1回取り直し、元の要求を送り直す」「取り直せなかったらログアウトし、ログイン画面に移り、文を知らせる」: frontend/src/lib/protectedApiClient.ts 38-55行、frontend/src/config/messages.ts 5行、frontend/src/lib/__tests__/protectedApiClient.test.ts 66-99行 / 合っていた
- 要件1の3「取り直している間にほかの要求にも 401 が返っても、取り直す要求は1回だけ」: axios-auth-refresh の中の動きで、作業フォルダに frontend/node_modules が無く開けなかった。今のテスト(protectedApiClient.test.ts)にもこの場面は無い / 確かめられなかった(指摘にはしない)
- 要件1の4 の6つの箇条: frontend/src/lib/axiosInterceptors.ts 12行、21-23行、29-32行、35-58行、61-64行、67-69行、72-75行 / 合っていた
- 要件1の5「Content-Disposition から名前を取り、取れなければ resume_backup.json / resume.pdf / resume.md」: useBackupResume.ts 21-24行、useExportResume.ts 23-26行、useResumePdfPreview.ts 83-85行 / 合っていた
- 要件1の6 の6つの箇条: TwoFactorForm.tsx 40-59行、73行、79-84行 / 合っていた
- 要件1の7「移った先のパスを送る。問い合わせの文字列と # のあとを送らない」: frontend/src/hooks/useGoogleAnalytics.tsx 11-20行、frontend/src/utils/analyticsUtils.ts 10-23行 / 食い違っていた(R1-1-10)
- 要件2 理由「今、開発者のコンテナと CI は Node.js の 24 で組み立てている」: docker/frontend/Dockerfile 1行、.github/actions/frontend-setup/action.yml 18行、.github/workflows/frontend-vuln-fix.yaml 38行、claude-auto-fix-target.yaml 329行 / 合っていた
- 要件2 理由「本番で動く部品の脆弱性の警告に限って、72時間待たずに入れられる」: .github/scripts/cooldown-match-alerts.sh 6-12行、64-93行 / 合っていた(深刻度が high か critical の条件もあるが、「限って」の言い方は誤りではない)
- 要件2の2「pnpm の今の 11」: frontend/package.json 5行、docker/frontend/Dockerfile 3行 / 合っていた
- 要件2の3「pnpm の2つの守りの設定」: frontend/pnpm-workspace.yaml 22行、53-55行 / 合っていた
- 要件3 の React 19、React Router 8、TypeScript 5.9、Vite 8: frontend/package.json 37行、44行、84行、85行 / 合っていた
- 要件4 理由「今の5つの部品の差分ファイルは、すべて ESLint とその追加の決まりのためのもの」: frontend/pnpm-workspace.yaml 37-51行 / 合っていた
- 要件4の2 の9つの箇条(今の lint が見つけるもの)と、console と debugger が警告であること: frontend/eslint.config.js 32-44行、82行、92-93行、95-100行、109行、130-138行、141-392行 / 合っていた
- 要件4の3「9つのほかの今の lint の決まり」: frontend/eslint.config.js 24行、32-44行、66行 / 9つと3つの集まりのほかに、ESLint の推奨、typescript-eslint の推奨、React の推奨、import の推奨、改行の決まりがある(R1-1-7)
- 要件5 のテストの道具の一覧: frontend/package.json 53-59行、66行、80-81行、86行 / 合っていた
- 要件6 の部品の一覧と、react-dropzone の今の版 15: frontend/package.json 20-47行 / 合っていた(@mui/icons-material は「MUI」に含めて読んだ)
- 要件6の2「dnd-kit と mui-file-input は画面のコードがどこからも読み込んでいない」: frontend/src を `@dnd-kit|mui-file-input` で検索して0件 / 合っていた
- 要件6の3「axios が頼る別の部品のために、版の上書きを1つ置いている」: frontend/pnpm-workspace.yaml 25行(follow-redirects) / 合っていた
- 要件6の4「入力の欄の値を画面の部品の中で持つのが tech.md の決まり」: .kiro/steering/tech.md 46-48行 / 合っていた
- 要件8の1「文 79%、分かれ道 59%、関数 80%、行 80%」: frontend/vite.config.ts 93-98行 / 合っていた
- 要件9の1 の escape-hatch が今見つける注釈: .github/scripts/check-escape-hatches.sh 150-154行、323-326行 / 合っていた
- 要件9の2 の「4か所」: .github/CODEOWNERS 33-44行、check-escape-hatches.sh 212-224行、.claude/settings.json 76-79行、CLAUDE.md の自律動作の境界 / 4か所はあるが、同じ一覧が .github/claude-auto-fix/prompt.md 11-13行にもある(R1-1-6)
- 要件9の3「コマンドの名前 format、lint、typecheck、coverage、build」: frontend/package.json 9-18行、.github/workflows/ci.yaml 202-212行、frontend/CLAUDE.md の完了前コマンド / 合っていた
- 要件9の5 の5つの仕組み: .github/workflows/canary.yaml と .github/scripts/create-canary-prs.sh 9行、.github/scripts/collect-coverage.sh、.github/workflows/mutation-report.yaml、ci.yaml、frontend-deploy.yaml / 合っていた
- 要件11の1、11の2 が挙げる文書のほかで、frontend の道具の名前を書いたもの: CLAUDE.md・.claude・.github・doc・.kiro・README・docker・compose.yaml を `eslint|prettier|vitest` で検索 / .kiro/steering/structure.md 10行・60行・63行、REVIEW.md 9行・17行、.kiro/settings/templates/specs/design.md 47行・51行、docker/frontend/.devcontainer/devcontainer.json 11-56行、.github/claude-auto-fix/prompt.md 13行が、要件11のどちらの分け方にも入っていない(R1-1-8)
- 要件12の3「開発者のコンテナの Node.js は Dependabot が上げる」: .github/dependabot.yml 101-131行(119-121行で major、128-129行で node の minor と patch を除外)、.github/ci-tool-versions.json 4-19行(dev に docker/frontend/Dockerfile)、.github/scripts/ci-tool-version-update.sh 122-135行 / 食い違っていた(R1-1-9)
- 要件12の5「今の説明は、pnpm 11 を試しの段階で支えていることと、複数の文書の形で警告が出なくなること」: .github/dependabot.yml 37-42行 / 合っていた
- 要件13 の「S3 に置き、CloudFront から配信する」: Issue の調べた事実の根拠(terraform/modules/cloudfront/main.tf)と .github/workflows/frontend-deploy.yaml の存在 / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 4.2 の9つ目 と 8.2 | Claude が、入れ替えのあとに、画面のコードの1つのファイルに `console.log("x")` を書き足して `lint` を流す | 4.2: console は警告にし、エラーにしないので、`lint` は成功で終わる / 8.2: 9つの決まりのそれぞれに反するコードで `lint` が失敗することを確かめるので、`lint` は失敗しなければならない / 両立しない | 無い(R1-1-3) |
| 8.4 と 7.3(と 6.3 の3つ目) | Claude が react-verification-input を input-otp に替え、TwoFactorForm.tsx 9-11行の中身を取り出す書き方を消す。TwoFactorForm.test.tsx 4-9行は react-verification-input を `{ default: { default: 部品 } }` の形に差し替え、「コード入力部品が包まれた形で届いても、コードを入力する欄を表示すること」を確かめている | 7.3・6.3: 部品と回り道を消すので、このテストの差し替えの相手が無くなり、このテストの場合は確かめる対象を失う / 8.4: 確認の文を消さないので、この場合の確認の文を残さなければならない / 両立しない | 無い(R1-1-4) |
| 9.2 の4つ目 と 11.2 | Claude が oxlint の設定のファイル(たとえば `.oxlintrc.json`)を品質チェックの設定のファイルの一覧に足す | 9.2: 「CLAUDE.md の、品質チェックの設定のファイルの一覧」に足す。この spec は範囲の前提で「CLAUDE.md」をルートの CLAUDE.md の意味で使っている / 11.2: ルートの CLAUDE.md から frontend の道具の名前を消し、一覧は frontend/CLAUDE.md に書く / 両立しない | 無い(R1-1-5) |
| 1.1 の例外 と 1.6 の6つ目 | Claude が 2段階認証の入力欄を input-otp と MUI の書き方で作り直し、枠の大きさが 40px×48px から別の大きさになる | 1.1: 部品を替えたことでたまたま変わる見た目は 1.1 に反しない / 1.6: 枠の大きさと間隔は今と同じに変わらなければならない / 1.1 の例外は「この受入基準に反しない」と 1.1 だけに限っているので、1.6 のとおりにすれば両方を満たす。両立する | 要らない |
| 1.2 と 6.3 の2つ目 | 利用者が経歴書の一覧を開き、GET /resumes に backend が 503 を返す。画面は ky で要求を送る | 1.2: 送る要求の1つずつが同じ宛先・方法・本文・Cookie・CSRF のヘッダなら満たす / 6.3: ky に替える。ky の既定のとおりに送り直すと、同じ要求を3回送ってからメンテナンスの画面に移る。1.2 の決め方は回数を含まないので、どちらのとおりにもなる / 両立する(ただし回数と待つ時間を決めた受入基準が無い。R1-1-1) | 要らない |
| 1.9 と 6.1 の11個目 | Claude が react-dropzone を 15 から 20 に上げ、ファイルを投げ入れたときの受け付け方が変わる | 6.1: 最新の版に上げる / 1.1: 今と同じ結果を返す / 両立しない | 1.9(要件1に従い、替えずに所有者に報告する) |
| 7.5 と 7.1 | 版の上書きを消すと、利用者に見える動きが変わる | 7.1: 要らなくなった上書きを消す / 1.1: 今と同じ結果 / 両立しない | 7.5(要件1に従い、残して理由を一覧に書く) |
| 4.3 と 8.5 | oxlint の ESLint の追加の決まりを動かす仕組みで jest-dom の決まりの1つが動かない | 4.3: 消してよい / 8.5: 4.3 で消してよい決まりは品質の基準を下げてよい例外 / 両立する | 要らない |
| 11.2 と 11.3 | Claude がルートの CLAUDE.md の「CI の Node.js の版を…」の文を書き換える | 11.2: frontend の道具の名前を消す / 11.3: Node.js の名前を残す / 両立しない | 11.3(受入基準2の例外と書いてある) |
| 8.1 と 6.2・7.1・7.3 | Claude が使っていない部品と回り道のコードを消し、テストの割合の分母が変わって割合が下限を割る | 6.2・7.1・7.3: 消す / 8.1: 下限を下げずに所有者に報告して止まる / 両立する(8.1 は消すことを止めず、下限を割ったときの扱いだけを決める) | 要らない |

### 申告

**1. axios と axios-auth-refresh を ky に替える** — 要件6の3の2つ目

- Issue の記載: 部品を「将来性も考えて最適なもの」に入れ替える。どの部品に替えるかは要件で決め、要件の承認で承認する。axios を替えるとは書いていない
- 決めたこと: axios と axios-auth-refresh を消し、ky と自前のトークンの取り直しにする
- 他にありえた選択肢: axios を残し、axios-auth-refresh だけを自前の割り込みに替える(テストの読み込み方の回り道は消せる)。fetch を直に使う小さな包みを自前で書く
- 外れていた場合: 要求を送るすべての画面と、65個のテストのファイル(`vi.mock("@/lib")` で axios の形の部品を差し替えている)を書き直すことになる。ky の既定(送り直しと時間切れ)が今と違うため、利用者に見える動きが変わるおそれがある(R1-1-1)

**2. lint を oxlint、書式を oxfmt にし、動かない決まりを消してよいとする** — 要件4の1、4の3

- Issue の記載: 所有者は Biome に替わるのではないかと考えているが、Biome を使うとは決めていない。保守性と速度の両方を見る
- 決めたこと: oxlint と oxfmt にする。テストの書き方、テストの確かめる書き方、TanStack Query の決まりは、試しの段階の仕組みで動かし、動かないものは消してよい
- 他にありえた選択肢: ESLint 10 にして、対応していない追加の決まりだけを外す。Biome にして、配置の決まりは別の検査(たとえば依存の向きを調べる道具)で守る
- 外れていた場合: 試しの段階の仕組みが壊れたり止まったりしたとき、3つの集まりの決まりがまとめて効かなくなる。lint の設定とテストの書き直しをやり直すことになる

**3. 配信の形を変えるべきだと分かっても、変えずに止まって所有者に尋ねる** — 要件13の2

- Issue の記載: 配信の形は積極的には変えない。AWS の料金が増えないときに限り、3つの場合のどれかに当たれば変える
- 決めたこと: 3つの場合のどれかに当たっても、Claude は変えずに止まり、料金の見込みを添えて報告し、所有者が決めるまで変えない
- 他にありえた選択肢: Issue のとおり、料金が増えないと見込めたら Claude が変える
- 外れていた場合: 所有者が任せたつもりの判断で作業が止まり、往復が1回増える。危ない方向の外れではない

**4. 型のチェックに TypeScript 7 を使う** — 要件3の3

- Issue の記載: 型のチェックが遅いことを困りごとに挙げている。版は書いていない
- 決めたこと: TypeScript 7(Go で書き直した版)を使う
- 他にありえた選択肢: TypeScript 6 にとどめる。型のチェックだけ 7 にし、TypeScript の内部の API を使う道具(knip や、ESLint の追加の決まりを動かす仕組みの型の情報)には 5 か 6 を並べて残す
- 外れていた場合: TypeScript の内部の API に頼る道具が 7 で動かないと、道具の選び直しか、版を2つ入れる回り道が要る。design で道具ごとに確かめる必要がある

**5. Node.js を 26 に上げ、pnpm は 11 に留める** — 要件2

- Issue の記載: 動かす環境の版は書いていない。調べた事実に Node.js 26 が Active LTS であることがある
- 決めたこと: Node.js 26。pnpm は 12 に上げず 11 の最新にする。pnpm の版は package.json の1か所に書く
- 他にありえた選択肢: Node.js 24 に留める(2028-04-30 まで支援)。pnpm 12 に上げ、Dependabot の取り違えは別の手当てをする
- 外れていた場合: Node.js 26 で Corepack が配られないと、開発者のコンテナでの pnpm の入れ方を作り直す(research.md に未決と記録あり)

**6. 2段階認証の入力欄を input-otp に替え、見た目を MUI で作り直す** — 要件6の3の3つ目

- Issue の記載: 部品の名前は書いていない
- 決めたこと: input-otp に替え、6つの枠を MUI の書き方で作る
- 他にありえた選択肢: MUI の入力欄6つで自前に作る。react-verification-input を残し、読み込みの回り道だけを残す
- 外れていた場合: 入力欄の動き(要件1の6)を作り直すことになる

**7. 動きが今と同じかを、単体のテスト・E2E・19の画面の写真で確かめる** — 要件1の8

- Issue の記載: 利用者が今できる操作がすべて同じ結果になること。確かめ方は書いていない
- 決めたこと: 3つの方法で確かめ、見た目が変わった画面は写真を並べて所有者に示す
- 他にありえた選択肢: 画面が backend に送る要求を通信の水準で入れ替えの前とあとに記録して比べる
- 外れていた場合: 要求の中身の違いを見落とす(R1-1-2)

**8. React Compiler と Vite+ を入れない。テストの道具と MUI・Emotion は替えない** — 要件3の5、要件5、要件6の1

- Issue の記載: すべてを最適なものに入れ替える。個々の名前は書いていない
- 決めたこと: 入れない、替えない
- 他にありえた選択肢: React Compiler を入れる。Vitest のブラウザで動かす形にする。MUI の次の版にする
- 外れていた場合: 次の入れ替えで、同じ範囲の書き直しがもう一度起きる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R1-1-1 | 高 | requirements.md 要件1の2、1の4、6の3の2つ目 | 要件1の2は「同じ要求」を宛先・方法・本文・Cookie・CSRF のヘッダで決めているが、1つの操作で送る要求の回数と、答えを待つ時間を決めていない。今の画面は、axios の既定どおり時間切れが無く(frontend/src/lib/baseApiClient.ts 7-10行に timeout が無い)、送り直しもしない(TanStack Query も frontend/src/lib/queryConfig.ts 9行で retry: false)。替える先の ky は、既定で、GET などを 500・502・503・504 などのときに2回まで送り直し、10秒で時間切れにする。ky の既定のまま作っても、要件1の2と1の4の受入基準のどれにも反しないので、誰も気づかないまま、503 のときに同じ要求を3回送ってからメンテナンスの画面に移る動きや、10秒を超える PDF の書き出しがサーバーのエラーの画面に移る動きになる | 要件1の2に「1つの操作で送る要求の回数は今と同じにする(画面は自分から送り直さない。送り直すのは要件1の3のトークンを取り直したあとだけ)」を足す。要件1の4に「画面は、答えを待つ時間に上限を設けない(今と同じ)」か、上限を設けるならその値と、超えたときの動きを足す |
| R1-1-2 | 中 | requirements.md 要件1の8 | 要件1の8の3つの方法では、要件1の2(backend に今と同じ要求を送る)を確かめられない。今の単体のテストは、65個のファイルで `vi.mock("@/lib")` により axios の形の部品を差し替え、`protectedApiClient.get` が axios の引数(`responseType: "blob"` など)で呼ばれたことを確かめている(例: frontend/src/features/resume/hooks/__tests__/useBackupResume.test.ts 15-17行、55-58行)。ky に替えると、これらのテストは ky の呼び方に書き直すので、書き直したテストは「新しい書き方で呼んだこと」しか確かめず、入れ替えの前と同じ要求が通信に出ることは確かめない。E2E は steering(tech.md 60行)で backend 無しの範囲に限られ、今は2つしかない。写真の比較は要求を見ない。tasks で要件1の2のテストを書けず、requirements に戻ることになる | 要件1の8に4つ目の方法を足す。たとえば「画面が backend に送る要求を、通信の水準(宛先、方法、Content-Type、本文、Cookie を送るか、X-XSRF-TOKEN)で記録する仕組みを使い、API を呼ぶ操作ごとに、入れ替えの前とあとの記録が同じであることを確かめる」。記録の仕組みの選び方は design に任せると書く |
| R1-1-3 | 中 | requirements.md 要件4の2の9つ目、要件8の2 | 要件4の2は console と debugger を警告にし、エラーにしないと決めている。要件8の2は、9つの決まりのそれぞれについて、反するコードを書くと lint が失敗することを確かめると決めている。今の `lint`(eslint ./src)は警告では失敗しないので、console と debugger では、どちらかのとおりにしかならない(上の表の1行目) | 要件8の2に「console と debugger の決まりは、lint が失敗することではなく、警告を出し、失敗しないことを確かめる」を足す |
| R1-1-4 | 中 | requirements.md 要件8の4、要件7の3、要件6の3 | 要件8の4は、確認の文を消すことを例外なく禁じている。一方、要件7の3と6の3で消す部品と回り道を確かめるテストが今ある。frontend/src/features/auth/components/__tests__/TwoFactorForm.test.tsx 4-9行と「コード入力部品が包まれた形で届いても、コードを入力する欄を表示すること」の場合は、消す回り道(TwoFactorForm.tsx 9-11行)だけを確かめている。部品を消すとこの場合は確かめる対象を失うが、要件8の4のとおりには消せない。どちらに従うかが書かれていない(上の表の2行目) | 要件8の4に例外を足す。たとえば「この spec で消した部品と回り道だけを確かめていたテストの場合は、消してよい。Claude は、消した場合を design に一覧にし、それぞれ、消した部品か回り道と、その場合が確かめていたことを書く」 |
| R1-1-5 | 中 | requirements.md 要件9の2の4つ目、要件11の2 | 要件9の2は、増えた道具の設定のファイルを「CLAUDE.md の、品質チェックの設定のファイルの一覧」に足すと決めている。この spec は範囲の前提で「CLAUDE.md」をルートの CLAUDE.md の意味で使っており、今その一覧はルートの CLAUDE.md の「自律動作の境界」にある。要件11の2は、ルートの CLAUDE.md から frontend の道具の名前を消し、frontend の一覧を frontend/CLAUDE.md に移すと決めている。新しい設定のファイル(名前に道具の名前が入る)を足す場所が、2つの受入基準で食い違う(上の表の3行目) | 要件9の2の4つ目を「frontend/CLAUDE.md の、品質チェックの設定のファイルの一覧(要件11の2でルートの CLAUDE.md から移す一覧)」に直す |
| R1-1-6 | 中 | requirements.md 要件9の2 | 2つの穴がある。(1) 品質チェックの設定のファイルの一覧は、挙げた4か所のほかに、.github/claude-auto-fix/prompt.md 11-13行にもある(自動の直しの Claude に、変えてはいけないファイルとして渡す一覧)。4か所だけを直すと、自動の直しの Claude は新しい道具の設定のファイルを変えてよいものとして扱う。(2) 足すものを「入れ替えで増えた道具の設定のファイル」、消すものを「入れ替えで無くなった設定のファイルの名前」で決めているため、名前に古い道具の名前が付いていて、新しい道具が読むファイルが抜ける。要件9の1が書くとおり、oxlint と oxfmt は ESLint と Prettier の注釈を受け付ける。同じように、古い道具の名前の除外の一覧のファイル(frontend/.prettierignore など)を新しい道具が読むなら、それは品質チェックの設定のファイルのまま残る。逆に、今は一覧に無い古い名前のファイル(.eslintignore など)を新しい道具が既定で読むなら、一覧に足さないと、承認なしに検査の対象を外せる | (1) 要件9の2の箇条に「自動の直しの Claude に渡す、変えてはいけないファイルの一覧(.github/claude-auto-fix/prompt.md)」を足し、5か所にする。(2) 足すものと消すものの決め方を「入れ替えのあとの道具が読む設定と除外のファイル(名前が古い道具のものでも含める)を一覧にそろえる」に直し、Claude が design で、道具ごとに読むファイルの名前を公式の文書で確かめて一覧にする、と足す |
| R1-1-7 | 中 | requirements.md 要件4の2、4の3、要件8の5 | 今の lint の決まりは、要件4の2の9つと要件4の3の3つの集まりのほかに、ESLint の推奨の決まり(eslint.config.js 24行)、import の推奨(33-35行)、typescript-eslint の推奨(36行)、React の推奨(37行)、改行を LF にそろえる決まり(66行)がある。要件4の3はこれらを「どうするか」を決めておらず、要件8の5はこれらを消すことを例外に入れていないので、oxlint に同じ決まりが無いとき、design は消してよいか決められない(要件8の5のとおりなら消せず、Issue の「今の道具の動きに無理に合わせない」とも合わない)。同じく、要件4の2の4つ目「React のフックの使い方の決まり」は、今の eslint-plugin-react-hooks 7(package.json 75行)の recommended が含む決まりのうち、どこまでを指すか(フックを呼ぶ場所の決まりと依存の配列の決まりの2つだけか、7 の recommended が含むほかの決まりも含むか)が決まっていない。design で確かめて決める | 要件4に受入基準を足す。たとえば「受入基準2の9つと受入基準3の3つの集まりのほかの今の lint の決まり(ESLint、typescript-eslint、React、import の推奨と、改行の決まり)は、oxlint が同じ決まりを持つものを oxlint で調べる。oxlint が持たない決まりは消してよい。Claude は消した決まりを design に一覧にし、受入基準3と同じことを書く」。要件8の5の例外にもこれを足す。要件4の2の4つ目に、対象の決まりの範囲を書く |
| R1-1-8 | 中 | requirements.md 要件11 | 要件11の1と11の2は、道具の名前を書いた文書を2つに分けて決めているが、どちらにも入らない文書と設定が残る。.kiro/steering/structure.md 10行・60行・63行(「ESLintで機械強制」)、REVIEW.md 9行・17行(出荷の前の /code-review が読む。「Prettier … が強制済みの整形観点は報告しない」)、.kiro/settings/templates/specs/design.md 47行・51行(design のひな形。「ESLint の境界のルール」「eslint.config.js」)、docker/frontend/.devcontainer/devcontainer.json 11-56行(ESLint・Prettier・Vitest の拡張と設定)、.github/claude-auto-fix/prompt.md 13行。要件11はこれらをどうするか決めていないので、入れ替えのあとも古い道具の名前が残り、design の生成と /code-review が古い道具を前提に動く。開発者のコンテナでは、動かなくなった ESLint と Prettier の拡張が使われ続ける | 要件11に受入基準を足す。たとえば「受入基準1と2に入らない文書と設定のうち、frontend の道具の名前を書いたもの(.kiro/steering/structure.md、REVIEW.md、.kiro/settings/templates/、開発者のコンテナのエディタの設定、自動の直しの Claude に渡す文)も、入れ替えのあとの道具に合わせて書き換える。Claude は、書き換えたものを design に一覧にする」。道具の名前に依存しない書き方にするか、名前を書いてよいかを、それぞれ決める |
| R1-1-9 | 中 | requirements.md 要件12の3 | 事実の誤り。「開発者のコンテナの Node.js は Dependabot が … 上げる」と書いているが、Dependabot は node の版を上げない。.github/dependabot.yml 119-121行で major を、128-129行で node の minor と patch を除外しており、届くのは同じタグの digest の更新だけである。開発者のコンテナの Node.js の版は、.github/ci-tool-versions.json 13-18行の dev に docker/frontend/Dockerfile があり、CI の道具の版を上げるワークフロー(.github/workflows/ci-tool-version-update.yaml、.github/scripts/ci-tool-version-update.sh 122-135行)が、CI の版と同じメジャー版の中で一緒に上げている。この文のまま design を書くと、Dependabot の設定を直すか、確かめ方を誤る | 要件12の3を「入れ替えのあとも、開発者のコンテナと CI の Node.js の版は、CI の道具の版を上げるワークフローが、同じ版にそろえて上げる。Dependabot は、開発者のコンテナのイメージの digest を上げる」に直す。要件2の1で 24 から 26 に上げたあとも、このワークフローが開発者のコンテナと CI のメジャー版が同じことを求める点が保たれるようにする |
| R1-1-10 | 中 | requirements.md 要件1の7 | 事実の誤り(足りない)。今の画面は、パスワードの再設定の画面(/password/reset/:token)に移ったとき、パスの中のトークンを `:token` の固定の文字列に置き換えてから送る(frontend/src/utils/analyticsUtils.ts 10-15行、23行。テストは frontend/src/utils/__tests__/analyticsUtils.test.ts 5-21行)。受入基準は「移った先のパスを送る」と書き、この置き換えを書いていないので、受入基準のとおりに作ると、再設定のトークンを Google Analytics に送ることになる | 要件1の7に「パスワードの再設定の画面のパスは、トークンを `:token` に置き換えて送る」を足す |
| R1-1-11 | 中 | requirements.md 要件7 | Issue の「やりたいこと」の3つ目は、アプリのコードを「新しい部品にとって最適で標準的な書き方に書き換える。そのために直す量が増えてもよい」である。要件7の受入基準のうち、書き方について決めているのは受入基準4(使うのをやめるよう示されている書き方を使わない)だけで、「標準的な書き方」が何を指し、どの書き方を書き換えるかが決まっていない。このままでは、使うのをやめるよう示されていない古い書き方(Issue の困りごとの「AI が書き慣れていない古い書き方」)は書き換えなくても受入基準を満たし、要望の一部が実装されない | 要件7に受入基準を足す。たとえば「Claude は、残す部品と替えた部品と道具のそれぞれについて、公式の文書が勧める書き方のうち今の画面のコードと違うものを design に一覧にし、画面のコードをその書き方に書き換える。書き換えないものは、理由を一覧に書く」 |
| R1-1-12 | 低 | requirements.md 要件6の1 | 残す部品の一覧に @mui/icons-material(package.json 27行、画面のコードの多くのファイルが読み込む)の名前が無い。「MUI」に含めて読めるが、「部品を1つずつ見て」決めた一覧として名前が抜けている | 要件6の1の1つ目に「MUI の絵の記号の集まり」を足す |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 1回目 / 高1 中10 低1

## サイクル1 往復2(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 要件1の2(4つの箇条に分けた)と要件1の3・1の4: 1の2に、送り直さないこと(トークンの取り直しを除く)と待つ時間に上限を設けないことが足され、1の3の取り直しと1の4の「答えが返らない」ときの動きと同じ場面に当たるため
- requirements.md 要件1の7: パスワードの再設定のパスの置き換えが足されたため、今の動き(analyticsUtils.ts、useGoogleAnalytics.tsx)と照らした
- requirements.md 要件1の8: 4つ目の方法(通信の記録)が足され、1つ目の方法が要件8の4を指すため、要件8の4の例外と組にした。steering の tech.md 60行(E2E は backend 無し)とも照らした
- requirements.md 要件1の9、要件7の6: 要件6・7との優先の決まりの書き方が変わったため、要件7の5(新しい受入基準)と要件1の組を見た
- requirements.md 要件4の2の4つ目、要件4の4、要件8の2、要件8の5: フックの決まりの範囲が限られ、ほかの推奨の決まりを消してよいとし、console と debugger の例外が足されたため、9つの決まりのそれぞれの今の重さ(エラーか警告か)を eslint.config.js で確かめた
- requirements.md 要件8の4、要件7の3、要件6の3: テストの場合を消してよい例外が足されたため
- requirements.md 要件9の2、要件11の2、要件11の5、要件11の6: 一覧の場所と5か所目が足され、文書の分け方が足されたため、リポジトリの中で道具の名前を書いたファイルを検索し直した
- requirements.md 要件12の3、要件2の1、範囲の前提の4つ目: Node.js の版を上げる仕組みの文が直されたため、ci-tool-version-update.sh と dependabot.yml と check-dependency-additions.sh で確かめた
- requirements.md 要件2の2・2の3、要件3の3・3の5、要件5の1、要件6の前書き・6の3・6の4、要件8の前書き・8の3、要件9の前書き、要件10の4: 書き方の点検の直しで、中身は変わっていない。今あるものについての文(3の3の組み立ての前の型のチェック、6の3の回り道、6の4の tech.md の決まり)だけを実ファイルで確かめた

### 実ファイルで確かめた文

- 範囲の前提の4つ目「dependency-gate は、開発環境の Node.js の版を変える PR と pnpm-workspace.yaml を変える PR を見つける」: .github/scripts/check-dependency-additions.sh 7-18行 / 合っていた
- 要件1の2の3つ目・4つ目「今の画面は送り直さず、待つ時間に上限が無い」: frontend/src/lib/baseApiClient.ts 7-10行(timeout が無い)、frontend/src/lib/queryConfig.ts 8-9行、frontend/src を `retry|timeout` で検索(retry はすべて false) / 合っていた
- 要件1の2の3つ目・4つ目「ky は既定で2回まで送り直し、10秒で待つのをやめる」: .kiro/specs/frontend-modernization/research.md 59行(ky の説明書の記録) / 合っていた(ky の説明書そのものは、Bash の制約で開いていない)
- 要件1の4の2つ目「答えが返らないときはサーバーのエラーの画面」: frontend/src/lib/axiosInterceptors.ts 28-32行(答えの無いまま終わった要求のとき) / 合っていた
- 要件1の7「パスワードの再設定の画面ではトークンを `:token` に置き換えたパス `/password/reset/:token` を送る」: frontend/src/utils/analyticsUtils.ts 10-15行、frontend/src/config/paths.ts 10行、frontend/src/hooks/useGoogleAnalytics.tsx 14-20行 / 合っていた
- 要件2の2「pnpm の版を packageManager に書く」: frontend/package.json 5行 / 合っていた
- 要件3の3「組み立ての前に流す型のチェック」: frontend/package.json 9行(`tsc -b && vite build`) / 合っていた
- 要件4の2の4つ目「今の lint は、フックを呼んでよい場所の決まりと、依存の配列の決まりに反するコードを見つける」と、要件8の2「9つのうち console と debugger のほかは、反するコードで lint が失敗する」: frontend/eslint.config.js 38行(`plugin:react-hooks/recommended`)、63-110行(react-hooks の決まりの重さを上書きしていない)、frontend/package.json 10行(`eslint ./src`。警告では失敗しない) / 食い違っていた(R1-2-1)。依存の配列の決まり `react-hooks/exhaustive-deps` は、eslint-plugin-react-hooks の推奨の集まりで警告である。部品のファイルは、作業フォルダに frontend/node_modules が無く開けなかったので、この重さは部品の公開している推奨の設定の知識による
- 要件4の2のほかの8つの決まりの重さ: frontend/eslint.config.js 82行、92-93行、95-100行、109行、136行、144-391行(どれも error。jsx-a11y は 39行の推奨の集まり) / 合っていた
- 要件4の4「ほかの今の lint の決まりは、ESLint、typescript-eslint、React、読み込み、React のフックの推奨の集まりと、改行を LF にそろえる決まり」: frontend/eslint.config.js 24行、32-44行、66行 / 合っていた(43行の prettier は決まりを止める設定で、決まりを足さない)
- 要件6の3の3つ目「今の画面のコードには、部品の中身を取り出す回り道がある」: frontend/src/features/auth/components/TwoFactorForm.tsx 5-11行 / 合っていた
- 要件6の4「入力の欄の値をその欄を描く画面のコードの中で持つのが tech.md の決まり」: .kiro/steering/tech.md 46-48行 / 合っていた
- 要件9の2「5か所」: .github/CODEOWNERS 33-44行、.github/scripts/check-escape-hatches.sh 203-218行、.claude/settings.json 76-77行、CLAUDE.md 41行、.github/claude-auto-fix/prompt.md 11-13行。リポジトリ全体を `prettierrc|eslint\.config|vitest\.workspace` で検索し、ほかの一覧は .github/scripts/tests/test-check-escape-hatches.sh(escape-hatch のテスト)と .claude/skills/verify-frontend/SKILL.md 47行(スキル。要件11の2の対象)だけだった / 合っていた
- 要件11の5「REVIEW.md は出荷の前の /code-review が読む」: README.md 312行、REVIEW.md 9行・17行 / 合っていた
- 要件11の5「structure.md、spec のひな形、開発者のコンテナのエディタの設定」: .kiro/steering/structure.md 10行・60行・63行、.kiro/settings/templates/specs/design.md 47行・51行、.kiro/settings/templates/steering/tech.md 23行、docker/frontend/.devcontainer/devcontainer.json 11-14行・31-39行・56行 / 合っていた
- 要件11の6 の分け方に入らないファイル: frontend と spec を除いてリポジトリ全体を道具の名前で検索した。.kiro/settings/rules/owner-writing.md 658行と owner-writing-examples.md 312行・1209-1218行(手本の文の中の ESLint と Stryker)、.github/workflows/ci.yaml 204行(段の名前 `Run ESLint`)、.github/scripts/check-escape-hatches.sh ほか要件9で直すファイルが、受入基準1・2・5のどれにも当たらない(R1-2-2)
- 要件12の3「CI の道具の版を上げるワークフローが、開発者のコンテナと CI の Node.js を同じ版にそろえて上げる。Dependabot は版を上げず、同じ版のイメージの中身の更新だけを届ける」: .github/ci-tool-versions.json 4-19行、.github/scripts/ci-tool-version-update.sh 122-137行・362-368行、.github/dependabot.yml 101-131行(119-121行で major、128-129行で node の minor と patch を除外) / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 4.2 の4つ目 と 8.2 | Claude が、入れ替えのあとに、画面のコードの `useEffect(() => { setX(value); }, [])` のように、依存の配列に `value` を書かないコードを足して `lint` を流す | 4.2: 今の lint と同じく見つける。今の lint は、この決まりを警告で見つけ、`lint` は成功で終わる / 8.2: console と debugger のほかの決まりは、反するコードで `lint` が失敗することを確かめるので、`lint` は失敗しなければならない / 両立しない | 無い(R1-2-1) |
| 1.2 の3つ目 と 1.3 | ログインしている利用者が経歴書の一覧を開き、GET /resumes に backend が 401 を返し、トークンの取り直しが通る | 1.2: 失敗した要求を自分から送り直さない。ただし受入基準3のとおりに取り直したときは除く / 1.3: 元の要求を送り直す / 両立する | 要らない |
| 1.2 の4つ目 と 1.4 の2つ目 | 利用者が PDF を書き出し、backend が40秒かけて答える。または、利用者の回線が切れて要求が答えの無いまま終わる | 1.2: 待つ時間に上限を設けないので、40秒待って答えを受け取る / 1.4: 要求が答えの無いまま終わったときだけサーバーのエラーの画面に移る(今の axiosInterceptors.ts 28-32行と同じ) / 両立する | 要らない |
| 1.2 の3つ目 と 7.5 | Claude が TanStack Query の公式の文書の勧める書き方にそろえるとして、frontend/src/lib/queryConfig.ts 9行の `retry: false` を消し、既定(失敗したクエリを3回まで送り直す)にする | 1.2: 送り直さない / 7.5: 公式の文書の勧める書き方に書き換える / 両立しない | 7.6(要件1に従う) |
| 1.2 の2つ目 と 7.5 | Claude が、経歴書を消したあとの `refetchQueries` を、公式の文書の勧める `invalidateQueries` に書き換え、画面に出ていないクエリも取り直すようになる | 1.2: 1つの操作で送る要求の回数を今と同じにする / 7.5: 書き換える / 両立しない | 7.6(要件1に従う) |
| 7.5 と 3.5 | React の公式の文書が React Compiler を勧めている | 7.5: 勧める書き方を一覧にし、書き換えないものは理由を書く / 3.5: React Compiler を入れない / 7.5 が書き換えないことを理由付きで許すので、3.5 を理由に書き換えなければ両方を満たす。両立する | 要らない |
| 8.4 の例外 と 1.8 の1つ目 | Claude が react-verification-input を input-otp に替え、TwoFactorForm.test.tsx の「コード入力部品が包まれた形で届いても…」の場合を消す | 8.4: 消す部品と回り道だけを確かめていた場合は消してよい / 1.8: 単体のテストの中身を、要件8の受入基準4のとおりに減らさない。8.4 の例外も含めて指している / 両立する | 要らない |
| 4.4 と 8.5 | oxlint が eslint-plugin-react-hooks 7 の推奨の集まりの、描き直しの純粋さを調べる決まりを持たず、Claude がその決まりを消す | 4.4: 消してよい / 8.5: 4.4 で消してよい決まりは例外 / 両立する | 要らない |
| 9.2 の4つ目 と 11.2 | Claude が oxlint の設定のファイルを品質チェックの設定のファイルの一覧に足す | 9.2: frontend/CLAUDE.md の一覧に足す / 11.2: 一覧を frontend/CLAUDE.md に移し、ルートの CLAUDE.md から道具の名前を消す / 両立する | 要らない |
| 11.5 の4つ目 と 9.2 の5つ目 | Claude が .github/claude-auto-fix/prompt.md 13行の一覧を書き換える | 11.5: 9.2 のとおりに書き換える / 9.2: 一覧のファイルを足し、読まれなくなったファイルを消す / 両立する | 要らない |
| 12.3 と 2.1 | 週1回のワークフローが Node.js 26 の新しい版を見つける | 12.3: 開発者のコンテナと CI を同じ版にそろえて上げる / 2.1: 同じ版で、公開から72時間が経った版 / 両立する | 要らない |

### 申告

**1. oxlint が持たない推奨の決まりを消してよいとする** — 要件4の4、要件8の5

- Issue の記載: 新しい道具を今の道具の動きに無理に合わせない(決めた方式)。どの決まりを残すかは書いていない
- 決めたこと: ESLint、typescript-eslint、React、読み込み、React のフックの推奨の集まりと改行の決まりのうち、oxlint が持たないものは消してよい。受入基準3と違い、ESLint の追加の決まりを動かす仕組みで動かすことを試さない
- 他にありえた選択肢: 受入基準3と同じく、ESLint の追加の決まりを動かす仕組みで動かし、動かないものだけを消す。消す前に所有者に一覧を示して決めてもらう
- 外れていた場合: eslint-plugin-react-hooks 7 の推奨の集まりにある、描き直しの純粋さや state の書き換え方を調べる決まりのように、oxlint が持たない決まりがまとめて効かなくなる。消したことは design の一覧に出るが、所有者が design を読むときに気づかなければ、見つけられなくなる書き方が増える

**2. 通信の水準の記録で、入れ替えの前とあとの要求を比べる** — 要件1の8の4つ目

- Issue の記載: 利用者が今できる操作のすべてが今と同じ結果になる。確かめ方は書いていない
- 決めたこと: API を呼ぶ操作ごとに、ブラウザが送り出した要求を、入れ替えの前とあとに記録して比べる。記録の仕組みは design で決める
- 他にありえた選択肢: backend の要求の記録で比べる。要求の部品を差し替えないテスト(通信を横取りする仕組み)だけを足す
- 外れていた場合: 入れ替えの前の記録は、入れ替えの前のコードで取るしかないので、記録の仕組みを入れ替えより先に作ることになる。tech.md 60行のとおり E2E は backend 無しなので、操作ごとの答えの用意も要り、作業が増える

**3. 道具の名前を書いたほかの文書の分け方** — 要件11の5

- Issue の記載: frontend/CLAUDE.md、tech.md、README、doc/ の設計図には名前を書いてよい。ルートの CLAUDE.md、スキル、doc/開発フロー/ は名前に依存しない書き方にする。ほかの文書は書いていない
- 決めたこと: structure.md は名前を書いてよい。REVIEW.md と spec のひな形は名前に依存しない書き方にする
- 他にありえた選択肢: structure.md も名前に依存しない書き方にする(steering は毎回読み込まれる)。REVIEW.md は名前を書いてよいとする
- 外れていた場合: 次に道具を替えるときに、structure.md の書き換えがもう一度起きる。影響は文書の書き換えに限られる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R1-2-1 | 中 | requirements.md 要件4の2の4つ目、要件8の2 | 要件4の2の4つ目は、フックの依存の配列に使う値を漏れなく書く決まりを、今の lint と同じく見つけると決めた。今の lint は、この決まり(`react-hooks/exhaustive-deps`)を、frontend/eslint.config.js 38行の `plugin:react-hooks/recommended` の推奨の重さのまま警告で見つける(63-110行に上書きが無い)。`lint` は `eslint ./src`(package.json 10行)で、警告では失敗しない。要件8の2は、console と debugger のほかの決まりについて、反するコードで lint が失敗することを確かめると決めたので、この決まりでは、どちらかのとおりにしかならない。Claude がこの決まりをエラーに上げると、今のコードにある警告がエラーになり、直すために effect の依存を変えると、利用者に見える動き(要件1)が変わるおそれがある。どちらにするかが書かれていない(上の表の1行目)。なお、推奨の重さが警告であることは、作業フォルダに部品のファイルが無く開けなかったため、部品の公開している推奨の設定の知識によっている。直す前に、開発者のコンテナの node_modules/eslint-plugin-react-hooks の推奨の設定で確かめてほしい | 要件4の2の4つ目か要件8の2に、依存の配列の決まりの重さを書く。たとえば、要件8の2の例外に「フックの依存の配列の決まりも、今と同じく警告にし、lint が警告を出して成功で終わることを確かめる」を足し、要件4の2の9つ目と同じく「今と同じく警告にし、エラーにしない」を4つ目に書く。エラーに上げるなら、今のコードの警告を直すときに要件1に従うことを書く |
| R1-2-2 | 低 | requirements.md 要件11の6 | 要件11の6は、道具の名前を書いた書き換えるファイルの全部を、受入基準1・2・5のどれに当たるかと一緒に一覧にすると決めているが、どれにも当たらないファイルがある。要件9で直すファイル(.github/scripts/check-escape-hatches.sh、.github/CODEOWNERS、.claude/settings.json)、CI の段の名前(.github/workflows/ci.yaml 204行 `Run ESLint`)、所有者に送る文の決まりの手本(.kiro/settings/rules/owner-writing.md 658行、owner-writing-examples.md 312行)。design は、要件9に当たると書くか、書き換えないと書けば進められるので、実装には影響しない | 要件11の6の分け方に「要件9で直すもの」と「書き換えないもの(過去の文を引いた手本など。理由を書く)」を足す |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 2回目 / 高0 中1 低1

## サイクル1 往復3(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 要件4の2の4つ目と要件8の2: フックの決まりの重さ(呼んでよい場所はエラー、依存の配列は警告)が足され、8の2の例外が3つになったため、2つを組にし、今の設定と部品の推奨の重さで確かめた。要件4の4(フックの推奨の集まりのほかの決まり)と要件8の5(例外)も、同じ決まりを扱うので読んだ
- requirements.md 範囲の「この spec で決めること」の1つ目、要件2と要件3の見出し: 書き方の直しで、要件2の受入基準1・2と要件3の受入基準1から4の中身と合うかを見た
- requirements.md 要件6の3の2つ目と要件7の3: 回り道の呼び名が「はじめに」の4種類の回り道の名前にそろえられたため、「はじめに」の定義と vite.config.ts で確かめた
- requirements.md 要件5の1の1つ目: 割合を測るものを「追加の道具」と言い直したため、package.json で確かめた
- requirements.md 要件11の5の前書きと4つ目、要件11の6: 4つ目が書き直されたため、要件9の受入基準2の5つ目と組にした。11の6は分け方の名前を書き足しただけで、R1-2-2(記録のみ)の中身は変わっていない
- requirements.md 要件8の4、要件13の2: 言葉の書き足し(「テストが通ったコードの」「Claude は、報告に」)だけで、中身は変わっていない。影響を受けるほかの箇所は無いと判断した

### 実ファイルで確かめた文

- 要件4の2の4つ目「今と同じく、フックを呼んでよい場所の決まりはエラーにし、依存の配列の決まりは警告にする」: frontend/eslint.config.js 38行(`plugin:react-hooks/recommended`)、63-110行(react-hooks の決まりの重さの上書きが無い)、frontend/package.json 75行と frontend/pnpm-lock.yaml 2238行(eslint-plugin-react-hooks 7.1.1)、.kiro/specs/frontend-modernization/research.md 60行(7.1.1 の配布ファイルの推奨の集まりの重さの記録) / 合っていた(部品の配布ファイルそのものは、Bash の制約で開いていない)
- 要件8の2「フックの依存の配列の決まりと、console と debugger の決まりは警告」: frontend/eslint.config.js 92-93行(console と debugger は warn)、frontend/package.json 10行(`eslint ./src`。警告では失敗しない) / 合っていた
- 要件6の3の2つ目「axios-auth-refresh のために、テストのときの読み込み方の設定を置いている」: frontend/vite.config.ts 82-86行(`server.deps.external: ["axios-auth-refresh"]`) / 合っていた
- 要件3の見出し「画面の土台と組み立ての道具は今のもの」: frontend/package.json 37行(react 19)、44行(react-router 8)、84行(typescript 5.9)、85行(vite 8)、65行(@vitejs/plugin-react) / 合っていた
- 要件5の1の1つ目「テストが通ったコードの割合を測る Vitest の追加の道具」: frontend/package.json 66行(@vitest/coverage-v8) / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 4.2 の4つ目 と 8.2 | Claude が、入れ替えのあとに、`useEffect(() => { setX(value); }, [])` のように依存の配列に `value` を書かないコードを足して `lint` を流す | 4.2: 依存の配列の決まりは警告にするので、`lint` は警告を出して成功で終わる / 8.2: この決まりは例外の3つに入り、警告を出して成功で終わることを確かめる / 両立する | 要らない |
| 4.2 の4つ目 と 8.2 | Claude が、入れ替えのあとに、if の中で `useState` を呼ぶコードを足して `lint` を流す | 4.2: フックを呼んでよい場所の決まりはエラーにするので、`lint` は失敗する / 8.2: 例外に入らないので、`lint` が失敗することを確かめる / 両立する | 要らない |
| 11.5 の4つ目 と 9.2 の5つ目 | oxfmt が `.prettierignore` を読むと design で確かめ、Claude が .github/claude-auto-fix/prompt.md の一覧を書き換える | 11.5: 9.2 のとおり、入れ替えのあとの道具が読む設定のファイルの名前を足す / 9.2: 一覧のファイル(除外を書いたファイルを含む)を品質チェックの設定のファイルとして5か所目に足す / 11.5 が 9.2 のとおりと指しているので、両立する | 要らない |

### 申告

**1. フックの依存の配列の決まりを、今と同じく警告のままにする** — 要件4の2の4つ目、要件8の2

- Issue の記載: 新しい道具を今の道具の動きに無理に合わせない(決めた方式)。決まりの重さは書いていない
- 決めたこと: 依存の配列の決まりは警告のままにし、`lint` は警告では失敗しないことを確かめる
- 他にありえた選択肢: エラーに上げ、今のコードの警告を、要件1に従って利用者に見える動きを変えない範囲で直す
- 外れていた場合: 依存の配列の書き漏れは、警告として出るだけで CI を止めない。今と同じなので、品質は今より下がらない

### 指摘

指摘は無い。

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 3回で収束 / 未解決: 0件

## サイクル2 往復1(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 要件6の全体(前書き、受入基準1・3・5): 部品を消して自前で作る形に書き直されたため、消す部品ごとに、今の画面がその部品から得ている動きを実ファイルで確かめ、要件1の受入基準1・6・7・8・9と組にした
- requirements.md 要件1の前書き、受入基準1の例外、受入基準2の3つ目・4つ目、受入基準9: 自前で作る形に合わせて書き直されたため、要件6の受入基準3と組にした
- requirements.md 要件1の受入基準8: 要件6の受入基準3で自前で作る欄(ファイルを投げ入れる欄、色を選ぶ欄、2段階認証の入力欄)が今の動きを保つことを、4つの方法で確かめられるかを、今のテストと E2E で確かめた
- requirements.md 要件7の受入基準5、要件8の受入基準4: 「替えた部品」「替える部品」が消えたため、要件6の受入基準3の消す部品と、消してよいテストの場合の組を見た
- `.kiro/steering/tech.md`、`frontend/CLAUDE.md`、`.kiro/steering/structure.md`、README、`.kiro/settings/templates/specs/design.md`、`.claude/skills/spec-review/rules/design.md`: 要件6の受入基準3で Zustand と axios を消すため、この2つを決まりとして書いた文書を、部品の名前で検索した(観点7。要件11の書き換えの範囲に入るかも見た)
- requirements.md はじめに、要件2の受入基準4、要件3の受入基準1・2・4、要件4の受入基準1・3・4、要件5の受入基準1、要件8の受入基準1、要件9の受入基準3・4、要件11の受入基準5の4つ目、要件13の前書き: 主語を書き足したか、文を分けたか、指す先を言い直した書き方の直しで、中身は変わっていない。はじめにから消した「所有者は、この要件を承認するときに、替える先を承認する」は、範囲の「この spec が前提にしていること」の1つ目に残っている。影響を受けるほかの箇所は無いと判断した

### 実ファイルで確かめた文

- 要件6の1の1つ目「今の画面は、ボタン、入力欄、表、画面の枠のほとんどを MUI で作っている」: frontend/src の *.tsx を `<table|Table|DataGrid` で検索して0件 / 食い違っていた(R2-1-2)。表は画面に無い
- 要件6の1の1つ目「MUI の絵の記号の集まり」: frontend/package.json 27行(@mui/icons-material)、frontend/src/features/resume/components/backup/RestoreSection.tsx 114行(InsertDriveFileIcon) / 合っていた
- 要件6の1の3つ目「MUI X の日付の部品は、日付を扱う部品を1つ組み合わせて使う。dayjs はその1つ」: frontend/src/providers/AppProvider.tsx 9-10行、49行(LocalizationProvider に AdapterDayjs) / 合っていた
- 要件6の1の4つ目「開発用の画面は、開発者が動かしたときだけ出る」: frontend/src/providers/AppProvider.tsx 12行、55行(ReactQueryDevtools を `initialIsOpen={false}` で常に置いている) / 合っていた(本番の組み立てで出ないことは部品の中の動きで、作業フォルダに frontend/node_modules が無く開けなかった)
- 要件6の2「dnd-kit と mui-file-input は画面のコードがどこからも読み込んでいない」: frontend/src を部品の名前で検索して0件 / 合っていた
- 要件6の3の6つ目「react-error-boundary でエラーを受け止めている」: frontend/src/providers/AppProvider.tsx 16行、50行、frontend/src/components/errors/ErrorFallback.tsx 8行(やり直しの関数を使っていない) / 合っていた
- 要件6の3の5つ目「色の濃さと明るさを選ぶ四角と、色合いを選ぶ帯で色を選ぶ」: frontend/src/features/resume/components/export/ResumePdfPreviewModal.tsx 30行、271行(HexColorPicker) / 合っていた
- 要件6の3の6つ目「react-ga4 で Google Analytics に送る」: frontend/src/providers/AppProvider.tsx 28-35行(測定の ID があるときだけ初期化し、`send_page_view: false` と、トークンを置き換えた `page_location` を渡す)、frontend/src/hooks/useGoogleAnalytics.tsx 4行 / 合っていた
- 要件6の3の7つ目「react-icons から GitHub と Google の2つの記号だけを使っている」: frontend/src/features/auth/components/LoginForm.tsx 7-8行、frontend/src/features/user/components/AuthProviderField.tsx 4-5行(FaGithub と FcGoogle だけ) / 合っていた
- 要件6の3の8つ目「入力が止まるまで待つ use-debounce」: frontend/src/features/resume/components/resume-list/ResumeListContainer.tsx 23行、frontend/src/features/resume/hooks/useAutoSave.ts 86行・169行、useResumePdfPreview.ts 173行・210行・222行・264行(待つのを取りやめる `cancel` も使う) / 合っていた
- 要件6の3の9つ目「ファイルを投げ入れて選ぶ react-dropzone」: frontend/src/features/resume/components/backup/RestoreSection.tsx 36-42行(JSON だけを受け、1つだけを受ける)、89行・110行(`getRootProps` と `getInputProps`。欄を押すか、欄で Enter かスペースを押すと、ファイルを選ぶ画面が開く)、96行(`cursor: "pointer"`)、frontend/src/features/resume/components/backup/__tests__/RestoreSection.test.tsx 39行(画面の文「ファイルをドラッグ＆ドロップ または クリックして選択」) / 合っていた(ただし欄は投げ入れるほか、押して選ぶこともできる。R2-1-1)
- 要件6の3の10個目「ブラウザに今保存している、画面の色の設定とログインの状態」: frontend/src/stores/themeStore.ts 20-23行(`theme-storage`)、frontend/src/stores/userAuthStore.ts 35-38行(`auth-storage`)。ほかのストア(errorMessageStore.ts、leaveGuardStore.ts、notificationStore.ts、resumeStore.ts)は保存していない / 合っていた
- 要件6の3の3つ目「react-verification-input の入力欄」: frontend/src/features/auth/components/TwoFactorForm.tsx 40-59行(部品は1つの入力欄で6桁を受け、`autoComplete: "one-time-code"` を付ける)、frontend/src/features/auth/components/__tests__/TwoFactorForm.test.tsx 19-27行(1文字を打つ場合だけ) / 合っていた(R2-1-1 の材料)
- 要件1の8の4つ目「今の単体のテストは、要求を送る部品を差し替えて、部品の呼び方を確かめている」: frontend/src/features/resume/components/backup/__tests__/RestoreSection.test.tsx 3-7行 / 合っていた
- 要件1の8 の4つの方法で、自前で作る欄の動きを確かめられるか: RestoreSection.test.tsx 36-135行(投げ入れる場合だけで、欄を押す場合とキーボードの場合が無い)、frontend/src/features/resume/components/export/__tests__/ResumePdfPreviewModal.test.tsx 250-255行(色合いの帯を矢印のキーで動かす場合だけ)、frontend/e2e の2つのファイル(smoke.spec.ts、email-verification.spec.ts) / R2-1-1
- 要件6の3の10個目と2つ目で消す Zustand と axios を決まりとして書いた文書: .kiro/steering/tech.md 46行(「TanStack Query と Zustand の分離が規約」)・49-50行(axios と axios-auth-refresh、dnd-kit)、frontend/CLAUDE.md 14行・15行・23行・39行、.kiro/steering/structure.md 36行、README.md 176行、.kiro/settings/templates/specs/design.md 48行、.claude/skills/spec-review/rules/design.md 23行 / 要件11が書き換えを決めていない(R2-1-3)

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 6.3 の9つ目 と 1.1 | 利用者が、経歴書のバックアップの画面で、リストアの欄を押して、ファイルを選ぶ画面から backup.json を選ぶ。または、Tab で欄に移って Enter を押す | 6.3: 投げ入れて選ぶ欄を、ブラウザの標準のドラッグとドロップの仕組みで作る。押して選ぶことは書いていない / 1.1: 今と同じく、ファイルを選ぶ画面が開き、選んだファイルが選択中になる / 6.3 は押して選ぶことを禁じていないので、どちらのとおりにもできる。両立する(ただし、押して選べなくなっても、1.8 の4つの方法のどれも気づかない。R2-1-1) | 要らない |
| 6.3 の3つ目 と 1.6 | 利用者が、メールで届いた「123456」を写し、2段階認証の入力欄の1つ目の枠に貼り付ける。または、iPhone で SMS の候補を押す | 6.3: MUI の入力欄を使って自前で作る。6つの入力欄に分けて作ることも許す / 1.6: 6つの箇条に貼り付けは無い。1.1 では、今と同じく6つの枠に1桁ずつ入る / どちらのとおりにもできる。両立する(ただし、6つの入力欄に分けて1つ目の枠に1桁しか入らなくなっても、1.6 にも 1.8 の4つの方法にも反しない。R2-1-1) | 要らない |
| 6.3 の5つ目 と 1.1 | 利用者が、PDF の設定の画面で、色の濃さと明るさを選ぶ四角に Tab で移り、矢印のキーで色を変える | 6.3: 四角と帯で色を選ぶ欄を自前で作る / 1.1: 今と同じく、矢印のキーで色が変わる / 両立する(ただし、四角を矢印のキーで動かすテストは無い。R2-1-1) | 要らない |
| 6.3 の6つ目 と 6.5 | Claude が react-ga4 を消し、Google が配る測定のプログラム(gtag.js)を画面に読み込むコードを書く | 6.3: Google が配る測定の仕組みを画面に読み込む / 6.5: 受入基準1の部品のほかの画面の部品を新しく入れない。gtag.js は、はじめにの「部品」の定義(画面のコードが読み込み、利用者のブラウザで動く外部のライブラリ)に当たり、受入基準1に無い / 今も react-ga4 が gtag.js を読み込んでいるので「新しく」に当たらないと読めば両立するが、そう読むことはどこにも書かれていない。両立しない | 無い(R2-1-4) |
| 6.3 の10個目 と 1.1 | ログインしている利用者が、色の設定を暗い色にしたまま、入れ替えのあとに画面を開き直す | 6.3: `theme-storage` と `auth-storage` を同じ名前と同じ形で読む / 1.1: 今と同じく暗い色で、ログインしたままの画面になる / 両立する | 要らない |
| 6.3 の10個目 と steering(tech.md 46行) | Claude が、入れ替えのあとの画面の中の状態を、React の標準の仕組みで持つ | 6.3: Zustand を消し、React の標準の仕組みで作る / tech.md 46行: クライアントの状態は Zustand に置くのが規約 / 両立しない | 無い(R2-1-3) |
| 1.9 と 6 の前書き | Claude が、色を選ぶ欄を自前で作ると、四角を矢印のキーで動かす作りに手間がかかると分かる | 6 の前書き: 作業が増えることは、部品を残す理由にしない / 1.9: 利用者に見える動きが変わるときは、消さずに報告する / 手間をかけて今と同じに作れば、どちらも満たす。両立する | 要らない |
| 1.2 の3つ目・4つ目 と 6.3 の2つ目 | 利用者が PDF を書き出し、backend が40秒かけて答える。または、backend が 503 を返す | 1.2: 送り直さず、待つ時間に上限を設けない / 6.3: fetch で共通の部品を自前で作り、エラーの答えに応じて画面を動かす / 両立する | 要らない |
| 8.4 の例外 と 1.8 の1つ目 | Claude が react-ga4 を消し、frontend/src/hooks/__tests__/useGoogleAnalytics.test.tsx の、react-ga4 を差し替えて送ったパスを確かめる場合を見直す | 8.4: 消す部品「だけ」を確かめていた場合は消してよい。この場合は 1.7 の送るパスを確かめているので、例外に当たらない / 1.8: 単体のテストで 1.7 を確かめる / 書き直して残せば両方を満たす。両立する | 要らない |

### 申告

**1. 部品をなるべく減らし、自前で作れる部品を消す** — 要件6の前書き、受入基準3、受入基準5

- Issue の記載: なし。Issue は「将来性も考えて最適なものに入れ替える」「保守性と速度の両方を見る」と書き、どれに替えるかを要件に任せている。部品を減らす方針は、Issue の本文に無い(起動の文によれば所有者が会話で決めたが、Issue の「決めた方式」に書かれていない)
- 決めたこと: 11個の部品(file-saver、axios、axios-auth-refresh、react-verification-input、react-error-boundary、react-colorful、react-ga4、react-icons、use-debounce、react-dropzone、Zustand)を消して自前で作る。新しい部品は入れない。作業が増えることは残す理由にしない
- 他にありえた選択肢: 保守されている小さな部品(Zustand、react-dropzone、react-colorful、react-error-boundary、use-debounce)を残し、保守が止まった部品と古い形の部品だけを消す。前のサイクルのとおり ky と input-otp に替える
- 外れていた場合: 自前のコードと、そのテストを持ち続けることになる。部品が持っていたキーボードの操作、読み上げ、貼り付けのような動きが、気づかないうちに落ちるおそれがある(R2-1-1)。Zustand のストアを直に操作するテスト(ストアの `setState` など)も書き直しになる

**2. backend に要求を送る共通の部品を fetch で自前で作る** — 要件6の3の2つ目

- Issue の記載: なし
- 決めたこと: axios と axios-auth-refresh を消し、CSRF のヘッダ、トークンの取り直し、エラーの答えの扱いを1つの自前の部品にまとめる
- 他にありえた選択肢: ky に替える。axios を残し、axios-auth-refresh だけを自前にする
- 外れていた場合: 要求を送るすべての画面と、要求の部品を差し替えるテストを書き直す。取り直しの間にほかの要求にも 401 が返る場面(要件1の3)を自前で正しく作れないと、取り直しの要求が何度も出る。要件1の8の4つ目の通信の記録で見つかる

**3. 画面の中の状態を、Zustand をやめて React の標準の仕組みで持つ** — 要件6の3の10個目

- Issue の記載: なし
- 決めたこと: Zustand を消し、保存してある `theme-storage` と `auth-storage` を同じ名前と同じ形で読み書きする
- 他にありえた選択肢: Zustand を残す(steering の tech.md 46行が規約にしている)
- 外れていた場合: steering と frontend/CLAUDE.md の規約を書き換えることになる(R2-1-3)。保存の形を誤ると、入れ替えのあとに、利用者の色の設定が初めの色に戻り、ログインしている利用者がログアウトした扱いになる

**4. 2段階認証の入力欄を、MUI の入力欄で自前で作る** — 要件6の3の3つ目

- Issue の記載: なし
- 決めたこと: react-verification-input を消し、MUI の入力欄で作る。1つの入力欄にするか6つにするかは決めていない
- 他にありえた選択肢: 1つの見えない入力欄に6つの枠を重ねる今の部品と同じ作りにすると決める。input-otp に替える
- 外れていた場合: 6つの入力欄に分けて作ると、貼り付けと SMS の候補で6桁がそろわなくなる(R2-1-1)

**5. GitHub と Google の記号を SVG で自前で描く** — 要件6の3の7つ目

- Issue の記載: なし
- 決めたこと: react-icons を消し、2つの記号を自前の SVG で描く
- 他にありえた選択肢: 残す MUI の絵の記号の集まりにある GitHub と Google の記号を使う(Google の記号は1色になり、見た目が変わる)
- 外れていた場合: 記号の図形のデータを自前で持つ。影響は2つの画面の見た目に限られる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R2-1-1 | 高 | requirements.md 要件6の3、要件1の6、要件1の8 | 要件6の3で自前で作る欄は、今は部品が、画面のコードに書かれていない動きを与えている。要件1の1は「今と同じ結果」を求めるが、要件1の8の4つの方法は、今のテストが確かめている動きしか確かめない。そのため、次の動きが落ちても、誰も気づかないまま実装が終わる。(1) リストアの欄は、投げ入れるほか、欄を押すか、欄で Enter かスペースを押して、ファイルを選ぶ画面から選べる(RestoreSection.tsx 89行・110行、画面の文「…または クリックして選択」)。今のテスト(RestoreSection.test.tsx)は投げ入れる場合だけで、要件6の3の9つ目も「ドラッグとドロップの仕組みで自前で作る」とだけ書く。(2) 2段階認証の入力欄は、今は1つの入力欄で6桁を受ける(TwoFactorForm.tsx 40-59行)ので、6桁をまとめて貼り付けたときと SMS の候補を選んだときに6つの枠がそろう。要件1の6の6つの箇条はこれを書いておらず、今のテスト(TwoFactorForm.test.tsx)は1文字を打つ場合だけである。6つの MUI の入力欄に分けて作ると、1つ目の枠に1桁しか入らないが、要件1の6にも要件1の8にも反しない。(3) 色を選ぶ四角と帯は、矢印のキーで動かせ、読み上げの名前を持つ。今のテストは帯を矢印のキーで動かす場合だけ(ResumePdfPreviewModal.test.tsx 250-255行)である。E2E は2つのファイルだけで、写真の比べ方は操作を見ない | 要件1か要件6に受入基準を足す。たとえば「Claude は、要件6の受入基準3で消す部品ごとに、今の画面がその部品から得ている、利用者に見える動き(押す、キーボードで動かす、貼り付ける、読み上げの名前、受け付けないファイルのときの文など)を design に一覧にする。Claude は、一覧の動きを確かめるテストを、部品を消す前のコードで書いて通し、部品を消したあとも通ることを確かめる」。あわせて、要件1の6に「6桁をまとめて貼り付けたときと、SMS の候補を選んだときも、6つの枠に1桁ずつ入る」を、要件6の3の9つ目に「今と同じく、欄を押すか、欄で Enter かスペースを押して、ファイルを選ぶ画面からも選べる」を足す |
| R2-1-2 | 中 | requirements.md 要件6の1の1つ目 | 事実の誤り。「今の画面は、ボタン、入力欄、表、画面の枠のほとんどを MUI で作っている」と書くが、今の画面に表は無い(frontend/src の *.tsx を `<table|Table|DataGrid` で検索して0件)。MUI を残す理由の文なので、残す判断は変わらないが、design で MUI の表の部品を前提に書き換えの一覧を作るおそれがある | 「表」を、今の画面が MUI で作っているもの(たとえば、ダイアログ、メニュー)に直す |
| R2-1-3 | 中 | requirements.md 要件6の3の10個目・2つ目、要件11 | 要件6の3で Zustand と axios(と要件6の2の dnd-kit)を消すが、この3つを決まりと前提として書いた文書の書き換えを、どの要件も決めていない。.kiro/steering/tech.md 46行は「TanStack Query と Zustand の分離が規約」と書き、49-50行は axios と dnd-kit を主要な部品に挙げる。frontend/CLAUDE.md 15行・23行(「client state = Zustand」)・14行(「lib/ はaxiosクライアント」)・39行(react-dropzone のテストの書き方)、.kiro/steering/structure.md 36行、README.md 176行、spec のひな形 .kiro/settings/templates/specs/design.md 48行(「client state を Zustand に置いているか」)、spec の審査役の決まり .claude/skills/spec-review/rules/design.md 23行(「client state は Zustand」を規約として申告から外す)も同じである。要件11は「道具の名前」の書き換えだけを決め、はじめにの定義で Zustand と axios は「道具」でなく「部品」なので、要件11に入らない。入れ替えのあとも steering が Zustand を規約と書き続け、この先の spec と実装が Zustand を入れ直すか、steering と食い違う作りとして扱う(観点7) | 要件11に受入基準を足す。たとえば「Claude は、要件6で消す部品の名前と、その部品を前提にした決まりを書いた文書(steering、frontend/CLAUDE.md、README、spec のひな形、spec の審査役の決まり)を、入れ替えのあとの作りに合わせて書き換える。Claude は、書き換えるファイルを、受入基準6の一覧に入れる」。steering の「クライアントの状態は Zustand」の決まりを何に替えるかも、要件6の3の10個目に書く |
| R2-1-4 | 低 | requirements.md 要件6の3の6つ目、要件6の5 | 要件6の3の6つ目は Google が配る測定のプログラムを画面に読み込むと決め、要件6の5は受入基準1のほかの画面の部品を新しく入れないと決める。このプログラムは、はじめにの「部品」の定義に当たり、受入基準1に無い。今も react-ga4 が同じプログラムを読み込んでいるので「新しく」に当たらないと読めるが、そう書かれていない(上の表の4行目)。実装する Claude は、要件6の3の6つ目の名指しに従うと考えられるので、実装への影響は小さい | 要件6の5に「Google が配る測定のプログラムは、今も画面が読み込んでいるので、新しく入れる部品に当たらない」を足す |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 1回目 / 高1 中2 低1

## サイクル2 往復2(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 要件1の受入基準6(3つ目の箇条を足し、7つにした): 今の入力欄の作りを TwoFactorForm.tsx で確かめ、要件6の受入基準3の3つ目(MUI の入力欄で自前で作る)と組にした
- requirements.md 要件1の受入基準10(新しい受入基準): 受入基準8(4つの方法)、受入基準9(要件6・7との優先)、要件6の受入基準3の消す部品の全部、要件6の受入基準5(新しい部品を入れない)、要件8の受入基準4(テストの場合を消してよい例外)と同じ場面に当たるため、組にした。一覧に挙げる操作の種類が、消す部品が今の画面に与えている動きを覆うかを、RestoreSection.tsx、ResumePdfPreviewModal.tsx、TwoFactorForm.tsx で確かめた
- requirements.md 要件6の受入基準1の1つ目(「表」を「ダイアログ、メニュー」に直した): 今の画面のコードで確かめた
- requirements.md 要件6の受入基準3の5つ目(色を選ぶ欄)と9つ目(ファイルを投げ入れる欄): 今の動きを書き足したため、今のコードとテストで確かめ、要件1の受入基準1・10と組にした。色を選ぶ欄は、スマートフォンの幅でも出す画面にあるため、指での操作も見た
- requirements.md 要件7の受入基準6(要件1と逆のときの一般の決まりを消し、回り道の場合だけにした): 一般の決まりは要件1の受入基準9が受け持つので、前のサイクルで 7.6 に従うとした組(1.2 と 7.5)が 1.9 で決まるかを見た
- requirements.md 要件11の題名と受入基準7(新しい受入基準): 名指しした tech.md と frontend/CLAUDE.md の文を確かめ、要件11の受入基準2・6と、要件6の受入基準3の10個目と組にした
- requirements.md 要件9の前書き、受入基準3、要件10の受入基準1: 主語を書き足したか、「測り」を「測定」に言い直した書き方の直しで、中身は変わっていない。9の3と10の1の言い方がそろっていることだけを見た。影響を受けるほかの箇所は無いと判断した

### 実ファイルで確かめた文

- 要件1の6の3つ目「今の入力欄は、6桁を1つの入力欄で受ける。そのため、6桁をまとめて貼り付けたときと番号の候補を選んだときに6つの枠に1桁ずつ出る」: frontend/src/features/auth/components/TwoFactorForm.tsx 40-59行(1つの VerificationInput に length 6、validChars 0-9、`autoComplete: "one-time-code"`) / 合っていた
- 要件1の6「次の7つ」: requirements.md 107-113行の箇条の数 / 合っていた
- 要件6の1の1つ目「今の画面は、ボタン、入力欄、ダイアログ、メニュー、画面の枠のほとんどを MUI で作っている」: frontend/src の *.tsx を `Dialog|Menu` で検索して12ファイル42か所。frontend/src/features/resume/components/export/ResumePdfPreviewModal.tsx 15-18行・179行(MUI の Dialog)、frontend/src/components/ui/MainMenu.tsx、UserMenu.tsx、ResumeCardMenu.tsx / 合っていた
- 要件6の3の5つ目「今と同じく、利用者は、四角と帯を、マウスでも、キーボードの矢印のキーでも動かせる」: ResumePdfPreviewModal.tsx 271行(HexColorPicker)、frontend/src/features/resume/components/export/__tests__/ResumePdfPreviewModal.test.tsx 255行(名前 "Hue" の slider を ArrowRight で動かす) / 合っていた(四角の矢印のキーの動きは、作業フォルダに frontend/node_modules が無く部品のファイルを開けなかったので、部品の公開している説明の知識による)。ただし、今の部品は指でなぞる操作も受け、この画面は ResumePdfPreviewModal.tsx 187-188行・213行・222行・227行でスマートフォンの幅の並べ方を持つので、スマートフォンでも使われる(R2-2-1)
- 要件6の3の9つ目「今と同じく、利用者は、欄を押すか、キーボードで欄に移って Enter かスペースを押して、ファイルを選ぶ画面からもファイルを選べる」: frontend/src/features/resume/components/backup/RestoreSection.tsx 36-42行(useDropzone に noClick も noKeyboard も渡していない)、89行・110行(getRootProps と getInputProps)、150行(画面の文「…または クリックして選択」) / 合っていた
- 要件1の10「受け付けないファイルを選んだときの動き」: RestoreSection.tsx 22-29行(受け付けないファイルのとき「JSONファイルのみ選択可能です。」を出し、選択を外す)、66行・76行・146-147行(投げ入れている途中の色と文) / 合っていた
- 要件11の7「tech.md と frontend/CLAUDE.md は、画面の中の状態を Zustand に置くことを規約として書き、backend に要求を送る部品として axios を書いている」: .kiro/steering/tech.md 46行・49行、frontend/CLAUDE.md 14行(「lib/ はaxiosクライアント等」)・15行(「アプリ全域のZustandストア」)・23行(「client state … = Zustand」) / 合っていた
- 要件11の7「backend から取ったデータを TanStack Query に置き、画面の中の状態と分ける規約」: .kiro/steering/tech.md 46行、frontend/CLAUDE.md 22行 / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 6.3 の5つ目 と 1.1 | 利用者が、スマートフォンで PDF のプレビューの画面を開き、表の見出しの色を選ぶ四角を指でなぞる | 6.3: 四角と帯を、マウスとキーボードの矢印のキーで動かせる欄を作る。指での操作は書いていない / 1.1: 今と同じく、なぞった位置の色になる / 6.3 は指での操作を禁じていないので、どちらのとおりにもできる。両立する(ただし、マウスの操作だけを受ける作りにしても、6.3 にも 1.10 の一覧の種類にも 1.8 の4つの方法にも反しない。R2-2-1) | 要らない |
| 1.6 の3つ目 と 6.3 の3つ目 | 利用者が、メールで届いた「123456」を写し、2段階認証の入力欄の1つ目の枠に貼り付ける | 1.6: 6つの枠に1桁ずつ出る / 6.3: MUI の入力欄で自前で作る。1つの入力欄にするか6つにするかは決めていない / どちらの作りでも、貼り付けを受けて6つの枠に出せば両方を満たす。両立する | 要らない |
| 6.3 の9つ目 と 1.10 | 利用者が、Tab でリストアの欄に移り、スペースを押す | 6.3: ファイルを選ぶ画面が開く / 1.10: この動きを今のテストが確かめていないので、部品を消す前のコードでテストを書き、消したあとも通す / 両立する | 要らない |
| 1.10 と 8.4 の例外 | Claude が、部品を消す前のコードで、リストアの欄を押すとファイルを選ぶ画面が開くことを確かめるテストを書き、react-dropzone を消す | 1.10: 消したあとも同じテストが通ることを確かめる / 8.4: 消す部品だけを確かめていたテストの場合は消してよい。このテストは画面の動きを確かめるので例外に当たらず、消せない / 両立する | 要らない |
| 1.10 と 1.9・6.5 | Claude が、自前の2段階認証の入力欄で、SMS の番号の候補を選んだときに6つの枠に出す動きを作れないと分かる | 1.10: 一覧の動きを、消したあとも通るテストで確かめる / 1.9: 動きが変わるなら部品を消さず、所有者に報告する / 6.5: 新しい部品を入れずに止まって報告する / どれも、消さずに止まって報告することで満たす。両立する | 要らない |
| 1.2 の3つ目 と 7.5 | Claude が TanStack Query の公式の文書の勧めにそろえるとして、frontend/src/lib/queryConfig.ts の `retry: false` を消す | 1.2: 送り直さない / 7.5: 勧める書き方に書き換える / 両立しない | 1.9(要件1に従う。7.6 から一般の決まりを消しても、1.9 が要件7との組を受け持つ) |
| 11.7 と 11.2 | Claude が、スキルの .claude/skills/spec-review/rules/design.md の「client state は Zustand」を書き換える | 11.7: 自前で作る仕組みに置く規約に書き換える / 11.2: スキルは道具の名前に依存しない書き方にする。Zustand は部品で、書き換えたあとの文に部品の名前は残らない / 両立する | 要らない |
| 11.7 と 6.3 の10個目 | Claude が、tech.md 46行の「TanStack Query と Zustand の分離が規約」を書き換える | 11.7: Zustand の規約を自前の仕組みに置く規約にし、TanStack Query と分ける規約は残す / 6.3: Zustand を消し、React の標準の仕組みで自前で作る / 両立する | 要らない |

### 申告

**1. 消す部品から得ている動きを、部品を消す前のコードでテストに書いて確かめる** — 要件1の受入基準10

- Issue の記載: 利用者が今できる操作のすべてが今と同じ結果になる。確かめ方は書いていない
- 決めたこと: 消す部品ごとに、今の画面がその部品から得ている動きを design で一覧にし、今の単体のテストが確かめていない動きのテストを、部品を消す前のコードで書いて通し、消したあとも通ることを確かめる
- 他にありえた選択肢: 実際のブラウザで動かす E2E のテストで確かめる。所有者が手で操作して確かめる
- 外れていた場合: SMS の番号の候補と、iPhone で画面が拡大しないことのように、ブラウザの代わりの道具 happy-dom では起こせない動きは、テストが属性(`autocomplete` や文字の大きさ)を確かめるだけになり、動きそのものは確かめられない。どの道具で確かめるかを design で決めることになる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R2-2-1 | 中 | requirements.md 要件6の受入基準3の5つ目、要件1の受入基準10 | 色を選ぶ欄の今の動きとして、要件6の3の5つ目は「マウスでも、キーボードの矢印のキーでも動かせる」と書き、要件1の10は一覧に含める動きを「マウスでの操作、キーボードでの操作、貼り付け、読み上げの名前、受け付けないファイル」と書くが、どちらも指での操作を書いていない。今の部品 react-colorful は、四角と帯を指でなぞる操作も受ける。色を選ぶ欄のある PDF のプレビューの画面は、ResumePdfPreviewModal.tsx 187-188行・213行・222行・227行でスマートフォンの幅の並べ方を持ち、スマートフォンでも使われる。自前の欄をマウスの出来事だけで作ると、スマートフォンで色を選べなくなるが、要件6の3の5つ目のとおりであり、要件1の10の一覧の種類にも入らない。今のテストは帯を矢印のキーで動かす場合だけ(ResumePdfPreviewModal.test.tsx 255行)、E2E は2つのファイルだけ、写真の比べ方は操作を見ないので、要件1の8の4つの方法でも見つからない。design の審査で一覧を部品の動きと照らせば見つかる見込みがあるので中にした | 要件6の3の5つ目に「スマートフォンでは、四角と帯を指でなぞっても動かせる」を足す。要件1の10の一覧に含める動きに「指での操作」を足す |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 2回目 / 高0 中1 低0

## サイクル2 往復3(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 要件6の受入基準3の5つ目(色を選ぶ欄に、スマートフォンで四角と帯を指でなぞって動かせることを足した): R2-2-1 の直しが当たっているかを見た。今の部品の版と、色を選ぶ欄のある画面がスマートフォンの幅の並べ方を持つことを実ファイルで確かめ、要件1の受入基準1・9・10と要件6の受入基準5と組にした
- requirements.md 要件1の受入基準10(一覧に指での操作を足し、受入基準8の4つの方法の中身を書き足した): 書き足した4つの方法が、受入基準8の4つの箇条(115-119行)と同じかを確かめた。指での操作を足したことで、要件8の受入基準4の例外(テストの場合を消してよい)と組にした
- requirements.md 要件6の受入基準4(文を2つに分けた): 「指」「色を選ぶ」「tech.md」で検索し、この受入基準の根拠の tech.md の文を確かめた。分けたあとも、入力の欄の値を画面のコードの中で持つことが tech.md の決まりである、という中身は変わっていない。要件11の受入基準7の tech.md の書き換えと組にした
- requirements.md 要件11の受入基準7(最後の文に「入れ替えのあとの作りを」を足した): 目的語を足しただけで中身は変わっていない。影響を受けるほかの箇所は無いと判断した

### 実ファイルで確かめた文

- 要件6の3の5つ目「スマートフォンでは、今と同じく、利用者は、四角と帯を指でなぞって動かせる」: frontend/package.json 38行と frontend/pnpm-lock.yaml 3156行(react-colorful 5.8.2)、frontend/src/features/resume/components/export/ResumePdfPreviewModal.tsx 30行・271行(HexColorPicker を使う)、187-189行・213行・222行・227行(xs の幅の並べ方を持ち、スマートフォンの幅でも色を選ぶ欄を出す) / 合っていた(react-colorful が指の操作を受けることは、作業フォルダに frontend/node_modules が無く部品のファイルを開けなかったので、前の往復と同じく部品の公開している作りの知識による。部品は四角と帯でマウスの押下と指の接触の両方を受ける)
- 要件6の4「今の画面のコードは、入力の欄の値を、その欄を描く画面のコードの中で持っている。この持ち方は、`.kiro/steering/tech.md` の決まりである」: .kiro/steering/tech.md 47-48行(「フォーム状態はコンポーネントローカル(zod・フォームライブラリは不使用)」) / 合っていた
- 要件1の10「受入基準8の4つの方法である、単体のテストを流すこと、E2E のテストを流すこと、画面の写真を撮って比べること、画面が送る要求を記録して比べること」: requirements.md 116-119行(受入基準8の4つの箇条) / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 6.3 の5つ目 と 1.1 | 利用者が、スマートフォンで PDF のプレビューの画面を開き、表の見出しの色を選ぶ四角を指でなぞる | 6.3: 自前の欄で、なぞった位置の色になる / 1.1: 今と同じく、なぞった位置の色になる / 両立する(前の往復の R2-2-1 の穴は、6.3 に指での操作を書いたので埋まった) | 要らない |
| 6.3 の5つ目 と 6.5・1.9 | Claude が、自前の色を選ぶ欄で、指でなぞる操作を、ブラウザの標準の仕組み(ポインタの出来事か触れたときの出来事)で作る。作れないと分かる場合も考える | 6.3: 指でなぞって動かせる欄を作る / 6.5: 新しい部品を入れない。作れなければ止まって報告する / 1.9: 動きが変わるなら部品を消さず報告する / 標準の仕組みで作れれば3つとも満たし、作れなければ止まって報告することで3つとも満たす。両立する | 要らない |
| 1.10 と 8.4 の例外 | Claude が、部品を消す前のコードで、色を選ぶ帯を指でなぞると色合いが変わることを確かめるテストを書き、react-colorful を消す | 1.10: 消したあとも同じテストが通ることを確かめる / 8.4: 消す部品だけを確かめていたテストの場合は消してよい。このテストは画面の動きを確かめるので例外に当たらず、消せない / 両立する | 要らない |
| 1.10 と 1.8 | Claude が、入れ替えのあとに、受入基準8の4つの方法を流し、ほかに一覧の動きのテストを流す | 1.10: 4つの方法を 1.8 の箇条と同じ中身で挙げ、それだけでは足りないので一覧の動きのテストを足す / 1.8: 4つの方法で確かめる / 1.10 は 1.8 の方法に足すもので、1.8 を外さない。両立する | 要らない |
| 6.4 と 11.7 | Claude が、tech.md 46-48行の Zustand の規約を書き換える | 6.4: 入力の欄の値を画面のコードの中で持つ決まり(47-48行)を根拠に、部品を入れない / 11.7: Zustand の規約を自前の仕組みに置く規約に書き換え、TanStack Query と分ける規約は残す。入力の欄の値の決まりを書き換えることは求めていない / 両立する | 要らない |

### 申告

この往復の差分の中に、新しく申告するものは無い。差分は、前の往復の指摘で、今の部品が持つ動き(指での操作)を書き足したものと、中身の変わらない書き直しである。

### 指摘

なし

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 3回で収束 / 未解決: 0件

## サイクル3 往復1(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md「決めた方式」(3行を足した): Issue #1110 の本文の「決めた方式」と1字ずつ照らした
- requirements.md 範囲(7つにし、2つ目を言い直し、4つ目を足した): 数と、要件1・要件14の題名と合うかを見た
- requirements.md 要件1の前書き、受入基準1(今より悪い結果の5つの種類と、良い結果の扱い)、受入基準2の3つ目・4つ目、受入基準8、受入基準9、受入基準11(新しい): 「今より悪い」「今と同じ」で要件1・6・7・8・14を検索し、受入基準1の5つの種類と受入基準11を、受入基準2から7・10、要件6の受入基準3、要件7の受入基準5・6、要件8の受入基準4、要件14の受入基準2と組にした
- requirements.md 要件1の受入基準2の1つ目(差分の外): 新しい要件14の受入基準2が「要件1の受入基準2のとおり、今と同じ要求にする」と指し、受入基準11が受入基準2を今と同じに保つと決めたため、受入基準2が「同じ要求」の外にしたヘッダの理由の文を、backend のコードと OpenAPI の定義で確かめた
- requirements.md 要件6の前書き、受入基準1、受入基準3の2つ目(要件14の関数を通して呼ぶ文を足した)・7つ目(公式の素材の記号)・9つ目(言い直し)、受入基準5: 今の画面が送る要求の宛先を、OpenAPI の定義の経路と1つずつ照らした。記号を使う画面のコードを確かめた。受入基準5を要件14の受入基準3と組にした
- requirements.md 要件7の受入基準6: 要件1の受入基準9と組にした
- requirements.md 要件10の前書き: 主語と目的語を書き足した書き方の直しで、中身は変わっていない。影響を受けるほかの箇所は無いと判断した
- requirements.md 要件14(新しい): 前書きの今の作りを backend と frontend の実ファイルで確かめ、受入基準3・4の外の事実を Issue で確かめた。作るコードが、要件8の受入基準1・4・5(割合の下限、割合の計算から外さない、下げてよい例外)、要件4の受入基準2(lint)、要件5の受入基準1(knip)、要件9の受入基準2・4、要件11の受入基準1・5・6、`.kiro/steering/structure.md` にどう当たるかを見た

### 実ファイルで確かめた文

- 「決めた方式」の足した3行: `gh issue view 1110` の「決めた方式」の4つ目から6つ目 / 合っていた
- 要件14の前書き「backend は、API の形を `backend/api/openapi.yaml` に書き、この定義から backend のコードを作っている」: backend/api/oapi-codegen.yaml 1-9行、backend/Makefile 9行、backend/CLAUDE.md 12行・19行 / 合っていた
- 要件14の前書き「今の画面のコードは、データの型と要求を送る関数を、機能のまとまりごとに手で書いている」: frontend/src/features/auth/api、resume/api、user/api と resume/types、user/types / 合っていた(機能のまとまりの外にも、frontend/src/hooks/useGetUserInfo.ts 11行、useLogout.ts 17行、frontend/src/routes/AppLoader.tsx 10行、frontend/src/lib/protectedApiClient.ts 41行、frontend/src/types/user.ts がある。受入基準1は「画面のコードが」と書き、まとまりの外も対象にしているので、食い違いにしない)
- 要件6の3の2つ目「画面のコードは、共通の部品を、要件14で OpenAPI の定義から作る、要求を送る関数を通して呼ぶ」(呼べる前提): 画面のコードが要求を送る49か所の宛先と方法(frontend/src を `ApiClient.(get|post|put|patch|delete)` で検索)と、backend/api/openapi.yaml 93-1384行の経路と方法 / 合っていた(画面が送る要求の宛先は、すべて定義にある)
- 要件6の3の7つ目「今の画面は、react-icons から GitHub と Google の2つの記号だけを使っている」: frontend/src/features/auth/components/LoginForm.tsx 7-8行・88行・96行、frontend/src/features/user/components/AuthProviderField.tsx 4-5行・21-22行 / 合っていた
- 要件14の3「orval は、TypeScript の 7 で動くように直した版を出している」: `gh issue view 4562 --repo orval-labs/orval`(閉じてあり、版 8.49.0 の区切りに入る。作ったコードは TypeScript 7 の型のチェックをそのまま通ると書く) / 合っていた
- 要件14の4「openapi-typescript の作者は 2026-09-19 にこの先の更新をしないと告げた」「openapi-typescript は TypeScript の 7 で動かない」: `gh issue view 2874` と `gh issue view 2841`(どちらも --repo openapi-ts/openapi-typescript) / 合っていた
- 要件1の2の1つ目「今の backend は、要求のヘッダのうち、Content-Type、Cookie、CSRF の対策のヘッダと、Origin と、Access-Control-Request- で始まるヘッダのほかを、答えを決めるのに読まない」: backend/internal/httpapi/auth.go 266-276行(設定を付けない出力の操作 ExportResume で Accept を読む)、backend/internal/httpapi/resumes.go 362-412行(Accept から PDF か Markdown かを選び、選べなければ 406)、backend/api/openapi.yaml 791-815行、frontend/src/features/resume/api/exportResume.ts 56-63行(Accept を付けて送る) / 食い違っていた(R3-1-1)
- 要件14の5に関わる、今の CI が frontend の検査を動かす条件: .github/workflows/ci.yaml 53-55行・187行(`frontend/**` が変わったときだけ動く) / 合っていた(`backend/api/openapi.yaml` だけを変えた PR では今の frontend の検査は動かない。受入基準5は検査の仕組みを design に任せているので、指摘にしない)
- R3-1-2 の材料: frontend/vite.config.ts 87-99行(割合の下限。関数は 80% で、2026-08-10 の実測は 80.6%。割合の計算から外すファイルの指定は無い)、frontend/knip.json(`src/**/*.{ts,tsx}` を調べる)、backend/api/openapi.yaml 408行(`/api/auth/oidc/callback` は、画面のコードがどこからも呼ばない)
- R3-1-4 の材料: .kiro/steering/structure.md 31行(`features/{feature}/` の下に `api/` と `types/` を置くと書く)

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 1.11 と 1.10 | Claude が react-dropzone を消して自前の欄を作ると、ファイルを欄の上に持ってきている間の文と色が変わる。部品を消す前のコードで書いたテストは、前の文と色を確かめている | 1.11: 5つの種類に当たらなければ残してよく、テストをあとの動きを確かめる形に書き直す / 1.10: 消したあとも同じテストが通ることを確かめる / 両立しない | 1.11(受入基準10の動きに当てはまると書いてある) |
| 1.11 と 8.4 | 上と同じ場面で、Claude が、前の文を確かめる確認の文を、あとの文を確かめる確認の文に書き換える | 1.11: あとの動きを確かめる形に書き直す / 8.4: 確認の文を消さない / 書き換えは消すことに当たらない。両立する | 要らない |
| 1.1 の良い結果の限り と 7.5 | Claude が、7.5 の一覧のとおり、経歴書の一覧を取り直す間も前の一覧を出したままにする TanStack Query の勧める書き方に書き換え、一覧が一瞬空になることが無くなる | 1.1: 良い結果は、部品の版を上げたことか自前で作ったことで生じたものに限る。書き方を書き換えたことで生じた良い結果は限りの外 / 7.5: 勧める書き方に書き換える / 両立しない | 1.9(要件1に従う)。申告2 |
| 1.2 の1つ目 と 14.2 | 利用者が経歴書の画面で Markdown の書き出しを押す。Claude は、orval が `GET /api/resumes/{resumeId}/export` から作った関数で要求を送る。定義は Accept を引数に持たないので、作った関数は Accept を付けない | 1.2: Accept は「同じ要求」の外なので、付けなくても反しない / 14.2: 1.2 のとおり今と同じ要求にする。Accept は 1.2 の外なので、付けなくても反しない / どちらにも反しないが、backend は 406 を返し、書き出しができなくなる(1.1 には反する)。1.8 の4つ目の記録も、1.2 の外の Accept を比べない | 1.1 が止める。ただし 1.2 の理由の文が誤っている(R3-1-1) |
| 14.1・14.2 と 8.1・8.4・8.5 | Claude が、orval で39の経路の型と関数と TanStack Query の関数を作る。画面が呼ばない `/api/auth/oidc/callback` の関数と、単体のテストが差し替えて動かさない関数が残り、関数の割合が 80% を下回る。knip が、使われていない作った関数を見つける | 14.1・14.2: 作ったコードを使う / 8.4: 割合の計算からファイルを外さない。8.1: 下限を下げず、止まって報告する。8.5: 下げてよい例外は lint の決まりとテストの場合だけ / 作ったコードを割合と knip の対象から外せず、実装の途中で止まる。両立しない | 無い(R3-1-2) |
| 1.1 の5つの種類 と 1.11 | Claude が Zustand を消して自前の仕組みを作り、経歴書の編集の画面で職歴を直したのに、画面の別の欄が直す前の値を出したままになる。backend に送る要求は今と同じ | 1.1: 操作はでき、入力は受け付け、知らせとエラーと移り先は同じ、手順も同じ、保存したデータは失われていないので、5つのどれにも当たらない / 1.11: 5つに当たらない変わった動きは残してよい / 画面が古い値を出す動きを残してよいことになる | 無い(R3-1-3) |
| 6.5 と 14.3 | Claude が orval で TanStack Query の関数を作り、作ったコードが `@tanstack/react-query` と自前の共通の部品を読み込む | 6.5: 受入基準1で残す部品のほかの部品を入れない / 14.3: 作ったコードは TanStack Query と自前の共通の部品のほかを読み込まない / 両立する | 要らない |
| 6.3 の7つ目 と 1.1 | 利用者が、画面の色を暗い色にしてログインの画面を開く。GitHub の公式の記号は黒と白の版がある | 6.3: 画面の色の設定に合う白の版を選ぶ / 1.1: 色が変わるのは見た目の変化で、受入基準に反しない / 両立する | 要らない |
| 14.5 と 9.4 | Claude が、作った型と関数が定義と合っているかの検査を、マージの前に通らなければならない検査として足す | 14.5: マージを止める検査を入れる / 9.4: 今の検査の名前を変えない。足すことは禁じていない / 両立する(足すときは CLAUDE.md の決まりで期待一覧への登録も要る) | 要らない |

### 申告

**1. 今より悪い結果を5つの種類に限った** — 要件1の受入基準1

- Issue の記載: あり。「利用者の操作の結果が今より悪くなる入れ替えは許さない。今より良くなる入れ替えは許す」。何を悪いとするかは書いていない
- 決めたこと: 悪い結果を、操作ができなくなる、受け付ける入力が変わる、知らせとエラーの文と移り先が出なくなるか意味が変わる、手順が増える、保存したデータと設定が失われる、の5つに限った。5つに当たらない変化は悪い結果にならない
- 他にありえた選択肢: 5つを例にし、当たらない変化も所有者に判断を仰ぐ。画面の速さ(入力したときの反応の遅れ、最初に開くまでの時間)を種類に入れる
- 外れていた場合: 5つの外の悪化は、受入基準11で Claude が残してよいことになる。たとえば、自前の状態の仕組みで入力のたびに画面全体を描き直し、文字を打つときに遅れが出ても、どの種類にも当たらない(画面に出す内容の欠けは R3-1-3)

**2. 良い結果を、部品の版を上げたことか、部品を消して自前で作ったことで生じたものに限った** — 要件1の受入基準1・11

- Issue の記載: あり。「今より良くなる入れ替えは許す」と「画面の見た目と操作を、わざわざ良くすることはしない」。良くなる原因は限っていない
- 決めたこと: 良い結果と変わった動きを残してよいのは、部品の版を上げたことか、部品を消して自前で作ったことで生じたときに限る。要件7の受入基準5の書き換え、要件14の作ったコード、道具の入れ替え(Vite、TypeScript)で生じた良い結果と変わった動きは、要件1の受入基準9で要件1に従い、今に戻す
- 他にありえた選択肢: 入れ替えの作業(要件3から7と14)のどれで生じても、わざわざ足したものでなければ残してよいとする
- 外れていた場合: 要件7の受入基準5の書き換えで動きが良くなるたびに、Claude は今の動きに戻すか、書き換えを取りやめる。どちらでもない変化は受入基準1の5つに当たらなければ残るので、良くなった変化だけが戻されることになる

**3. 型だけでなく、要求を送る関数と TanStack Query の関数も OpenAPI の定義から作る** — 要件14の受入基準2

- Issue の記載: あり。「データの型は、手で書かずに、`backend/api/openapi.yaml` から作る」。要求を送る関数は書いていない
- 決めたこと: 型に加えて、要求を送る関数と TanStack Query の関数も orval で作り、画面のコードはこの関数を通して要求を送る
- 他にありえた選択肢: 型だけを作り、要求を送る関数と TanStack Query の関数は、作った型を使って手で書く
- 外れていた場合: TanStack Query の取ったデータの鍵が、今の `["getResumeList"]` のような名前から作った関数の名前に変わり、取り直しを指定するすべての箇所(useCreateResume.ts 38行など)と、関数を差し替えるテストを書き直す。作ったコードの扱いは R3-1-2

**4. 作ったコードが定義と合わない PR をマージさせない** — 要件14の受入基準5

- Issue の記載: なし
- 決めたこと: `backend/api/openapi.yaml` を変えて frontend のコードを作り直していない PR を、検査で止める
- 他にありえた選択肢: 検査で知らせるだけにして止めない。定期の監査で見つける
- 外れていた場合: backend だけを直す PR でも、frontend のコードを作り直すことが要る。今の CI は `frontend/**` が変わったときだけ frontend の検査を動かす(ci.yaml 53-55行・187行)ので、検査の動く条件を `.github/` で変える。backend の作業の手順を書いた backend/CLAUDE.md には、作り直す手順が書かれない(要件14の受入基準7は frontend/CLAUDE.md と tech.md だけを挙げる)

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R3-1-1 | 中 | requirements.md 要件1の受入基準2の1つ目(要件14の受入基準2と要件1の受入基準11が指す) | 事実の誤り。「今の backend は、要求のヘッダのうち、Content-Type、Cookie、CSRF の対策のヘッダと、Origin と、Access-Control-Request- で始まるヘッダのほかを、答えを決めるのに読まない」と書き、Accept を「同じ要求」の外にしている。しかし backend は、設定を付けない書き出し `GET /api/resumes/{resumeId}/export` で Accept を読み、PDF か Markdown かを選び、どちらも無いときは 406 を返す(backend/internal/httpapi/auth.go 266-276行、resumes.go 362-412行、openapi.yaml 791-815行)。今の画面は Accept を付けて送っている(exportResume.ts 56-63行)。OpenAPI の定義は Accept を引数に持たないので、要件14の受入基準2で orval が作る関数は Accept を付けない。要件1の受入基準2も要件14の受入基準2も Accept を求めず、要件1の受入基準8の4つ目の記録も Accept を比べないので、Markdown の書き出しが 406 で失敗する作りでも、受入基準2と14.2には反しない。今の単体のテスト(useExportResume.test.ts 44行など)が Accept を確かめているので、要件8の受入基準4で見つかる見込みはある | 受入基準2の1つ目の「同じ要求」に、同じ Accept のヘッダを足す。理由の文を「今の backend は、Content-Type、Cookie、CSRF の対策のヘッダ、Accept と、Origin と…のほかを読まない。Accept は、設定を付けない書き出しで形式を選ぶのに読む」に直す |
| R3-1-2 | 中 | requirements.md 要件14の受入基準1・2、要件8の受入基準1・4・5 | 要件14は、orval で作った型と関数を画面のコードに置くと決めるが、作ったコードを、テストの割合、lint、書式、knip の対象にするかを決めていない。要件8の受入基準4は、割合の計算からファイルを外すことを禁じ、受入基準5は、品質の基準を下げてよい例外を、要件4で消す lint の決まりと要件8の受入基準4で消すテストの場合に限っている。orval は、OpenAPI の定義の39の経路の操作ごとに、要求を送る関数と TanStack Query の関数を作る。画面が呼ばない `/api/auth/oidc/callback`(openapi.yaml 408行)の関数と、単体のテストが差し替えて動かさない関数は、どのテストも通らない。今の関数の割合の下限は 80% で、2026-08-10 の実測は 80.6% しかない(frontend/vite.config.ts 87-99行)。knip は `src/**` の使われていない関数を見つける(frontend/knip.json)。作ったコードを対象から外せないので、要件8の受入基準1のとおり、実装の途中で止まって所有者に報告することになる | 要件14に受入基準を足し、作ったコードの扱いを決める。たとえば「作ったコードは、テストの割合の計算、lint、書式の確認、knip の対象から外してよい。所有者は、この要件を承認するときに、外すことを承認する。作ったコードの正しさは、受入基準5の検査で確かめる」として、要件8の受入基準5の例外に加える。または、外さずに、画面が呼ばない操作を作らない設定にすることと、作ったコードを確かめるテストを書くことを決める |
| R3-1-3 | 中 | requirements.md 要件1の受入基準1の5つの種類、受入基準11 | 今より悪い結果の5つの種類に、画面に出す内容(経歴書の中身、経歴書の一覧、利用者の情報)が誤るか古いままになることが入っていない。種類は「次の5つのどれかに当たる結果を指す」と閉じているので、5つの外の悪化は、受入基準1に反しない。受入基準11は、5つに当たらない変わった動きを残してよいとするので、たとえば、Zustand を消して自前で作った仕組みで、経歴書の編集の画面で直した値が別の欄に出ないままになっても(要求が今と同じなら受入基準2にも反しない)、Claude は残してよいことになる。Issue の「今より悪くなる入れ替えは許さない」に照らすと明らかに悪い結果である。design は、受入基準10の一覧と受入基準11の見分けを、この5つの種類で作る | 5つの種類に「画面に出す、利用者のデータ(経歴書の中身と一覧、利用者の情報)が、今と違う値になるか、直したあとも古い値のままになる」を足す。あわせて、5つに当たるかを決められない変化は、残さずに所有者に示して決めてもらうことを、受入基準11に書く |
| R3-1-4 | 低 | requirements.md 要件14の受入基準7 | 型と関数を作る手順を書く文書に、`.kiro/steering/structure.md` が入っていない。structure.md 31行は、機能のまとまりの下に `api/` と `types/` を置くと書く。作ったコードを別の場所に置くと、置き場所の説明が steering から欠け、この先の spec が型を手で `types/` に書くおそれがある。要件11の受入基準5の1つ目は structure.md の道具の名前の書き換えだけを決めている | 受入基準7の文書に `.kiro/steering/structure.md` を足し、作ったコードの置き場所を書くとする |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 1回目 / 高0 中3 低1

## サイクル3 往復2(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 範囲の1つ目(「画面の土台であるフレームワーク」と言い直した): 言葉を足しただけで、決めることの数と中身は変わらない。要件3の題名と合うかだけを見た
- requirements.md 要件1の受入基準1(6つ目の種類を足し、「5つ」を「6つ」に直した): 6つ目を、受入基準11、要件6の受入基準1の TanStack Query の項目、要件7の受入基準5と組にした。今の画面が直したあとにデータを取り直す作り(frontend/src の refetchQueries と refetchOnMount)を読み、6つ目が今の動きまで悪い結果にしないかを見た
- requirements.md 要件1の受入基準2の1つ目(Accept を足し、backend が読むヘッダの文を直した): 理由の文が言う「backend が読むヘッダ」を、backend のコードの全体で確かめ直した。Accept を同じにすることを、要件6の受入基準3の2つ目(fetch で作る共通の部品)、要件14の受入基準2・3、受入基準8の4つ目と組にした
- requirements.md 要件1の受入基準11(決められないときの扱いを足し、文の順を直した): 受入基準9、要件6の受入基準1・3、受入基準10と組にした
- requirements.md 要件6の受入基準1・2・3(項目の数を書き足した): 箇条の数を数えた。受入基準2の「どの部品も、画面のコードがどこからも読み込んでいない」を実ファイルで確かめた
- requirements.md 要件8の受入基準5(要件14の受入基準8を例外に足した)と要件14の受入基準8(新しい): 「割合」「knip」「lint」「要件14」で要件8・9・14を検索し、要件8の受入基準1・4、要件9の受入基準1・3・5、要件14の受入基準1・2・5と組にした
- requirements.md 要件11の受入基準5(項目の数を書き足した): 箇条の数を数えた。中身は変わらないので、ほかに影響を受ける箇所は無い

### 実ファイルで確かめた文

- 要件1の2の1つ目「今の backend は、要求のヘッダのうち、Content-Type、Cookie、CSRF の対策のヘッダ、Accept と、Origin と、Access-Control-Request- で始まるヘッダのほかを、答えを決めるのに読まない」: backend の *.go を `Header.Get` `Header.Values` `r.Host` で検索した。backend/internal/httpapi/auth.go 251-254行・266-276行(Google と GitHub のログインの開始と戻り先の操作で、要求のヘッダ Host を読み、設定 App.APIBaseURL が空のときに Host から戻り先の URL を作る)、auth_test.go 996-1017行(Host から戻り先の URL を作ることを確かめるテスト)、middleware/cors.go 36-67行、middleware/csrf.go 35行 / 食い違っていた(R3-2-1)
- 要件1の2の1つ目「backend は、Accept を、経歴書を設定を付けずに書き出す要求で、PDF と Markdown のどちらで返すかを選ぶのに読み、どちらも選べないときは、書き出しを断る」: backend/internal/httpapi/resumes.go 407-413行(Accept から形式を選べないと 406 を返す)、frontend/src/features/resume/api/exportResume.ts 55-63行 / 合っていた
- 要件6の2「どの部品も、画面のコードがどこからも読み込んでいない」(dnd-kit の4つの部品と mui-file-input): frontend を `@dnd-kit|mui-file-input` で検索し、frontend/package.json 21-24行・36行のほかに無かった / 合っていた
- 要件6の1・2・3と要件11の5の項目の数: requirements.md 194-212行・287-291行の箇条を数えた(4、2、10、4) / 合っていた
- 要件1の1の6つ目に関わる、今の画面が直したあとにデータを取り直す作り: frontend/src/features/resume/hooks/useCreateResume.ts 38行、useDeleteResume.ts 24行・31行、useBackupResume.ts 31行、useGetResumeList.ts 16行、useGetResumeInfo.ts 23行、frontend/src/hooks/useGetUserInfo.ts 29行 / 合っていた(今の画面は、直したあとに一覧を取り直し、開くたびに取り直す。6つ目は今の動きを悪い結果にしない)

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 1.1 の6つ目 と 1.11 | Claude が Zustand を消して自前の仕組みを作り、経歴書の編集の画面で職歴を直したのに、画面の別の欄が直す前の値を出したままになる | 1.1: 6つ目に当たり、今より悪い結果になる / 1.11: 当たるので残さない / 両立する | 要らない(R3-1-3 は埋まった) |
| 1.11 の決められないとき と 6.1 | Claude が MUI X を最新の版に上げると、年月の欄の読み上げの名前が変わり、6つの種類のどれかに当たるかを決められない | 1.11: 変わった動きを残さずに今の動きに戻し、所有者に示す / 6.1: 最新の版に上げる / 戻すには版を上げないか回り道を置くことになり、両立しない | 1.9(要件1に従い、所有者に報告する) |
| 1.2 の1つ目(Accept) と 6.3 の2つ目 | Claude が fetch で共通の部品を作る。fetch は Accept を付けないと `*/*` を送る。今の axios は、書き出しのほかの要求に `application/json, text/plain, */*` を付けている | 1.2: すべての要求で今と同じ Accept を付ける / 6.3: fetch で作る / 共通の部品が Accept を付ければ両立する | 要らない |
| 1.2 の1つ目(Accept) と 14.2・14.3 | 利用者が Markdown の書き出しを押す。Claude は orval が作った関数で `GET /api/resumes/{resumeId}/export` を送る | 1.2: Accept `text/markdown, application/json` を付ける / 14.2: 1.2 のとおり今と同じ要求にする / 両立する(作った関数が Accept を付けるかの作り方は design で決まる) | 要らない(R3-1-1 は埋まった) |
| 14.8 と 8.4 | Claude が orval の作ったファイルを置く場所を、割合の計算から外す | 14.8: 外してよい / 8.4: 割合の計算からファイルを外さない / 両立しない | 8.5(14.8 を例外に挙げる) |
| 14.8 と 8.1 | Claude が手で書いた要求の関数(frontend/src/features/*/api)を消し、作った関数を割合の計算から外す。消した関数はテストで通っていたので、手で書いたコードの関数の割合が 80% を下回る | 14.8: 手で書いたコードに下限をそのまま当てる / 8.1: 下限を下げず、所有者に報告して止まる / 両立する | 要らない |
| 14.8 と 8.4 の確かめる中身を減らさない | Claude が手で書いた exportResume を消し、それを確かめていた単体のテスト(Accept を確かめる)を、作った関数を通して送る要求を確かめる形に書き直す | 14.8: 作った関数の正しさは、作った関数を使う画面のコードのテストで確かめる / 8.4: 書き方は変えてよいが、確認の文は消さない / 両立する | 要らない |

### 申告

この往復の差分で、新しく申告するものは無い。サイクル3 往復1の申告1から4は、差分で次のとおり変わった。

- 申告1(今より悪い結果を種類に限った): 種類が6つになり、決められないときは今の動きに戻して所有者が決めることになった。外れていた場合の例(入力の遅れ)は、今もどの種類にも当たらない
- 申告3(関数も OpenAPI の定義から作る): 作ったファイルを割合の計算、lint、書式の確認、knip から外すことが要件14の受入基準8で決まり、所有者が要件の承認で承認することになった

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R3-2-1 | 中 | requirements.md 要件1の受入基準2の1つ目の理由の文 | 事実の誤り。「今の backend は、要求のヘッダのうち、Content-Type、Cookie、CSRF の対策のヘッダ、Accept と、Origin と、Access-Control-Request- で始まるヘッダのほかを、答えを決めるのに読まない」と書くが、backend は、Google と GitHub のログインの開始と戻り先の操作で、要求のヘッダ Host も読む。設定 App.APIBaseURL が空のときは、Host から、Google と GitHub に渡す戻り先の URL を作る(backend/internal/httpapi/auth.go 251-254行・266-276行、auth_test.go 996-1017行)。ブラウザは Host を宛先から付け、画面のコードは Host を変えられないので、同じ宛先に送れば Host も同じになり、利用者に見える動きは変わらない。しかし、文のとおりに読むと、Host は「同じ要求」の外で、backend が読まないヘッダになる。design が開発のときの要求の通り道(開発のサーバーが要求を backend へ取り次ぐ作りなど)を変えると、Host が変わり、手元で Google と GitHub のログインの戻り先が変わることを、この文からは見つけられない | 理由の文の読むヘッダに Host を足し、Host はブラウザが宛先から付けるので、同じ宛先に送れば同じになることを書く。たとえば「今の backend は、…Accept と、ブラウザが宛先から付けるヘッダ Host と、…のほかを読まない。Host は、Google と GitHub のログインで戻り先の URL を作るのに読む。画面が同じ宛先に送れば、Host も同じになる」 |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 2回目 / 高0 中1 低0

## サイクル3 往復3(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 「この spec が前提にしていること」の1つ目(要件に部品と道具の名前を書く理由の文を、所有者が要件の承認で替える先を承認するという文に直した): Issue #1110 の「決めた方式」の3つ目の文と同じことを言っているかを確かめた。「承認するときに」「名前を書」「前提」で requirements.md を検索し、この文を指す箇所が無いこと、要件3・6・14などの「所有者は、この要件を承認するときに、…を承認する」の文と食い違わないことを見た
- requirements.md 要件1の受入基準2の1つ目(R3-2-1 の直し。backend が読むヘッダに Host を足し、Host を読む理由と、同じ宛先なら同じになることを書いた): backend の *.go を `Header.Get` `Header.Values` `Header[` `.Host` `X-Forwarded` `r.TLS` `RemoteAddr` で検索し直し、Host を読む箇所の全部を開いた。今の画面の要求の宛先(frontend/.env.development、.env.production、src/lib/baseApiClient.ts)も見た。要件6の受入基準3(fetch で作る共通の部品)と組にした
- requirements.md 要件14の受入基準5(1つ目の文を、openapi.yaml を変えた PR は、作り直していない型と関数が残っているあいだはマージされない、に言い直した): 言い直しの前後で、当てはまる PR(openapi.yaml を変えた PR)と止める条件が同じかを見た。「マージ」「openapi.yaml」で要件14を検索し、受入基準6・8と組にした

### 実ファイルで確かめた文

- 要件1の2の1つ目「今の backend は、要求のヘッダのうち、Content-Type、Cookie、CSRF の対策のヘッダ、Accept と、Host と、Origin と、Access-Control-Request- で始まるヘッダのほかを、答えを決めるのに読まない」: backend の *.go の検索結果のうち、要求のヘッダを読むのは backend/internal/httpapi/auth.go 274行(Host と Accept)、middleware/cors.go 36行・43行・53行・67行・85行(Origin、Access-Control-Request-*、Host)、middleware/csrf.go 35行(X-XSRF-TOKEN)だけだった。users.go 93行の Content-Type は multipart の部分のヘッダである / 合っていた
- 要件1の2の1つ目「backend は、Host を、Google と GitHub のログインで戻り先の URL を作るのに読む」: backend/internal/httpapi/auth.go 248-255行(設定 App.APIBaseURL が空のとき、Host から戻り先の URL を作る)、266-277行(StartOidcAuthorization と HandleOidcCallback と ExportResume の操作で Host を context に入れる) / 合っていた(ただし、backend は、Host を CORS の判定でも読む。middleware/cors.go 72-87行の sameOrigin は、Origin と Host を比べ、同じ送り元の要求を CORS の判定から外す。文は「〜にだけ読む」とは書いていないので食い違いではない。R3-3-1 に書いた)
- 要件1の2の1つ目「Host は、ブラウザが宛先から付けるので、画面が同じ宛先に送れば今と同じになる」: frontend/.env.development 3行(`http://localhost:8080/api/`)、frontend/.env.production 3行、frontend/src/lib/baseApiClient.ts 8行(axios の baseURL に VITE_API_URL を使う)。今の画面は、開発のときも、開発のサーバーを通さず backend に直に送っている。frontend の設定に要求を取り次ぐ設定(proxy)は無い / 合っていた
- 前提の1つ目「Issue #1110 の『決めた方式』で、所有者が、要件の承認で替える先の部品と道具を承認すると決めた」: gh issue view 1110 の本文の「決めた方式」の3つ目 / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 1.2 の1つ目(Host) と 6.3 の2つ目 | Claude が fetch で共通の部品を作り、利用者が Google のログインのボタンを押して、画面が backend のログインの開始の操作に移る | 1.2: 今と同じ宛先に送るので、Host は今と同じになり、戻り先の URL も今と同じになる / 6.3: fetch で作る。Host はブラウザが付け、fetch からは変えられない / 両立する | 要らない |
| 14.5 と 14.8 | backend の PR が openapi.yaml に API を1つ足し、orval で作り直していない | 14.5: 作り直すまでマージされない / 14.8: 作ったファイルは lint と書式の確認から外すが、14.5 の検査からは外さない / 両立する | 要らない |
| 14.5 と 14.6 | Claude が、openapi.yaml の定義が backend の実際の答えと食い違うと気づき、定義を直さずに止まる | 14.5: openapi.yaml を変えていないので、この受入基準は当てはまらない。作った型と関数は今の定義と合っている / 14.6: 定義を直さずに所有者に報告する / 両立する | 要らない |

### 申告

この往復の差分の中に、新しく申告するものは無い。差分は、前の往復の指摘 R3-2-1 の直しと、中身の変わらない言い直し2つである。

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R3-3-1 | 低 | requirements.md 要件1の受入基準2の1つ目の理由の文 | 「backend は、Host を、Google と GitHub のログインで戻り先の URL を作るのに読む」と書くが、backend は、Host を CORS の判定でも読む(backend/internal/httpapi/middleware/cors.go 72-87行。Origin と Host を比べ、同じ送り元の要求を CORS の判定から外す)。文は「〜にだけ読む」とは書いておらず、受入基準の決めごと(同じ宛先に送れば Host も同じになる)はどちらの読み方にも当てはまるので、実装は変わらない。前の往復の R3-2-1 の直し方の案が、この使い道を挙げていなかった | 直すなら、「backend は、Host を、Google と GitHub のログインで戻り先の URL を作るのと、Origin と比べて同じ送り元の要求かを決めるのに読む」とする |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 3回で収束 / 未解決: 0件

## サイクル4 往復1(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 「元の要望」の「決めた方式」の最後の箇条(新しい): `gh issue view 1110` の本文の「決めた方式」の最後の箇条と1字ずつ比べた。同じだった
- requirements.md 「範囲」の「この spec で決めること」(7つを8つにし、不具合の分け方を足した): 箇条の数を数えた(8つ)
- requirements.md 要件1の受入基準1の最後の段落(良い結果を生む元に、要件15の直しを足した): 要件15の受入基準2の「直した不具合は、要件1の受入基準1の今より良い結果に当たる」と組にした
- requirements.md 要件15(新しい): 「今と同じ」「止まり」「報告」「部品を新しく入れない」「テスト」で requirements.md を検索した。要件15の直しは利用者に見える動きを変えるので、今と同じに動くと決めた要件1の受入基準2から7と受入基準10、変わった動きの扱いを決めた受入基準11、確かめ方を決めた受入基準8と組にした。要件15の受入基準3の「起票して作業を続ける」を、止まって所有者に報告すると決めた要件6の受入基準5、要件8の受入基準1、要件13の受入基準2、要件14の受入基準6と組にした。直したことを確かめるテストを、テストの中身を減らさないと決めた要件8の受入基準4と組にした。要件15の受入基準1の2つ目(`frontend/` の下だけ)を、`frontend/` の外の文書を書き換える要件11と組にした
- 差分の外の受入基準どうしの組は作らなかった(rules/requirements.md の観点6のとおり)

### 実ファイルで確かめた文

- 要件15の受入基準3「Issue を起票する決まりに従って起票し」: .claude/skills/file-issue/SKILL.md 3行・9行・13行(作業中に見つけた問題の起票にも使う決まりで、起票の前に案を所有者に見せて了承を得る) / 合っていた(この決まりに従うと、Claude は起票の前に所有者の了承を待つ。受入基準3の「起票したあとも、入れ替えの作業を続ける」は、了承を得て起票したあとのことなので、食い違わない)
- 「元の要望」の「決めた方式」の最後の箇条: `gh issue view 1110` の本文の「決めた方式」の最後の箇条 / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 15.2 と 1.10(と 1.8 の1つ目) | Claude が react-dropzone を消す前に、バックアップの戻しの欄が受け付けるファイルの種類の設定を読み、仮に、JSON のほかのファイルも受け付ける誤りを見つける。1.10 のとおり、Claude は消す前のコードで「受け付けないファイルを選んだときの動き」のテストを書いてある | 15.2: コードを読むだけで原因が決まり、`frontend/` のその画面の中で直せ、今より悪くならず、backend に送る要求も Google Analytics に送る情報も変わらないので、入れ替えの PR の中で直す / 1.10: 消す前のコードで書いたテストが、消したあとも通る(今と同じに動く)。直すと、そのテストは通らない / 両立しない | 無い(R4-1-1) |
| 15.2 と 1.6 | Claude が2段階認証の番号の入力欄を自前で作る途中で、仮に、画面の幅が 600px 以上のときの枠の間隔の値が、狭いときの値と取り違えて書かれているのを、コードを読んで見つける | 15.2: 4つの条件を満たすので直す / 1.6: 枠の大きさと間隔は、600px の前とあとで今と同じに変わる。直すと今と違う間隔になる / 両立しない。1.11 は部品を上げたことと消したことで変わった動きだけを扱い、要件15の直しを扱わない | 無い(R4-1-1) |
| 15.3 と 14.6 | Claude が orval で作った型を使う画面のコードを書く途中で、`backend/api/openapi.yaml` の経歴書の一覧の答えの定義に、backend が実際に返す欄が1つ無いのを見つける | 15.3: 直すファイルが `backend/` の下なので、すぐ直せない不具合にあたる。Issue を起票し、その場では直さず、入れ替えの作業を続ける / 14.6: 定義を直さずに止まり、所有者に報告する / 止まるか続けるかで両立しない | 無い(R4-1-2) |
| 15.1 の4つ目 と 1.2 | Claude が要求を送る部品を書き換える途中で、仮に、利用者の設定の画面が保存の操作で同じ要求を2回送っているのを見つける | 15.1: 直すと backend に送る要求の回数が変わるので、4つ目を満たさず、すぐ直せない不具合として 15.3 で起票する / 1.2: 1つの操作で今と同じ回数だけ送る / 両立する | 要らない |
| 15.2 と 1.1 の最後の段落 | Claude が 15.1 の4つの条件を満たす不具合を直し、利用者に見える動きが今より良くなる | 15.2: 直して、直す前とあとの動きを PR の本文に書く / 1.1: 良い結果は要件15の直しで生じたものなら認める / 両立する | 要らない |
| 15.2 と 6.5 | Claude が、15.1 の4つの条件を満たす不具合を見つけるが、直す一番簡単な方法が部品を1つ入れることである | 15.2: 入れ替えの PR の中で直す / 6.5: 受入基準1の部品のほかに画面の部品を新しく入れない / 部品を入れずに直せれば両立する。部品を入れずに直せないときに、すぐ直せない不具合として起票するかが書かれていない | 無い(R4-1-3) |
| 15.2 と 8.4 | Claude が 15.2 で不具合を直し、直す前の動きを確かめていた単体のテストの確認の文の期待する値を、直したあとの動きに書き換える | 15.2: 直したことを確かめるテストを同じ PR に入れる / 8.4: 確認の文を消さない。期待する値を書き換えることは禁じていない / 両立する(ただし、確認役が 1.8 の1つ目の「入れ替えのあとも通る」と読み違えないように書くことは R4-1-1 の直しに含める) | 要らない |
| 15.1 の2つ目 と 11.1 | Claude が要件11で README の道具の名前を書き換える途中で、同じ README の手順の誤りを見つける | 15.1: 直すファイルが `frontend/` の外なので、すぐ直せない不具合として起票する / 11.1: README の道具の名前を書き換える / 両立する(11.1 は道具の名前だけを書き換え、手順の誤りの直しは求めない) | 要らない |

### 申告

**1. すぐ直せる不具合を、4つの条件をすべて満たすものに限った** — 要件15の受入基準1

- Issue の記載: あり。「決めた方式」の最後の箇条は「すぐ直せるもの」と「調べる必要があるものや直す範囲が広いもののように、すぐ直せないもの」に分ける。何が「すぐ直せる」かの決め方は書いていない
- 決めたこと: 4つの条件をすべて満たすものだけを、すぐ直せる不具合にした。1つ目はコードを読むだけで原因が決まること、2つ目は直すファイルが `frontend/` の下だけであること、3つ目は不具合が起きる画面のコードとそのテストの中で済むこと、4つ目は今より悪くならず、backend に送る要求と Google Analytics に送る情報を変えないこと
- 他にありえた選択肢: (a) `frontend/` の外でも、この入れ替えの PR がもともと書き換える文書(README、`doc/` の設計図、`.kiro/steering/`)の誤りは、すぐ直せるものに入れる。(b) backend に送る要求の誤り(同じ要求を2回送るなど)も、`frontend/` の中で直せるなら、すぐ直せるものに入れる。(c) 共通の部品の誤りのように、直すと複数の画面の動きが変わるものも、直す行が少なければ、すぐ直せるものに入れる
- 外れていた場合: 所有者が入れ替えの PR の中で直してほしかった不具合が、Issue になって残る。逆に (a) から (c) を入れると、入れ替えの PR が backend とのやり取りや文書の直しも含み、要件1の受入基準8の要求の記録の比べ方で、前とあとが違う理由を分けて示すことになる

**2. すぐ直せない不具合を起票したあと、止まらずに作業を続ける** — 要件15の受入基準3

- Issue の記載: あり。「Issue を起票し、その場では直さない」とだけ書き、作業を続けるか止まるかは書いていない
- 決めたこと: 起票したあとも、入れ替えの作業を続ける
- 他にありえた選択肢: 不具合が入れ替えの作業の前提に関わるとき(直さないと、入れ替えのあとの動きを今と比べられないときなど)は、止まって所有者に報告する
- 外れていた場合: 前提に関わる不具合を残したまま作業が進み、あとで作り直しになる。この選択肢は R4-1-2 の止まるか続けるかの食い違いと重なる

### 指摘

| ID | レベル | 該当箇所 | 内容 | 直し方の案 |
|---|---|---|---|---|
| R4-1-1 | 中 | requirements.md 要件15の受入基準1の4つ目と受入基準2 | 要件1の受入基準3から6と受入基準10は、入れ替えのあとの動きを「今と同じ」にすると決めている。今と違う動きを残してよいのは、受入基準11の、部品を上げたことか部品を消したことで変わった動きだけである。要件15の受入基準1の4つ目は、要件1の受入基準1の今より悪い結果と、受入基準2と受入基準7だけを除き、受入基準3から6と受入基準10を除いていない。そのため、たとえば2段階認証の入力欄の枠の間隔の誤り(1.6)や、消す部品が与えていた、受け付けないファイルを選んだときの動きの誤り(1.10)を見つけると、要件15は入れ替えの PR の中で直すと決め、要件1の受入基準6と受入基準10は今と同じに保つと決める。どちらに従うかは、どこにも書かれていない。受入基準10で消す前のコードで書いたテストと、受入基準8の1つ目で入れ替えのあとも通ると決めた単体のテストのうち、直す前の動きを確かめていたものを、直したあとの動きに書き換えてよいかも決まらない | 要件15の受入基準1の4つ目か受入基準2に、どちらに従うかを書く。案1: 「直しが要件1の受入基準3から6と受入基準10で今と同じに動くと決めた動きを変えるときも、Claude は、要件15で直してよい。Claude は、要件1の受入基準11と同じく、直す前とあとの動きを所有者に示し、その動きを確かめていたテストを直したあとの動きを確かめる形に書き直す。書き直したテストでも、要件8の受入基準4のとおり、確かめる中身を減らさない」。案2: 4つ目の条件に「要件1の受入基準3から6と受入基準10で今と同じに動くと決めた動きを変えない」を足し、その動きの不具合を、すぐ直せない不具合として起票する。Issue の「すぐ直せるものは直す」に近いのは案1である |
| R4-1-2 | 中 | requirements.md 要件15の受入基準3 | 要件15の受入基準3は、すぐ直せない不具合を起票し、その場では直さず、起票したあとも作業を続けると決める。要件14の受入基準6は、`backend/api/openapi.yaml` の定義が backend の実際の答えと食い違うと分かったときに、定義を直さずに止まり、所有者に報告すると決める。この食い違いは、`backend/` の下のファイルの不具合なので、要件15の受入基準1の2つ目を満たさず、すぐ直せない不具合にもあたる。この場面で、Claude が止まるのか、起票して続けるのかが決まらない。要件13の受入基準2(配信の形を変えるべきだと分かったとき)と要件8の受入基準1(割合が下限に届かないとき)も止まって報告すると決めており、その原因が不具合のときに同じことが起きる | 要件15の受入基準3に、ほかの要件が止まって所有者に報告すると決めた場面では、その要件に従うことを書く。たとえば「ただし、要件8の受入基準1、要件13の受入基準2、要件14の受入基準6のように、ほかの要件が、止まって所有者に報告すると決めた場面では、Claude は、その要件のとおりに止まって報告する。Claude は、所有者が起票すると決めたときに起票する」 |
| R4-1-3 | 低 | requirements.md 要件15の受入基準1 | 4つの条件は、直すのに部品が要るかを扱わない。直すのに新しい部品が要る不具合は、要件6の受入基準5で部品を入れられないので入れ替えの PR の中で直せないが、すぐ直せない不具合として起票するのか、要件6の受入基準5のとおり止まって報告するのかが書かれていない。直すのに部品が要る不具合を「すぐ直せる」と読む Claude は少ないので、実装への影響は小さい | 直すなら、受入基準1の3つ目に「部品を新しく入れずに直せる」を足す |
| R4-1-4 | 低 | requirements.md 要件15の受入基準2 | 「見つけたときに作っている入れ替えの PR の中で直す」と書くが、Claude は design で、要件1の受入基準10の一覧と要件7の受入基準5の一覧を作るために、PR を作る前に画面のコードを広く読む。そのときに見つけたすぐ直せる不具合は、作っている PR が無いので、どの PR で直すかが決まらない。design に書いて、あとの PR で直すと読むのが自然なので、実装への影響は小さい | 直すなら、「PR を作る前に見つけたときは、Claude は、その不具合を design に書き、その画面のコードを書き換える PR の中で直す」を足す |

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 1回目 / 高0 中2 低2

## サイクル4 往復2(2026-12-06)

### 審査の範囲

範囲: 差分

- requirements.md 要件15の受入基準3(新しい): R4-1-1 の直し。「今と同じ」「受入基準10」「受入基準11」「書き直」で requirements.md を検索した。今と同じに動くと決めた要件1の受入基準3から6と受入基準10、変わった動きの扱いを決めた受入基準11、単体のテストを入れ替えのあとも通すと決めた受入基準8の1つ目、テストの中身を減らさないと決めた要件8の受入基準4、すぐ直せる不具合の4つの条件を決めた要件15の受入基準1と組にした
- requirements.md 要件15の受入基準4(前の受入基準3に、止まって報告する場面のただし書きを足した): R4-1-2 の直し。「止ま」「報告」で requirements.md を検索した。止まって所有者に報告すると決めた要件6の受入基準5、要件8の受入基準1、要件13の受入基準2、要件14の受入基準6と、報告するが止まるとは書いていない要件1の受入基準9と受入基準11と組にした
- 所有者の指示のとおり、差分の外の行は指摘の対象にしなかった。差分の外の受入基準どうしの組は作らなかった(rules/requirements.md の観点6のとおり)

### 実ファイルで確かめた文

- 要件15の受入基準3「所有者が、Issue #1110 の「決めた方式」で、すぐ直せる不具合を入れ替えの PR の中で直すと決めた」: `gh issue view 1110` の本文の「決めた方式」の最後の箇条 / 合っていた
- 要件15の受入基準4「Issue を起票する決まりに従って起票し」と「Issue を起票するかは、報告を読んだ所有者が決める」: .claude/skills/file-issue/SKILL.md 3行・9行・13行(作業中に見つけた問題の起票にも使い、起票の前に案を所有者に見せて了承を得る) / 合っていた(所有者が起票を決める点も、この決まりと食い違わない)
- 要件15の受入基準4「`backend/api/openapi.yaml` の定義」: backend/api/openapi.yaml が在ることを確かめた / 合っていた

### 同じ場面に当てはまる受入基準の組

| 受入基準の組 | どちらも当てはまる場面 | それぞれのとおりにした結果 | どちらに従うかが書かれた箇所 |
|---|---|---|---|
| 15.3 と 1.6 | Claude が2段階認証の番号の入力欄を自前で作る途中で、仮に、画面の幅が 600px 以上のときの枠の間隔の値が、狭いときの値と取り違えて書かれているのを、コードを読んで見つける | 15.3: 4つの条件を満たすので、入れ替えの PR の中で直し、前とあとの動きを所有者に示し、間隔を確かめていたテストを直したあとの値を確かめる形に書き直す / 1.6: 枠の間隔は今と同じに変わる / 両立しない | 要件15の受入基準3「そのときも、Claude は、受入基準2のとおり…直す」(R4-1-1 の指摘は埋まった) |
| 15.3 と 1.10(と 1.8 の1つ目) | Claude が react-dropzone を消す前に、仮に、バックアップの戻しの欄が JSON のほかのファイルも受け付ける誤りを見つける。1.10 のとおり、消す前のコードで「受け付けないファイルを選んだときの動き」のテストを書いてある | 15.3: 直し、消す前のコードで書いたテストを、直したあとの動きを確かめる形に書き直す / 1.10: 消す前のコードで書いたテストが、消したあとも通る / 両立しない | 要件15の受入基準3「直す前の動きを確かめていたテストを、直したあとの動きを確かめる形に書き直す」。1.8 の1つ目は「入れ替えのあとも通る」だけを求め、書き直したテストはあとで通るので、1.8 とも食い違わない |
| 15.3 と 8.4 | Claude が 15.3 で、直す前の動きを確かめていた単体のテストの確認の文の期待する値を、直したあとの値に書き換える | 15.3: 書き直したテストでも確かめる中身を減らさない / 8.4: 確認の文を消さない。期待する値の書き換えは禁じていない / 両立する | 要らない |
| 15.3 と 1.11 | 同じ PR で、Claude が部品を上げたことで 1.6 の動きが変わり、同じ入力欄で 15.1 の4つの条件を満たす不具合も直す | 15.3: 前とあとの動きを並べて所有者に示し、テストを書き直す / 1.11: 前とあとの動きを並べて所有者に示し、テストを書き直す / 両立する(どちらも同じ扱いで、変わった元ごとに示せる) | 要らない |
| 15.3 と 1.2、1.7 | Claude が、仮に、問い合わせの画面が送信の操作で同じ要求を2回送っている不具合を見つける | 15.3: 15.1 の4つ目の条件を満たさないので、15.3 の扱いに入らない。15.4 で起票する / 1.2: 今と同じ回数を送る / 両立する | 要らない(15.3 は受入基準3から6と受入基準10だけを挙げ、1.2 と 1.7 を挙げない) |
| 15.4 と 14.6 | Claude が orval で作った型を使う画面のコードを書く途中で、`backend/api/openapi.yaml` の経歴書の一覧の答えの定義に、backend が実際に返す欄が1つ無いのを見つける | 15.4: 直すファイルが `backend/` の下なのですぐ直せない不具合だが、ほかの要件が止まって報告すると決めた場面なので、その要件のとおりに止まって報告する / 14.6: 定義を直さずに止まり、所有者に報告する / 両立する | 要件15の受入基準4のただし書き(R4-1-2 の指摘は埋まった) |
| 15.4 と 8.1 | Claude が、仮に、ある画面のコードの不具合で単体のテストの一部が流れず、割合が下限に届かないのを見つける | 15.4: 止まって報告する場面なので、止まって報告する / 8.1: 下限を下げず、報告して止まる / 両立する | 要件15の受入基準4のただし書き |
| 15.4 と 13.2 | Claude が、仮に、組み立てたファイルの置き方の不具合を直すには配信の形を変えるべきだと分かる | 15.4: 止まって報告する / 13.2: 配信の形を変えずに止まり、報告する / 両立する | 要件15の受入基準4のただし書き |
| 15.4 と 6.5 | Claude が、仮に、すぐ直せない不具合を直すには部品が要ると分かる | 15.4: 起票し、その場では直さない。部品は入れないので、6.5 の止まる場面には当たらない / 6.5: 自前で作る途中で部品を入れないと作れないと分かったときに止まる / 両立する(不具合の直しはその場で行わないので、部品を入れる場面が生じない) | 要らない |
| 15.4 と 1.9、1.11 | Claude が、部品を消すと悪い結果になる動きの元が、部品の不具合だと分かる | 15.4: 1.9 と 1.11 は「止まる」と決めていないので、ただし書きの場面に入らず、すぐ直せない不具合として起票して作業を続ける / 1.9: その部品を消さず、所有者に報告する。1.11: 今の動きに戻し、所有者に決めてもらう / 両立する(起票と報告の両方ができ、どちらも作業を止めることを求めない) | 要らない |

### 申告

**1. 今と同じに動くと決めた動きの不具合も、入れ替えの PR の中で直す** — 要件15の受入基準3

- Issue の記載: あり。「決めた方式」の最後の箇条は、すぐ直せるものを入れ替えの PR の中で直すと決める。「決めた方式」の4つ目の箇条は、今より良くなる入れ替えを許す。今と同じに動くと決めた動きを直してよいかは書いていない
- 決めたこと: 要件1の受入基準3から6と受入基準10で今と同じに動くと決めた動きも、すぐ直せる不具合なら直し、前とあとの動きを所有者に示し、テストを直したあとの動きを確かめる形に書き直す
- 他にありえた選択肢: その動きの不具合を、すぐ直せない不具合として起票し、入れ替えでは今と同じに保つ(R4-1-1 の案2)
- 外れていた場合: 入れ替えの PR が、今と同じに保つと決めた動き(トークンを取り直す動き、エラーのときの動き、保存するファイルの名前、2段階認証の入力欄、消す部品が与えていた動き)を変え、所有者が前とあとの動きを PR の本文で読んで、望まない直しを戻すことになる

### 指摘

指摘は無い。

### 前の段階への指摘

前の段階が無いため、書かない。

- 往復: 2回で収束 / 未解決: 0件
