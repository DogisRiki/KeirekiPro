import { Alert, Box } from "@mui/material";

import type { SettingMessages } from "@/features/user";

export interface AuthProviderWarningMessageProps {
    messages: SettingMessages;
}

export const AuthProviderWarningMessage = ({ messages }: AuthProviderWarningMessageProps) => {
    if (!messages.providerMessage) return null;
    return (
        <Box sx={{ mb: 4 }}>
            <Alert severity="warning" variant="outlined">
                {messages.providerMessage}
            </Alert>
        </Box>
    );
};
