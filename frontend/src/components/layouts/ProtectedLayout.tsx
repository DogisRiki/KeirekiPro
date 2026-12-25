import { AppBar, Box, Container, Toolbar, Typography } from "@mui/material";
import { Outlet, useLocation, useNavigate } from "react-router";

import { LocationBar } from "@/components/layouts/LocationBar";
import { getLocationTrail } from "@/components/layouts/locationTrail";
import { Footer, MainMenu, NoticeBell, ScrollToTopButton, UserMenu } from "@/components/ui";
import { paths } from "@/config/paths";
import { useGoogleAnalytics, useNavigationErrors } from "@/hooks";
import { useLocationBarStore, usePageNameStore, useUserAuthStore } from "@/stores";

/**
 * ログインが終わったら、次の画面に移るのを待たずに中身を外し、画面が持つ入力とデータも消す
 */
export const ProtectedLayout = () => {
    const isAuthenticated = useUserAuthStore((state) => state.isAuthenticated);
    const userId = useUserAuthStore((state) => state.user?.id);
    const isAdmin = useUserAuthStore((state) => state.user?.roles.includes("ADMIN") ?? false);
    const isLocationHidden = useLocationBarStore((state) => state.isHidden);
    const pageName = usePageNameStore((state) => state.pageName);
    const { pathname } = useLocation();
    const navigate = useNavigate();

    useNavigationErrors();
    useGoogleAnalytics();

    const trail = isAuthenticated ? getLocationTrail(pathname, isAdmin, pageName) : null;
    const contentMarginWithTrail = isLocationHidden ? 14 : 17;

    const handleLogoClick = () => {
        navigate(paths.resume.list);
    };

    return (
        <Box>
            {/* ダイアログを開くときの横のずれは、ヘッダーの全体ではなく、中の行ごとに直す。全体に余白が付くと、下の行の右端にヘッダーの色が出る */}
            <AppBar position="fixed" sx={{ pr: "0 !important" }}>
                <Toolbar className="mui-fixed">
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
                {trail && <LocationBar trail={trail} />}
            </AppBar>
            <Container sx={{ mt: trail ? contentMarginWithTrail : 12, mb: 4 }}>
                {isAuthenticated && <Outlet key={userId} />}
            </Container>
            <Footer />
            <ScrollToTopButton />
        </Box>
    );
};
