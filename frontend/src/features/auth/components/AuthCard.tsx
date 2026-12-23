import ArrowBackIosNewIcon from "@mui/icons-material/ArrowBackIosNew";
import { Box, Typography } from "@mui/material";
import type { ReactNode } from "react";

import { Button } from "@/components/ui";
import { paths } from "@/config/paths";

export interface AuthCardProps {
    title: string;
    lines?: string[];
    showBackToLogin?: boolean;
    children: ReactNode;
}

export const AuthCardLines = ({ lines }: { lines: string[] }) =>
    lines.map((line) => (
        <Typography key={line} variant="body1" sx={{ fontSize: { xs: "0.7rem", sm: "1rem" } }}>
            {line}
        </Typography>
    ));

export const AuthCard = ({ title, lines = [], showBackToLogin = false, children }: AuthCardProps) => (
    <>
        {showBackToLogin && (
            <Box sx={{ width: "100%", textAlign: "left", mb: 4 }}>
                <Button
                    variant="text"
                    startIcon={<ArrowBackIosNewIcon />}
                    onClick={() => (window.location.href = paths.login)}
                    sx={{ typography: "body2" }}
                >
                    ログインへ戻る
                </Button>
            </Box>
        )}
        <Typography variant="h5" gutterBottom sx={{ mb: 4 }}>
            {title}
        </Typography>
        {lines.length > 0 && (
            <Box sx={{ mb: 4 }}>
                <AuthCardLines lines={lines} />
            </Box>
        )}
        {children}
    </>
);
