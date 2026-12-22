import { AuthCard, PasskeyRegistrationActions } from "@/features/auth";

export interface PasskeyInviteCardProps {
    onRegister: () => void;
    onSkip: () => void;
    loading?: boolean;
}

/**
 * パスワードを使っている利用者にパスキーの登録を勧める案内。登録しないで進める
 */
export const PasskeyInviteCard = ({ onRegister, onSkip, loading }: PasskeyInviteCardProps) => (
    <AuthCard
        title="パスキーの登録"
        lines={[
            "パスキーを登録すると、指紋認証や顔認証、",
            "端末のPINでログインできます。",
            "登録後、パスワードは削除されます。",
        ]}
    >
        <PasskeyRegistrationActions
            onRegister={onRegister}
            secondary={{ label: "あとで登録する", onClick: onSkip }}
            loading={loading}
        />
    </AuthCard>
);
