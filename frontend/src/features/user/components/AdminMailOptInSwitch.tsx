import { Box, FormControlLabel, Typography } from "@mui/material";

import { Switch } from "@/components/ui";

export interface AdminMailOptInSwitchProps {
    enabled: boolean;
    onToggle: (next: boolean) => void;
}

/**
 * 管理者からの重要な連絡でないメールを受け取るかどうかのスイッチ
 */
export const AdminMailOptInSwitch = ({ enabled, onToggle }: AdminMailOptInSwitchProps) => (
    <FormControlLabel
        control={<Switch color="primary" checked={enabled} onChange={(_, checked) => onToggle(checked)} />}
        label={
            <Box>
                <Typography variant="subtitle1">お知らせメールの受信</Typography>
                <Typography variant="body2" color="text.secondary">
                    受信しない設定にしても、サービス終了などの重要なお知らせは送信されます
                </Typography>
            </Box>
        }
    />
);
