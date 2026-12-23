import { Box, Typography } from "@mui/material";
import { useState } from "react";

import { Button } from "@/components/ui";
import { AuthCard, AuthCardLines, RequestPasswordResetForm } from "@/features/auth";

export interface RequestMailCardProps {
    title: string;
    lines: string[];
    /** 受け付けが済んだときだけ onAccepted を呼ぶ */
    onRequest: (email: string, onAccepted: () => void) => void;
    loading: boolean;
}

export const RequestMailCard = ({ title, lines, onRequest, loading }: RequestMailCardProps) => {
    const [email, setEmail] = useState("");
    const [sentTo, setSentTo] = useState<string | null>(null);

    if (sentTo !== null) {
        return (
            <AuthCard title="メールをご確認ください" showBackToLogin>
                {/* アカウントの有無を見分けられないように、どちらのときも同じ文を出す */}
                <AuthCardLines
                    lines={["ご登録がある場合、次の宛先にメールが届きます。", "メールの案内に沿って進めてください。"]}
                />
                <Typography variant="body1" sx={{ my: 3, fontWeight: "bold", overflowWrap: "anywhere" }}>
                    {sentTo}
                </Typography>
                {/* backend は、同じ宛先への1分以内の再送信を、メールを送らずに受け付ける */}
                <AuthCardLines
                    lines={[
                        "届かない場合は、迷惑メールフォルダをご確認ください。",
                        "再送信する場合は、1分以上たってからお試しください。",
                    ]}
                />
                <Box sx={{ mt: 4 }}>
                    <Button
                        onClick={() => {
                            setEmail("");
                            setSentTo(null);
                        }}
                    >
                        メールアドレスの入力に戻る
                    </Button>
                </Box>
            </AuthCard>
        );
    }

    return (
        <AuthCard title={title} lines={lines} showBackToLogin>
            <RequestPasswordResetForm
                email={email}
                onEmailChange={setEmail}
                onSubmit={() => onRequest(email, () => setSentTo(email))}
                loading={loading}
            />
        </AuthCard>
    );
};
