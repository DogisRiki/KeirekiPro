# 設定項目ごとに依頼する操作

見出しの後ろの名前は、`setup.sh status` の「次:」に表示される名前である。`guard` と `context7` のほかの設定項目では、最後に「完了したら『完了しました』と入力してください」と書く。

## Claude の設定を守るプログラムをインストールする(`guard`)

このプログラムが無い PC では、フックが、Claude に届く前に依頼を止め、実行するコマンドを画面に表示する。`/setup` が Claude に届いたあとに `guard` が未完了のときは、次の操作を依頼する。

1. Windows では、スタートメニューの「Git Bash」を右クリックし、「管理者として実行」を押す。macOS と Linux では、ターミナルを開く
2. 次のコマンドを実行する。`<フォルダのパス>` には、元のリポジトリのフォルダの絶対のパスを Claude が書く。Windows では `C:/…` の形にする
   - Windows: `cd "<フォルダのパス>" && git fetch origin && bash .claude/scripts/gate-guard/install-launcher.sh install`
   - macOS と Linux: `cd "<フォルダのパス>" && git fetch origin && sudo bash .claude/scripts/gate-guard/install-launcher.sh install`
3. 「起動の部品を置きました」と表示されれば完了である。「書き込めませんでした」と表示されたら、管理者として開いていないので、1から再実行する
4. 完了したら、「完了しました」と入力する

## bot の PAT を入力する(`github`)

1. ターミナルを開き、「コマンド:」の行を実行する
2. gh がほかのアカウントでログインしていると、ログアウトするかを確認される。`y` を入力して Enter を押す。このリポジトリでは、自分のアカウントで gh にログインしない
3. 所有者から受け取った bot の PAT を貼り付けて Enter を押す。貼り付けた文字は画面に表示されない
4. 「設定が完了しました」と表示されれば完了である

「PAT を安全に保存できなかった」と表示されたと言われたら、OS の資格情報の保存先が動いていない。Linux では、gnome-keyring などを起動してから、同じコマンドを再実行するよう依頼する。

## Context7 の API キーを入力する(`context7`)

1. <https://context7.com/dashboard> を開いてサインインし、API キーを作成してコピーする
2. ターミナルを開き、「コマンド:」の行を実行して、API キーを貼り付けて Enter を押す。貼り付けた文字は画面に表示されない
3. 「保存しました」と表示されたら、Claude デスクトップアプリを終了して開き直し、もう一度 `/setup` と入力する

## LocalStack の認証トークンを入力する(`localstack`)

1. <https://app.localstack.cloud/sign-up> でアカウントを作成する。プランは、無料の「Hobby」を選ぶ
2. <https://app.localstack.cloud/workspace/auth-tokens> を開き、認証トークンをコピーする
3. ターミナルを開き、「コマンド:」の行を実行して、認証トークンを貼り付けて Enter を押す。貼り付けた文字は画面に表示されない
4. 「保存しました」と表示されれば完了である

## Google のログインを登録する(`google`)

Claude は、`docker/README.md` の「1. クライアントID / クライアントシークレットの取得」を読み、「Google の開発用の登録」の手順を、リンクとボタンの名前と入力する値を含めて全部書く。

- リダイレクトURIは、`git config keirekipro.parallelSlots`(出力が無ければ1)の数を読み、登録するものをすべて、1行に1つずつ書く
- 手順の最後に、クライアントIDとクライアントシークレットの画面を開いたまま、ターミナルで「コマンド:」の行を実行し、順に貼り付けるよう書く。クライアントシークレットは、その画面でしか表示されない。「保存しました」と表示されれば完了である
- 「対象」が左のメニューに見つからないと言われたら、画面の上でプロジェクト「KeirekiPro Dev」を選ぶよう書く

## GitHub のログインを登録する(`github-login`)

`google` と同じ進め方で、`docker/README.md` の「GitHub の開発用の登録」の手順を書く。登録は、参加する人の自分のアカウントで行う。
