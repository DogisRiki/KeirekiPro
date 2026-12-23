import { Alert, Box } from "@mui/material";

export interface SettingWarningProps {
    message: string | null;
}

export const SettingWarning = ({ message }: SettingWarningProps) => {
    if (!message) return null;
    return (
        <Box sx={{ mb: 4 }}>
            <Alert severity="warning" variant="outlined">
                {message}
            </Alert>
        </Box>
    );
};
