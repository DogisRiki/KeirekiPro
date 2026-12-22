import { Box, Typography } from "@mui/material";
import { useEffect, useState } from "react";

import { env } from "@/config/env";

export const Footer = () => {
    const [isFixed, setIsFixed] = useState(true);

    useEffect(() => {
        const checkScroll = () => {
            // 少し余裕を持たせて判定（1pxの誤差を許容）
            const hasScroll = document.documentElement.scrollHeight > window.innerHeight + 1;
            setIsFixed(!hasScroll);
        };

        checkScroll();

        window.addEventListener("resize", checkScroll);

        const resizeObserver = new ResizeObserver(() => {
            // requestAnimationFrameで次フレームに遅延させて正確な高さを取得
            requestAnimationFrame(() => {
                checkScroll();
            });
        });

        resizeObserver.observe(document.body);

        const mutationObserver = new MutationObserver(() => {
            requestAnimationFrame(() => {
                checkScroll();
            });
        });

        mutationObserver.observe(document.body, {
            childList: true,
            subtree: true,
            attributes: true,
        });

        return () => {
            window.removeEventListener("resize", checkScroll);
            resizeObserver.disconnect();
            mutationObserver.disconnect();
        };
    }, []);

    return (
        <Box
            component="footer"
            sx={{
                position: isFixed ? "fixed" : "static",
                bottom: isFixed ? 0 : "auto",
                left: 0,
                right: 0,
                width: "100%",
                textAlign: "center",
                py: 1,
                bgcolor: "background.default",
            }}
        >
            <Typography variant="body2" color="text.secondary">
                {`© 2026 ${env.APP_NAME}. All rights reserved.`}
            </Typography>
        </Box>
    );
};
