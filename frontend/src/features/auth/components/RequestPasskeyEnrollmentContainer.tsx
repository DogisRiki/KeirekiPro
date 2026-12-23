import { RequestMailCard, useRequestPasskeyEnrollment } from "@/features/auth";

export const RequestPasskeyEnrollmentContainer = () => {
    const requestMutation = useRequestPasskeyEnrollment();

    return (
        <RequestMailCard
            title="パスキーの再登録"
            lines={[
                "ご登録されているメールアドレスを入力してください。",
                "パスキーを再登録するためのメールを送信します。",
            ]}
            onRequest={(email, onAccepted) => requestMutation.mutate({ email }, { onSuccess: onAccepted })}
            loading={requestMutation.isPending}
        />
    );
};
