export const toastMessage = {
    unauthorized: "ログインセッションの有効期限が切れました。もう一度ログインしてください。",
    serverError: "システムエラーが発生しました。時間をおいて再度お試しください。",
    forbidden: "操作を受け付けられませんでした。ページを再読み込みして、もう一度お試しください。",
    pdfSettingsSaveFailed: "PDFの設定を保存できませんでした。時間をおいて、もう一度設定を変更してください。",
} as const;

export const passkeyMessage = {
    unsupported: "お使いの端末またはブラウザは、パスキーに対応していません。",
    loginFailed: "パスキーでログインできませんでした。もう一度お試しください。",
    registrationFailed: "パスキーを登録できませんでした。もう一度お試しください。",
    registered: "パスキーを登録しました。",
    registeredNeedsLogin: "パスキーを登録しました。ログインしてください。",
    invalidEnrollmentLink: "再登録リンクが無効または期限切れです。もう一度最初からお試しください。",
    /** backend がパスキーでのログインを求めるときに返す文言と同じ。ログイン画面の URL の error に入って届く */
    adminNeedsPasskeyLogin: "管理者は、パスキーでログインしてください。",
    reauthenticationFailed: "本人確認ができませんでした。もう一度お試しください。",
    /** backend が本人確認を求めるときに 403 で返す文言と同じ */
    reauthenticationRequired: "もう一度本人確認をしてください。",
} as const;
