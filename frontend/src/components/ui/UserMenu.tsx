import ArrowDropDownIcon from "@mui/icons-material/ArrowDropDown";
import DarkModeIcon from "@mui/icons-material/DarkMode";
import LockIcon from "@mui/icons-material/Lock";
import LogoutIcon from "@mui/icons-material/Logout";
import ManageAccountsIcon from "@mui/icons-material/ManageAccounts";
import PersonIcon from "@mui/icons-material/Person";
import { Avatar, Box, ButtonBase, Divider, Menu, MenuItem, Typography } from "@mui/material";
import { useState, type MouseEvent } from "react";
import { useNavigate } from "react-router";

import { Switch } from "@/components/ui/Switch";
import { paths } from "@/config/paths";
import { useLogout } from "@/hooks";
import { useLeaveGuardStore, useThemeStore, useUserAuthStore } from "@/stores";

const menuItemSx = {
    color: "primary.main",
    display: "flex",
    alignItems: "center",
    gap: 1,
} as const;

/**
 * ユーザーメニュー。
 * 上部の帯に顔写真と名前を出し、押すと設定の画面への移動、テーマの切り替え、ログアウトのメニューを開く
 */
export const UserMenu = () => {
    const { user } = useUserAuthStore();
    const mode = useThemeStore((state) => state.mode);
    const toggleMode = useThemeStore((state) => state.toggleMode);
    const [imgError, setImgError] = useState(false);
    const [anchorEl, setAnchorEl] = useState<HTMLElement | null>(null);
    const navigate = useNavigate();
    const logoutMutation = useLogout();

    const navigationItems = [
        { label: "ユーザー設定", icon: <ManageAccountsIcon />, path: paths.user },
        {
            label: user?.hasPassword ? "パスワード変更" : "パスワード設定",
            icon: <LockIcon />,
            path: user?.hasPassword ? paths.password.change : paths.emailPassword.set,
        },
    ];

    const handleMenuOpen = (event: MouseEvent<HTMLElement>) => setAnchorEl(event.currentTarget);

    const handleMenuClose = () => setAnchorEl(null);

    const handleNavigate = (path: string) => {
        navigate(path);
        handleMenuClose();
    };

    const handleLogout = async () => {
        handleMenuClose();
        // 保存していない変更があるときは、ログアウトする前に離れてよいかを確かめる
        const { confirmLeave } = useLeaveGuardStore.getState();
        if (confirmLeave && !(await confirmLeave())) return;
        logoutMutation.mutate();
    };

    return (
        <>
            <ButtonBase
                onClick={handleMenuOpen}
                aria-haspopup="menu"
                sx={{
                    cursor: "pointer",
                    transition: "0.3s",
                    borderRadius: 2,
                    border: "6px solid transparent",
                    "&:hover": {
                        bgcolor: "primary.light",
                    },
                }}
            >
                <Box
                    sx={{
                        display: "flex",
                        alignItems: "center",
                        gap: 1,
                        justifyContent: "center",
                    }}
                >
                    {/* プロフィール画像。帯と違う色の丸にして、画像が無いときも顔写真の枠に見えるようにする */}
                    <Avatar
                        src={!imgError ? (user?.profileImage ?? undefined) : undefined}
                        onError={() => setImgError(true)}
                        sx={{ width: 32, height: 32, bgcolor: "grey.200", color: "primary.main" }}
                    >
                        <PersonIcon />
                    </Avatar>
                    <Typography variant="body2" sx={{ color: "inherit", fontSize: "14px" }}>
                        {user?.username}
                    </Typography>
                    <ArrowDropDownIcon sx={{ color: "inherit", ml: -1 }} />
                </Box>
            </ButtonBase>
            <Menu anchorEl={anchorEl} open={Boolean(anchorEl)} onClose={handleMenuClose}>
                {navigationItems.map((item) => (
                    <MenuItem
                        key={item.label}
                        disabled={logoutMutation.isPending}
                        onClick={() => handleNavigate(item.path)}
                        sx={menuItemSx}
                    >
                        {item.icon}
                        {item.label}
                    </MenuItem>
                ))}
                {/* テーマを切り替えてもメニューを閉じず、スイッチが動いたことを見せる */}
                <MenuItem role="menuitemcheckbox" aria-checked={mode === "dark"} onClick={toggleMode} sx={menuItemSx}>
                    <DarkModeIcon />
                    <Box component="span" sx={{ flexGrow: 1 }}>
                        ダークモード
                    </Box>
                    <Switch
                        checked={mode === "dark"}
                        size="small"
                        slotProps={{ input: { tabIndex: -1, "aria-hidden": true } }}
                    />
                </MenuItem>
                <Divider />
                <MenuItem disabled={logoutMutation.isPending} onClick={() => void handleLogout()} sx={menuItemSx}>
                    <LogoutIcon />
                    ログアウト
                </MenuItem>
            </Menu>
        </>
    );
};
