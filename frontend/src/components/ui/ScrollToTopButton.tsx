import KeyboardArrowUpIcon from "@mui/icons-material/KeyboardArrowUp";
import { Fab, Fade } from "@mui/material";
import { useEffect, useState } from "react";

export const ScrollToTopButton = () => {
    const [isVisible, setIsVisible] = useState(false);

    useEffect(() => {
        const toggleVisibility = () => {
            setIsVisible(window.scrollY > 300);
        };

        window.addEventListener("scroll", toggleVisibility);
        return () => {
            window.removeEventListener("scroll", toggleVisibility);
        };
    }, []);

    const scrollToTop = () => {
        window.scrollTo({
            top: 0,
            behavior: "smooth",
        });
    };

    return (
        <Fade in={isVisible}>
            <Fab
                color="primary"
                size="medium"
                onClick={scrollToTop}
                aria-label="ページ上部へ戻る"
                sx={{
                    position: "fixed",
                    bottom: { xs: 120, md: 100 },
                    right: 40,
                    zIndex: 1000,
                }}
            >
                <KeyboardArrowUpIcon />
            </Fab>
        </Fade>
    );
};
