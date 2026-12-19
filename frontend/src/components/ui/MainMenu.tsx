import AdminPanelSettingsIcon from "@mui/icons-material/AdminPanelSettings";
import BackupIcon from "@mui/icons-material/Backup";
import BusinessCenter from "@mui/icons-material/BusinessCenter";
import ContactMailIcon from "@mui/icons-material/ContactMail";
import HomeIcon from "@mui/icons-material/Home";
import MenuIcon from "@mui/icons-material/Menu";
import { IconButton, Menu, MenuItem } from "@mui/material";
import { useState, type MouseEvent } from "react";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { useUserAuthStore } from "@/stores";

const menuItems = [
    { label: "ホーム", icon: <HomeIcon />, path: paths.resume.list },
    { label: "職務経歴書作成", icon: <BusinessCenter />, path: paths.resume.new },
    { label: "バックアップ", icon: <BackupIcon />, path: paths.backup },
    { label: "お問い合わせ", icon: <ContactMailIcon />, path: paths.contact },
];

/** 役割 ADMIN の利用者にだけ、項目の最後に出す項目 */
const adminMenuItem = { label: "管理", icon: <AdminPanelSettingsIcon />, path: paths.admin.announcements };

/**
 * メインメニュー
 */
export const MainMenu = () => {
    const [anchorEl, setAnchorEl] = useState<HTMLElement | null>(null);
    const navigate = useNavigate();
    const isAdmin = useUserAuthStore((state) => state.user?.roles.includes("ADMIN") ?? false);
    const items = isAdmin ? [...menuItems, adminMenuItem] : menuItems;

    const handleMenuOpen = (event: MouseEvent<HTMLElement>) => setAnchorEl(event.currentTarget);
    const handleMenuClose = () => setAnchorEl(null);

    const navigateTo = (path: string) => {
        navigate(path);
        handleMenuClose();
    };

    return (
        <>
            <IconButton size="large" edge="start" color="inherit" aria-label="menu" onClick={handleMenuOpen}>
                <MenuIcon
                    sx={{
                        "&:hover": {
                            bgcolor: "primary.light",
                        },
                    }}
                />
            </IconButton>
            <Menu anchorEl={anchorEl} open={Boolean(anchorEl)} onClose={handleMenuClose}>
                {items.map((item, index) => (
                    <MenuItem
                        key={index}
                        onClick={() => navigateTo(item.path)}
                        sx={{
                            color: "primary.main",
                            display: "flex",
                            alignItems: "center",
                            gap: 1,
                        }}
                    >
                        {item.icon}
                        {item.label}
                    </MenuItem>
                ))}
            </Menu>
        </>
    );
};
