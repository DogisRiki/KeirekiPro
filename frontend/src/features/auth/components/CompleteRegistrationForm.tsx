import KeyIcon from "@mui/icons-material/Key";
import { Box } from "@mui/material";

import { Button, TextField } from "@/components/ui";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface CompleteRegistrationFormProps {
    username: string;
    onUsernameChange: (v: string) => void;
    onSubmit: () => void;
    loading?: boolean;
}

export const CompleteRegistrationForm = ({
    username,
    onUsernameChange,
    onSubmit,
    loading = false,
}: CompleteRegistrationFormProps) => {
    const { errors } = useErrorMessageStore();

    return (
        <Box
            component="form"
            onSubmit={(e) => {
                e.preventDefault();
                onSubmit();
            }}
        >
            <TextField
                label="ユーザー名"
                fullWidth
                required
                value={username}
                onChange={(e) => onUsernameChange(e.target.value)}
                error={!!errors.username?.length}
                helperText={stringListToBulletList(errors.username)}
                margin="normal"
                slotProps={{
                    inputLabel: { shrink: true },
                    htmlInput: {
                        maxLength: 50,
                    },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
            />
            <Button type="submit" startIcon={<KeyIcon />} sx={{ width: "240px", mt: 2 }} disabled={loading}>
                パスキーを登録
            </Button>
        </Box>
    );
};
