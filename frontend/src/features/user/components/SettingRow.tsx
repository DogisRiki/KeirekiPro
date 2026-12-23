import { Box, Typography } from "@mui/material";
import type { ReactNode } from "react";

import { SettingNote } from "@/features/user";
import { stringListToBulletList } from "@/utils";

export interface SettingRowProps {
    icon: ReactNode;
    title: string;
    /** 今の状態か説明 */
    text?: string;
    /** 設定を変えられない理由などの注意 */
    note?: ReactNode;
    errors?: string[];
    /** 行の右端に置くボタンかスイッチ */
    action?: ReactNode;
    /** 行の下に続ける中身 */
    children?: ReactNode;
}

export const SettingRow = ({ icon, title, text, note, errors, action, children }: SettingRowProps) => (
    <Box
        sx={{
            borderTop: 1,
            borderColor: "divider",
            "&:first-of-type": { borderTop: 0 },
            py: { xs: 0.75, md: 0.5 },
        }}
    >
        <Box sx={{ display: "flex", alignItems: "center", gap: 1.5, minHeight: 34 }}>
            <Box
                sx={{
                    width: 24,
                    height: 24,
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "center",
                    flexShrink: 0,
                    color: "text.secondary",
                }}
            >
                {icon}
            </Box>
            <Box sx={{ flex: 1, minWidth: 0, display: { md: "flex" }, alignItems: "center" }}>
                <Typography sx={{ width: { md: 150 }, flexShrink: 0, fontWeight: 500, fontSize: 15 }}>
                    {title}
                </Typography>
                <Box sx={{ minWidth: 0 }}>
                    {text && (
                        <Typography variant="body2" color="text.secondary" sx={{ fontSize: { xs: 13, md: 14 } }}>
                            {text}
                        </Typography>
                    )}
                    {note && (
                        <Typography variant="body2" sx={{ fontSize: 13 }}>
                            <SettingNote>{note}</SettingNote>
                        </Typography>
                    )}
                    {!!errors?.length && (
                        <Typography variant="body2" color="error" sx={{ whiteSpace: "pre-line" }}>
                            {stringListToBulletList(errors)}
                        </Typography>
                    )}
                </Box>
            </Box>
            {action}
        </Box>
        {children}
    </Box>
);
