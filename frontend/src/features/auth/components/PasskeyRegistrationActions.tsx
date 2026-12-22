import KeyIcon from "@mui/icons-material/Key";
import { Box } from "@mui/material";

import { Button } from "@/components/ui";

export interface PasskeyRegistrationActionsProps {
    onRegister: () => void;
    /** 登録しないで進むボタン。無いときは登録のボタンだけを出す */
    secondary?: { label: string; onClick: () => void };
    loading?: boolean;
}

export const PasskeyRegistrationActions = ({
    onRegister,
    secondary,
    loading = false,
}: PasskeyRegistrationActionsProps) => (
    <Box sx={{ display: "flex", flexDirection: "column", alignItems: "center" }}>
        <Button startIcon={<KeyIcon />} sx={{ width: "240px", mb: 2 }} onClick={onRegister} disabled={loading}>
            パスキーを登録
        </Button>
        {secondary && (
            <Button variant="text" sx={{ width: "240px" }} onClick={secondary.onClick} disabled={loading}>
                {secondary.label}
            </Button>
        )}
    </Box>
);
