import { Alert, Box, FormGroup } from "@mui/material";
import { useState } from "react";

import { Link } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { ConsentCheckboxes, isConsentGiven, NO_CONSENT, SocialButtons } from "@/features/auth";
import type { AuthProvider } from "@/types";

export interface OidcRegisterFormProps {
    onSelect: (provider: AuthProvider) => void;
    loading?: boolean;
}

/**
 * パスキーを使えない端末での新規登録。メールアドレスで登録するとログインできなくなるので、メールアドレスの欄を出さない
 */
export const OidcRegisterForm = ({ onSelect, loading = false }: OidcRegisterFormProps) => {
    const [consent, setConsent] = useState(NO_CONSENT);

    return (
        <>
            <Alert severity="warning" sx={{ textAlign: "left", my: 2 }}>
                {passkeyMessage.unsupported}GoogleまたはGitHubのアカウントで登録してください。
            </Alert>
            <FormGroup sx={{ mt: 1 }}>
                <ConsentCheckboxes consent={consent} onChange={setConsent} />
            </FormGroup>
            <Box sx={{ display: "flex", flexDirection: "column", alignItems: "center", mt: 2 }}>
                <SocialButtons action="登録" onSelect={onSelect} disabled={!isConsentGiven(consent) || loading} />
                <Link to={paths.login} variant="body2">
                    アカウントをお持ちの方はこちら
                </Link>
            </Box>
        </>
    );
};
