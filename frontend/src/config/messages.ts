/**
 * トーストで使う固定メッセージ
 */
export const toastMessage = {
    unauthorized: "ログインセッションの有効期限が切れました。もう一度ログインしてください。",
    serverError: "システムエラーが発生しました。時間をおいて再度お試しください。",
    forbidden: "操作を受け付けられませんでした。ページを再読み込みして、もう一度お試しください。",
} as const;
