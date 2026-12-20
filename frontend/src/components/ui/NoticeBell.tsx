import NotificationsIcon from "@mui/icons-material/Notifications";
import { Badge, IconButton } from "@mui/material";
import { useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { useGetUnreadNoticeCount } from "@/hooks";

/**
 * 上部の帯に置く、お知らせの一覧への入口。
 * 読んでいないお知らせが1件以上あるときは数を出し、0件のときと数を取れなかったときは鈴だけを出す
 */
export const NoticeBell = () => {
    const navigate = useNavigate();
    const { data: count } = useGetUnreadNoticeCount();
    const hasUnread = count !== undefined && count > 0;

    return (
        <IconButton
            color="inherit"
            aria-label={hasUnread ? `お知らせ(未読 ${count} 件)` : "お知らせ"}
            onClick={() => navigate(paths.notices.list)}
        >
            {hasUnread ? (
                <Badge badgeContent={count} color="error">
                    <NotificationsIcon />
                </Badge>
            ) : (
                <NotificationsIcon />
            )}
        </IconButton>
    );
};
