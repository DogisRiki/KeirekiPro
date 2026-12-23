import type { SwitchProps } from "@mui/material";

import { Switch } from "@/components/ui";

export interface SettingSwitchProps extends Pick<SwitchProps, "checked" | "disabled"> {
    label: string;
    onToggle: (next: boolean) => void;
}

/** SettingButton と幅をそろえたスイッチ */
export const SettingSwitch = ({ label, onToggle, ...props }: SettingSwitchProps) => (
    <Switch
        color="primary"
        onChange={(_, checked) => onToggle(checked)}
        slotProps={{ input: { "aria-label": label } }}
        sx={{
            width: 64,
            height: { xs: 31, md: 22 },
            p: 0,
            flexShrink: 0,
            "& .MuiSwitch-switchBase": {
                p: { xs: "4px", md: "3px" },
                "&.Mui-checked": {
                    transform: { xs: "translateX(33px)", md: "translateX(42px)" },
                    color: "#fff",
                    "& + .MuiSwitch-track": { opacity: 1 },
                },
                "&.Mui-disabled + .MuiSwitch-track": { opacity: 0.4 },
            },
            "& .MuiSwitch-thumb": { width: { xs: 23, md: 16 }, height: { xs: 23, md: 16 }, boxShadow: 1 },
            "& .MuiSwitch-track": { borderRadius: 16, opacity: 1, bgcolor: "grey.500" },
        }}
        {...props}
    />
);
