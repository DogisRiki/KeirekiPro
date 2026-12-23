import WarningAmberIcon from "@mui/icons-material/WarningAmber";
import { Box } from "@mui/material";
import type { ReactNode } from "react";

export const SettingNote = ({ children }: { children: ReactNode }) => (
    <Box component="span" sx={{ display: "flex", alignItems: "center", gap: 0.5 }}>
        <WarningAmberIcon sx={{ fontSize: 18, color: "warning.main", flexShrink: 0 }} />
        <span>{children}</span>
    </Box>
);
