import { Chip, Typography } from "@mui/material";

export const PasskeyChip = ({ registered }: { registered: boolean }) => (
    <Chip size="small" label={registered ? "登録済み" : "未登録"} color={registered ? "success" : "default"} />
);

export const ClippedText = ({ children }: { children: string }) => (
    <Typography variant="body2" noWrap title={children}>
        {children}
    </Typography>
);
