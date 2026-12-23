import { RequestMailCard, useRequestPasswordReset } from "@/features/auth";

export const RequestPasswordResetContainer = () => {
    const requestResetMutation = useRequestPasswordReset();

    return (
        <RequestMailCard
            title="パスワードリセット"
            lines={[
                "ご登録されているメールアドレスを入力してください。",
                "パスワードリセットのためのメールを送信します。",
            ]}
            onRequest={(email, onAccepted) => requestResetMutation.mutate({ email }, { onSuccess: onAccepted })}
            loading={requestResetMutation.isPending}
        />
    );
};
