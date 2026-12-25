# メールの正解のファイル

このフォルダの `account-exists` `admin-granted` `admin-revoked` `email-not-settable` `email-verification` `passkey-deleted` `passkey-enrollment` `passkey-registered` `password-reset` `two-factor-auth` `user-registered` のファイルの作り方は、`../../mail_test.go` の先頭の説明に書いた。
この README は、退会の完了のメールの `user-deleted` のファイルだけを説明する。

## 退会の完了のメール

Claude は、2026-11-13 に、確認の済んだメールアドレス `cap-mail@example.com` と名前 `退会太郎` を持つユーザーを、Java で書いた前の backend の `DELETE /api/users/me` で退会させた。
Java の backend は、Go の backend に置き換えたあと、Issue #445 の作業で消した。

- `user-deleted.json`: 退会のリクエストへのレスポンスと、開発環境の LocalStack の SES が受けたメールの記録(`/_aws/ses` のレスポンスのうち、宛先がこのユーザーのもの)
- `user-deleted.txt`: そのメールの件名と本文。1行目が件名で、空の行を1つはさんで、3行目から最後までが本文である。本文の最後の改行も本文に含まれる
- `user-deleted.values.json`: Java の backend がそのメールに差し込んだ、宛先と名前。ほかの4種類のメールの `<種類>.values.json` と同じ形である

Java の backend が本文に差し込んだサイトの名前は `KeirekiPro`、サイトの URL は `https://app.keirekipro.click` で、`app.json` の値である。
