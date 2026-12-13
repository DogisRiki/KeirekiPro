import { Alert, Typography } from "@mui/material";

import { Button } from "@/components/ui";

export interface EmailVerificationNoticeProps {
    onSend: () => void;
    loading?: boolean;
}

/**
 * ログインの画面に出す、確認がまだであることの文とボタン
 */
export const EmailVerificationNotice = ({ onSend, loading = false }: EmailVerificationNoticeProps) => (
    <Alert severity="warning" sx={{ mb: 3, textAlign: "left" }}>
        <Typography variant="body2">メールアドレスの確認が済んでいません。</Typography>
        <Typography variant="body2">
            確認のメールを送り、メールの中のリンクを押して、メールアドレスの確認を済ませてください。
        </Typography>
        <Button sx={{ mt: 1 }} onClick={onSend} disabled={loading}>
            確認のメールを送る
        </Button>
    </Alert>
);
