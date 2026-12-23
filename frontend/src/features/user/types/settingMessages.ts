export interface CredentialStatus {
    label: string;
    /** 「こちら」の部分が、linkTo の画面へのリンクになる */
    navigationMessage: string;
    isWarning: boolean;
    linkTo: "changePassword" | "setEmail";
}

export interface SettingMessages {
    /** パスワードとメールアドレスの状態。伝えることが無ければ null */
    credentialStatus: CredentialStatus | null;
    /** 外部連携を解除できない理由。解除できるなら null */
    providerMessage: string | null;
    /** 最後のパスキーを削除できない理由。削除できるなら null */
    passkeyMessage: string | null;
}
