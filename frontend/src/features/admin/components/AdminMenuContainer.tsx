import CampaignIcon from "@mui/icons-material/Campaign";
import ManageAccountsIcon from "@mui/icons-material/ManageAccounts";
import { Box, Paper, Typography } from "@mui/material";
import type { ReactNode } from "react";
import { useNavigate } from "react-router";

import { Button } from "@/components/ui";
import { paths } from "@/config/paths";

interface AdminMenuAction {
    label: string;
    path: string;
    variant: "contained" | "outlined";
}

interface AdminMenuGroup {
    title: string;
    description: string;
    icon: ReactNode;
    actions: AdminMenuAction[];
}

/**
 * 管理の機能を足すときは、この一覧に枠を1つ足す
 */
const adminMenuGroups: AdminMenuGroup[] = [
    {
        title: "メール・お知らせ配信",
        description: "ユーザーにメールとアプリ内のお知らせを配信します。",
        icon: <CampaignIcon />,
        actions: [
            { label: "新規配信", path: paths.admin.announcementNew, variant: "contained" },
            { label: "メール・お知らせ配信履歴", path: paths.admin.announcements, variant: "outlined" },
            { label: "メール・お知らせテンプレート", path: paths.admin.templates, variant: "outlined" },
        ],
    },
    {
        title: "管理者",
        description: "管理者権限の付与・解除と、変更履歴の確認を行います。",
        icon: <ManageAccountsIcon />,
        actions: [
            { label: "管理者を追加", path: paths.admin.adminNew, variant: "contained" },
            { label: "管理者一覧", path: paths.admin.admins, variant: "outlined" },
            { label: "権限変更履歴", path: paths.admin.roleChanges, variant: "outlined" },
        ],
    },
];

export const AdminMenuContainer = () => {
    const navigate = useNavigate();

    return (
        <Box sx={{ display: "flex", flexDirection: "column", gap: 3 }}>
            {adminMenuGroups.map((group) => (
                <Paper key={group.title} component="section" aria-label={group.title} sx={{ p: 3 }}>
                    <Box sx={{ display: "flex", alignItems: "center", gap: 1.5, mb: 1, color: "primary.main" }}>
                        {group.icon}
                        <Typography variant="h6" component="h2">
                            {group.title}
                        </Typography>
                    </Box>
                    <Typography variant="body2" color="text.secondary" sx={{ mb: 2.5 }}>
                        {group.description}
                    </Typography>
                    <Box
                        sx={{ display: "flex", flexDirection: { xs: "column", sm: "row" }, flexWrap: "wrap", gap: 1.5 }}
                    >
                        {group.actions.map((action) => (
                            <Button key={action.path} variant={action.variant} onClick={() => navigate(action.path)}>
                                {action.label}
                            </Button>
                        ))}
                    </Box>
                </Paper>
            ))}
        </Box>
    );
};
