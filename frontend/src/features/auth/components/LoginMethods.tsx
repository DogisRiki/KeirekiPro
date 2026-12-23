import KeyIcon from "@mui/icons-material/Key";
import { Box, Link as MuiLink, Typography } from "@mui/material";

import { Button, Link } from "@/components/ui";
import { passkeyMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import { SocialButtons } from "@/features/auth";
import type { AuthProvider } from "@/types";

export interface LoginMethodsProps {
    passkeySupported: boolean;
    onPasskeyLogin: () => void;
    onOidcLogin: (provider: AuthProvider) => void;
    onUsePassword: () => void;
    loading?: boolean;
}

export const LoginMethods = ({
    passkeySupported,
    onPasskeyLogin,
    onOidcLogin,
    onUsePassword,
    loading = false,
}: LoginMethodsProps) => (
    <Box sx={{ display: "flex", flexDirection: "column", alignItems: "center", mt: 3 }}>
        <Button
            startIcon={<KeyIcon />}
            sx={{ width: "240px", mb: passkeySupported ? 2 : 0.5 }}
            onClick={onPasskeyLogin}
            disabled={!passkeySupported || loading}
        >
            パスキーでログイン
        </Button>
        {!passkeySupported && (
            <Typography variant="caption" color="text.secondary" sx={{ mb: 2 }}>
                {passkeyMessage.unsupported}
            </Typography>
        )}
        <SocialButtons action="ログイン" onSelect={onOidcLogin} />
        <MuiLink component="button" type="button" variant="body2" sx={{ mb: 1.5 }} onClick={onUsePassword}>
            パスワードでログイン
        </MuiLink>
        <Link to={paths.passkey.resetRequest} variant="body2" sx={{ mb: 1.5 }}>
            パスキーを使えなくなった方はこちら
        </Link>
        <Link to={paths.register} variant="body2">
            新規登録はこちら
        </Link>
    </Box>
);
