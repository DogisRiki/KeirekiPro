import { Alert, Snackbar } from "@mui/material";
import { useEffect } from "react";

import { useNotificationStore } from "@/stores/notificationStore";

export const NotificationProvider = () => {
    const { message, type, isShow, clearNotification, setNotification } = useNotificationStore();

    // 5秒でトーストを自動で閉じる
    const duration = 5000;

    const handleClose = (_: React.SyntheticEvent | Event, reason?: string) => {
        if (reason === "clickaway") return;
        clearNotification();
    };

    useEffect(() => {
        const cached = sessionStorage.getItem("global-toast");
        if (cached) {
            const { m, t } = JSON.parse(cached) as { m: string; t: "success" | "error" };
            setNotification(m, t);
            sessionStorage.removeItem("global-toast");
        }
    }, [setNotification]);

    return (
        <Snackbar
            // 文が変わったら、閉じるまでの時間を数え直す
            key={message}
            open={isShow}
            onClose={handleClose}
            autoHideDuration={duration}
            anchorOrigin={{ vertical: "top", horizontal: "right" }}
        >
            {message && type ? (
                <Alert
                    onClose={clearNotification}
                    severity={type}
                    variant="filled"
                    sx={{ width: "100%", whiteSpace: "pre-line" }}
                >
                    {message}
                </Alert>
            ) : undefined}
        </Snackbar>
    );
};
