import { Box, Link, Typography } from "@mui/material";
import type * as React from "react";

import { BrandIcon } from "@/components/ui/BrandIcon";
import type { AuthProvider } from "@/types";

export interface AuthProviderFieldProps {
    // 連携済みプロバイダー
    connected: AuthProvider[];
    // 連携解除可能フラグ
    canRemoveProvider: boolean;
    // 連携解除ハンドラ
    onRemove: (provider: AuthProvider) => void;
}

/**
 * 外部連携アイコン表示
 */
export const AuthProviderField = ({ connected, canRemoveProvider, onRemove }: AuthProviderFieldProps) => {
    const providerIcon: Record<AuthProvider, React.JSX.Element> = {
        google: <BrandIcon brand="google" size={24} />,
        github: <BrandIcon brand="github" size={22} />,
    };

    return (
        <Box sx={{ display: "flex", flexDirection: "column", gap: 1.5 }}>
            {(Object.keys(providerIcon) as AuthProvider[]).map((p) => {
                const isConnected = connected.includes(p);
                return (
                    <Box
                        key={p}
                        sx={{
                            display: "flex",
                            alignItems: "center",
                            gap: 1,
                            opacity: isConnected ? 1 : 0.4,
                        }}
                    >
                        {/* アイコン */}
                        {providerIcon[p]}

                        {/* ステータス表示 */}
                        <Typography sx={{ flex: 1, fontSize: 14 }}>
                            {isConnected ? (
                                <>
                                    連携されています
                                    {canRemoveProvider && (
                                        <>
                                            {" "}
                                            (
                                            <Link
                                                component="button"
                                                underline="hover"
                                                type="button"
                                                onClick={() => onRemove(p)}
                                            >
                                                解除する
                                            </Link>
                                            )
                                        </>
                                    )}
                                </>
                            ) : (
                                "未連携"
                            )}
                        </Typography>
                    </Box>
                );
            })}
        </Box>
    );
};
