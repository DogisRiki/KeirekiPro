import { AppBar, Box, Container, Toolbar, Typography } from "@mui/material";
import { useEffect, useRef } from "react";
import { Outlet, useLocation, useNavigate } from "react-router";

import { Footer, MainMenu, NoticeBell, ScrollToTopButton, ThemeSwitch, UserMenu } from "@/components/ui";
import { paths } from "@/config/paths";
import { useGoogleAnalytics } from "@/hooks";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";

interface ProtectedNavigationState {
    errorResponse?: ErrorResponse;
}

/**
 * ログイン時のみアクセス可能な画面の共通レイアウト。
 * ログインが終わったら、次の画面に移るのを待たずに中身を外し、画面が持つ入力とデータも消す
 */
export const ProtectedLayout = () => {
    const { clearErrors, setErrors } = useErrorMessageStore();
    const isAuthenticated = useUserAuthStore((state) => state.isAuthenticated);
    const userId = useUserAuthStore((state) => state.user?.id);
    const { pathname, search, hash, state } = useLocation();
    const navigate = useNavigate();
    const navigationError = (state as ProtectedNavigationState | null)?.errorResponse;
    const currentLocation = `${pathname}${search}${hash}`;
    const consumedErrorLocationRef = useRef<string | null>(null);

    useEffect(() => {
        if (navigationError) {
            clearErrors();
            setErrors(navigationError);
            consumedErrorLocationRef.current = currentLocation;
            navigate({ pathname, search, hash }, { replace: true, state: null });
            return;
        }
        if (consumedErrorLocationRef.current === currentLocation) {
            consumedErrorLocationRef.current = null;
            return;
        }
        clearErrors();
    }, [currentLocation, navigationError, pathname, search, hash, clearErrors, navigate, setErrors]);

    useGoogleAnalytics();

    /**
     * ホームへ遷移
     */
    const handleLogoClick = () => {
        navigate(paths.resume.list);
    };

    return (
        <Box>
            <AppBar position="fixed">
                <Toolbar>
                    <MainMenu />
                    <Typography
                        variant="h6"
                        onClick={handleLogoClick}
                        sx={{
                            flexGrow: 1,
                            cursor: "pointer",
                            "&:hover": {
                                opacity: 0.7,
                            },
                        }}
                    >
                        KeirekiPro
                    </Typography>
                    <NoticeBell />
                    <ThemeSwitch />
                    <UserMenu />
                </Toolbar>
            </AppBar>
            <Container sx={{ mt: 12, mb: 4 }}>{isAuthenticated && <Outlet key={userId} />}</Container>
            <Footer />
            <ScrollToTopButton />
        </Box>
    );
};
