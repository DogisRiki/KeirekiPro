import CancelIcon from "@mui/icons-material/Cancel";
import CheckCircleIcon from "@mui/icons-material/CheckCircle";
import { Box, Link as MuiLink, Typography } from "@mui/material";

import { Link } from "@/components/ui";
import { paths } from "@/config/paths";
import type { CredentialStatus } from "@/features/user";

export interface PasswordStatusBoxProps {
    status: CredentialStatus;
    onSetEmail: () => void;
}

export const PasswordStatusBox = ({ status, onSetEmail }: PasswordStatusBoxProps) => {
    // 「こちら」で分割してリンク挿入
    const [prefix, suffix] = status.navigationMessage.split("こちら");

    return (
        <Box
            sx={{
                display: "flex",
                alignItems: "center",
                gap: 2,
                p: 2,
                mb: 4,
                bgcolor: "background.paper",
                border: 1,
                borderRadius: 1,
                borderColor: status.isWarning ? "error.light" : "success.light",
            }}
        >
            <Box sx={{ display: "flex", alignItems: "center", flex: 1 }}>
                {status.isWarning ? (
                    <CancelIcon sx={{ mr: 1.5, color: "error.light", fontSize: 20 }} />
                ) : (
                    <CheckCircleIcon sx={{ mr: 1.5, color: "success.light", fontSize: 20 }} />
                )}
                <Box>
                    <Typography variant="body1" sx={{ fontWeight: 500, mb: 0.5, color: "text.primary" }}>
                        {status.label}
                    </Typography>
                    <Typography variant="body2" color="text.secondary">
                        {prefix}
                        {status.linkTo === "changePassword" ? (
                            <Link to={paths.password.change} variant="body2">
                                こちら
                            </Link>
                        ) : (
                            // 設定の画面へ移る前に本人確認が要るので、リンクでなくボタンにする
                            <MuiLink
                                component="button"
                                type="button"
                                variant="body2"
                                onClick={onSetEmail}
                                sx={{ verticalAlign: "baseline" }}
                            >
                                こちら
                            </MuiLink>
                        )}
                        {suffix}
                    </Typography>
                </Box>
            </Box>
        </Box>
    );
};
