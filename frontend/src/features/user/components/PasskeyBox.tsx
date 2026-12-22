import CancelIcon from "@mui/icons-material/Cancel";
import CheckCircleIcon from "@mui/icons-material/CheckCircle";
import KeyIcon from "@mui/icons-material/Key";
import { Box, Link as MuiLink, Typography } from "@mui/material";

import { passkeyMessage } from "@/config/messages";
import { MAX_PASSKEYS } from "@/features/user";
import type { Passkey } from "@/types";
import { formatDateWithDay } from "@/utils";

export interface PasskeyBoxProps {
    passkeys: Passkey[];
    passkeySupported: boolean;
    removable: boolean;
    onAdd: () => void;
    onRemove: (passkey: Passkey) => void;
    loading?: boolean;
}

export const PasskeyBox = ({
    passkeys,
    passkeySupported,
    removable,
    onAdd,
    onRemove,
    loading = false,
}: PasskeyBoxProps) => {
    const registered = passkeys.length > 0;
    const StatusIcon = registered ? CheckCircleIcon : CancelIcon;
    const statusColor = registered ? "success.light" : "error.light";

    const footer = () => {
        if (!passkeySupported) return passkeyMessage.unsupported;
        if (passkeys.length >= MAX_PASSKEYS) return `登録できるパスキーは${MAX_PASSKEYS}個までです。`;
        return (
            <>
                {registered ? "パスキーの追加は" : "パスキーの登録は"}
                <MuiLink
                    component="button"
                    type="button"
                    variant="body2"
                    onClick={onAdd}
                    disabled={loading}
                    sx={{ verticalAlign: "baseline" }}
                >
                    こちら
                </MuiLink>
            </>
        );
    };

    return (
        <Box
            sx={{
                display: "flex",
                alignItems: "flex-start",
                p: 2,
                mb: 4,
                bgcolor: "background.paper",
                border: 1,
                borderRadius: 1,
                borderColor: statusColor,
            }}
        >
            <StatusIcon sx={{ mr: 1.5, mt: 0.25, color: statusColor, fontSize: 20 }} />
            <Box sx={{ flex: 1, minWidth: 0 }}>
                <Typography variant="body1" sx={{ fontWeight: 500, mb: 0.5 }}>
                    {registered ? "パスキー登録済み" : "パスキーが未登録"}
                </Typography>
                {passkeys.map((passkey, index) => (
                    <Box
                        key={passkey.id}
                        sx={{
                            display: "flex",
                            alignItems: "center",
                            gap: 1.5,
                            py: 1.25,
                            borderBottom: 1,
                            borderColor: "divider",
                            mb: index === passkeys.length - 1 ? 1.5 : 0,
                        }}
                    >
                        <KeyIcon sx={{ fontSize: 20, color: "text.secondary" }} />
                        <Box sx={{ flex: 1, minWidth: 0 }}>
                            <Typography variant="body2" sx={{ overflowWrap: "anywhere" }}>
                                {passkey.name}
                            </Typography>
                            <Typography variant="caption" color="text.secondary" sx={{ display: "block" }}>
                                <Box component="span" sx={{ whiteSpace: "nowrap", mr: 1.5 }}>
                                    登録日 {formatDateWithDay(passkey.createdAt)}
                                </Box>{" "}
                                <Box component="span" sx={{ whiteSpace: "nowrap" }}>
                                    最終利用日 {passkey.lastUsedAt ? formatDateWithDay(passkey.lastUsedAt) : "なし"}
                                </Box>
                            </Typography>
                        </Box>
                        {/* 削除の前の本人確認にもパスキーを使うので、使えない端末では出さない */}
                        {removable && passkeySupported && (
                            <MuiLink
                                component="button"
                                type="button"
                                underline="hover"
                                variant="body2"
                                sx={{ whiteSpace: "nowrap" }}
                                onClick={() => onRemove(passkey)}
                                disabled={loading}
                                aria-label={`${passkey.name}を削除する`}
                            >
                                削除する
                            </MuiLink>
                        )}
                    </Box>
                ))}
                <Typography variant="body2" color="text.secondary">
                    {footer()}
                </Typography>
            </Box>
        </Box>
    );
};
