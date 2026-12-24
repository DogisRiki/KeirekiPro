import NotificationsIcon from "@mui/icons-material/Notifications";
import { Badge, IconButton } from "@mui/material";
import { useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef } from "react";
import { useLocation, useNavigate } from "react-router";

import { paths } from "@/config/paths";
import { NOTICE_LIST_QUERY_KEY, UNREAD_NOTICE_COUNT_QUERY_KEY, useGetUnreadNoticeCount } from "@/hooks";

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

    // 鈴は画面を移っても残り続けるので、移るたびに取り直さないと、新しく届いたお知らせを数えず、
    // 掲載を終えたお知らせを数え続ける。
    // 決まった間隔では取り直さない。通信が一時的に切れると、共通の誤りの扱いが、入力の途中でもエラーの画面に移すため
    useEffect(() => {
        if (countedPathname.current === pathname) return;
        countedPathname.current = pathname;
        void queryClient.invalidateQueries({ queryKey: UNREAD_NOTICE_COUNT_QUERY_KEY });
    }, [pathname, queryClient]);

    const openNoticeList = () => {
        // 一覧を開いているときに押しても、画面を移らないので、ここで取り直す
        if (pathname === paths.notices.list) {
            void queryClient.invalidateQueries({ queryKey: NOTICE_LIST_QUERY_KEY });
            void queryClient.invalidateQueries({ queryKey: UNREAD_NOTICE_COUNT_QUERY_KEY });
        }
        void navigate(paths.notices.list);
    };

    return (
        <IconButton
            color="inherit"
            aria-label={hasUnread ? `お知らせ(未読 ${count} 件)` : "お知らせ"}
            onClick={openNoticeList}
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
