import { Alert, Box, Typography } from "@mui/material";

import { Button } from "@/components/ui";
import { useSendEmailVerification } from "@/features/user";

export interface EmailVerificationStatusProps {
    email: string | null;
    emailVerified: boolean;
    pendingEmail: string | null;
}

export const EmailVerificationStatus = ({ email, emailVerified, pendingEmail }: EmailVerificationStatusProps) => {
    const sendEmailVerificationMutation = useSendEmailVerification();

    const awaitingEmail = pendingEmail ?? (!emailVerified ? email : null);
    if (!awaitingEmail) return null;

    return (
        <Box sx={{ mb: 4 }}>
            <Alert severity="warning" sx={{ textAlign: "left" }}>
                <Typography variant="body2">確認待ちのメールアドレス: {awaitingEmail}</Typography>
                <Typography variant="body2">
                    確認のメールの中のリンクを押すと、メールアドレスの確認が済みます。
                </Typography>
                <Button
                    sx={{ mt: 1 }}
                    onClick={() => sendEmailVerificationMutation.mutate()}
                    disabled={sendEmailVerificationMutation.isPending}
                >
                    確認のメールを送る
                </Button>
            </Alert>
        </Box>
    );
};
