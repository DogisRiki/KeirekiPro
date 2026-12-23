/**
 * ログインしていない利用者がパスキーを登録する画面に、画面の移動の state で渡す値。
 * トークンが URL とアクセス解析に残らないように、パスに入れない
 */
export interface PasskeyRegistrationState {
    token: string;
    /** passwordReset: 再設定を終えた利用者への案内、admin: 登録を終えるまでログインできない管理者 */
    reason: "passwordReset" | "admin";
}
