import MailOutlinedIcon from "@mui/icons-material/MailOutlined";
import PersonRemoveOutlinedIcon from "@mui/icons-material/PersonRemoveOutlined";
import { Box } from "@mui/material";
import { useState } from "react";

import { Dialog } from "@/components/ui";
import { SettingButton, SettingRow, SettingSwitch } from "@/features/user";
import { useErrorMessageStore } from "@/stores";

export interface NoticeSettingsProps {
    adminMailOptIn: boolean;
    onToggleAdminMailOptIn: (next: boolean) => void;
    onDelete: () => void;
}

export const NoticeSettings = ({ adminMailOptIn, onToggleAdminMailOptIn, onDelete }: NoticeSettingsProps) => {
    const { errors } = useErrorMessageStore();
    const [dialogOpen, setDialogOpen] = useState(false);

    const handleDialogClose = (confirmed: boolean) => {
        setDialogOpen(false);
        if (confirmed) onDelete();
    };

    return (
        <Box sx={{ px: 3, py: 1 }}>
            <SettingRow
                icon={<MailOutlinedIcon />}
                title="お知らせメール"
                text="重要なお知らせは必ず届きます"
                errors={errors.adminMailOptIn}
                action={
                    <SettingSwitch label="お知らせメール" checked={adminMailOptIn} onToggle={onToggleAdminMailOptIn} />
                }
            />
            <SettingRow
                icon={<PersonRemoveOutlinedIcon />}
                title="退会"
                text="退会すると元に戻せません"
                action={
                    <SettingButton color="error" onClick={() => setDialogOpen(true)}>
                        退会
                    </SettingButton>
                }
            />
            <Dialog
                open={dialogOpen}
                variant="confirm"
                title="退会のご確認"
                description="本当に退会しますか？この操作は取り消せません。"
                onClose={handleDialogClose}
            />
        </Box>
    );
};
