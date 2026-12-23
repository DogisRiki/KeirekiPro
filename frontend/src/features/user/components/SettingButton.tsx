import type { ButtonProps } from "@mui/material";
import type { ElementType } from "react";

import { Button } from "@/components/ui";

export interface SettingButtonProps extends ButtonProps {
    /** 画面を移るだけのボタンをリンクにするときに、react-router の Link を渡す */
    component?: ElementType;
    to?: string;
}

/** SettingSwitch と幅をそろえた小さいボタン */
export const SettingButton = ({ sx, ...props }: SettingButtonProps) => (
    <Button size="small" variant="outlined" sx={{ minWidth: 64, whiteSpace: "nowrap", ...(sx as object) }} {...props} />
);
