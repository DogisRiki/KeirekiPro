import { AppBar, Box, Container, Toolbar, Typography } from "@mui/material";
import { Outlet, useNavigate } from "react-router";

import { Footer, MainMenu, NoticeBell, ScrollToTopButton, UserMenu } from "@/components/ui";
import { paths } from "@/config/paths";
import { useGoogleAnalytics, useNavigationErrors } from "@/hooks";
import { useUserAuthStore } from "@/stores";

/**
 * ログインが終わったら、次の画面に移るのを待たずに中身を外し、画面が持つ入力とデータも消す
 */
export const ProtectedLayout = () => {
    const isAuthenticated = useUserAuthStore((state) => state.isAuthenticated);
    const userId = useUserAuthStore((state) => state.user?.id);
    const navigate = useNavigate();

    useNavigationErrors();
    useGoogleAnalytics();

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
                    <UserMenu />
                </Toolbar>
            </AppBar>
            <Container sx={{ mt: 12, mb: 4 }}>{isAuthenticated && <Outlet key={userId} />}</Container>
            <Footer />
            <ScrollToTopButton />
        </Box>
    );
};
