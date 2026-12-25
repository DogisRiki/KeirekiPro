import AdminPanelSettingsIcon from "@mui/icons-material/AdminPanelSettings";
import HomeIcon from "@mui/icons-material/Home";
import KeyboardArrowDownIcon from "@mui/icons-material/KeyboardArrowDown";
import KeyboardArrowUpIcon from "@mui/icons-material/KeyboardArrowUp";
import NavigateNextIcon from "@mui/icons-material/NavigateNext";
import { Box, Button } from "@mui/material";
import { Fragment } from "react";

import type { Place } from "@/components/layouts/locationTrail";
import { Link } from "@/components/ui";
import { paths } from "@/config/paths";
import { useLocationBarStore } from "@/stores";

interface LocationBarProps {
    trail: Place[];
}

const ellipsis = { overflow: "hidden", textOverflow: "ellipsis" } as const;
const linkSx = { fontWeight: 500, textUnderlineOffset: "3px" } as const;

/**
 * 帯の下の、いまの場所を出す行。隠しているあいだは、行を戻すボタンだけを帯の右下に出す。
 * 帯の右の余白と同じく、MUI がダイアログやメニューを開くときの横のずれを直せるように mui-fixed を付ける
 */
export const LocationBar = ({ trail }: LocationBarProps) => {
    const { isHidden, setHidden } = useLocationBarStore();

    if (isHidden) {
        return (
            // 高さを0にして、中身を押し下げずに帯の下へはみ出させる
            <Box
                className="mui-fixed"
                sx={{
                    display: "flex",
                    justifyContent: "flex-end",
                    alignItems: "flex-start",
                    height: 0,
                    px: { xs: 2, sm: 3 },
                }}
            >
                <Button
                    size="small"
                    startIcon={<KeyboardArrowDownIcon />}
                    onClick={() => setHidden(false)}
                    sx={{
                        flex: "none",
                        height: 28,
                        px: 1.5,
                        fontSize: 12,
                        color: "primary.main",
                        bgcolor: "background.paper",
                        borderRadius: "0 0 8px 8px",
                        boxShadow: 2,
                        "&:hover": { bgcolor: "background.paper" },
                    }}
                >
                    現在地を表示
                </Button>
            </Box>
        );
    }

    const [root, ...rest] = trail;
    const RootIcon = root.path === paths.admin.root ? AdminPanelSettingsIcon : HomeIcon;

    return (
        <Box
            component="nav"
            aria-label="現在地"
            className="mui-fixed"
            sx={{
                display: "flex",
                alignItems: "center",
                gap: { xs: 0.25, sm: 0.5 },
                height: 40,
                px: { xs: 2, sm: 3 },
                fontSize: 14,
                whiteSpace: "nowrap",
                color: "text.secondary",
                bgcolor: "background.paper",
                borderBottom: 1,
                borderColor: "divider",
            }}
        >
            <Link to={root.path} sx={{ ...linkSx, display: "flex", alignItems: "center", gap: 0.75, flex: "none" }}>
                <RootIcon sx={{ fontSize: 18 }} />
                {root.label}
            </Link>
            {rest.map((place, index) => (
                <Fragment key={place.path}>
                    <NavigateNextIcon sx={{ fontSize: 18, flex: "none" }} />
                    {index < rest.length - 1 ? (
                        // 幅が足りないときは、いまの画面の名前より先に、途中の名前を縮める
                        <Link to={place.path} sx={{ ...linkSx, ...ellipsis, flex: "0 999999 auto", minWidth: "3em" }}>
                            {place.label}
                        </Link>
                    ) : (
                        <Box component="span" aria-current="page" sx={{ ...ellipsis, minWidth: 0 }}>
                            {place.label}
                        </Box>
                    )}
                </Fragment>
            ))}
            <Box sx={{ flex: "1 0 8px" }} />
            <Button
                size="small"
                startIcon={<KeyboardArrowUpIcon />}
                onClick={() => setHidden(true)}
                sx={{ flex: "none", fontSize: 13, color: "primary.main", mr: -0.625 }}
            >
                隠す
            </Button>
        </Box>
    );
};
