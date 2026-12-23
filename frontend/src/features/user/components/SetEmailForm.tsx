import { Box } from "@mui/material";

import { Button, TextField } from "@/components/ui";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface SetEmailFormProps {
    email: string;
    onEmailChange: (v: string) => void;
    onSubmit: () => void;
    loading?: boolean;
}

export const SetEmailForm = ({ email, onEmailChange, onSubmit, loading = false }: SetEmailFormProps) => {
    const { errors } = useErrorMessageStore();

    return (
        <Box
            component="form"
            sx={{ display: "flex", flexDirection: "column", justifyContent: "center" }}
            onSubmit={(e) => {
                e.preventDefault();
                onSubmit();
            }}
        >
            <TextField
                type="email"
                label="メールアドレス"
                fullWidth
                required
                value={email}
                onChange={(e) => onEmailChange(e.target.value)}
                error={!!errors.email?.length}
                helperText={stringListToBulletList(errors.email)}
                slotProps={{
                    inputLabel: { shrink: true },
                    htmlInput: {
                        maxLength: 255,
                    },
                    formHelperText: { sx: { whiteSpace: "pre-line" } },
                }}
                margin="normal"
                sx={{ mb: 4 }}
            />
            <Box sx={{ display: "flex", justifyContent: "center" }}>
                <Button type="submit" sx={{ width: 240 }} disabled={loading}>
                    設定
                </Button>
            </Box>
        </Box>
    );
};
