import { AuthCard, PasskeyRegistrationActions } from "@/features/auth";

export interface PasskeyInviteCardProps {
    onRegister: () => void;
    onSkip: () => void;
    loading?: boolean;
}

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
