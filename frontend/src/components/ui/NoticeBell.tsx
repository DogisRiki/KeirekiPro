import NotificationsIcon from "@mui/icons-material/Notifications";
import { Badge, IconButton } from "@mui/material";
import { useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef } from "react";
import { useLocation, useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { UNREAD_NOTICE_COUNT_QUERY_KEY, useGetUnreadNoticeCount } from "@/hooks";

/**
 * 読んでいないお知らせが1件以上あるときは数を出し、0件のときと数を取れなかったときは鈴だけを出す
 */
export const NoticeBell = () => {
    const navigate = useNavigate();
    const { data: count } = useGetUnreadNoticeCount();
    const hasUnread = count !== undefined && count > 0;
    const queryClient = useQueryClient();
    const { pathname } = useLocation();
    const countedPathname = useRef(pathname);

    // 鈴は画面を移っても残り続けるので、移るたびに取り直さないと、掲載を終えたお知らせを数え続ける。
    // 0件のときは、掲載の終わりで減る数が無いので取り直さない
    useEffect(() => {
        if (countedPathname.current === pathname) return;
        countedPathname.current = pathname;
        if (hasUnread) void queryClient.invalidateQueries({ queryKey: UNREAD_NOTICE_COUNT_QUERY_KEY });
    }, [pathname, hasUnread, queryClient]);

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
