import { Box } from "@mui/material";

import { Button } from "@/components/ui";
import { OtpInput } from "@/components/ui/OtpInput";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface TwoFactorFormProps {
    code: string;
    onCodeChange: (v: string) => void;
    onSubmit: () => void;
    loading?: boolean;
}

/**
 * 二段階認証フォーム
 */
export const TwoFactorForm = ({ code, onCodeChange, onSubmit, loading = false }: TwoFactorFormProps) => {
    const { errors } = useErrorMessageStore();

    return (
        <Box
            component="form"
            onSubmit={(e) => {
                e.preventDefault();
                onSubmit();
            }}
            sx={{
                display: "flex",
                flexDirection: "column",
                alignItems: "center",
            }}
        >
            <OtpInput value={code} onChange={onCodeChange} length={6} />
            {errors.code && (
                <Box
                    sx={{
                        mt: 2,
                        color: "error.main",
                        typography: "caption",
                        whiteSpace: "pre-line",
                    }}
                >
                    {stringListToBulletList(errors.code)}
                </Box>
            )}
            <Box sx={{ mt: 4 }}>
                <Button type="submit" disabled={code.length !== 6 || loading}>
                    認証
                </Button>
            </Box>
        </Box>
    );
};
