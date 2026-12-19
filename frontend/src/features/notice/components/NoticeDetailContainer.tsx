import { Paper, Typography } from "@mui/material";
import { useEffect, useRef } from "react";
import { useParams } from "react-router";

import { LinkifiedText, Loading } from "@/components/ui";
import { formatNoticeDate, useMarkNoticeAsRead, useNotice } from "@/features/notice";

/**
 * 開いたお知らせ
 * - 本文の URL はリンクにして出す
 * - 本文を出したあとに、読んだ記録を1回だけ残す
 */
export const NoticeDetailContainer = () => {
    const { id = "" } = useParams<{ id: string }>();
    const { data: notice, isLoading, isSuccess } = useNotice(id);
    const { mutate: markAsRead } = useMarkNoticeAsRead();
    // 読んだ記録を残したお知らせ。描き直しや開発時の2回の実行で、同じお知らせの記録を重ねて送らない
    const markedNoticeId = useRef<string | null>(null);

    useEffect(() => {
        if (!isSuccess || markedNoticeId.current === notice.id) return;
        markedNoticeId.current = notice.id;
        markAsRead(notice.id);
    }, [isSuccess, notice, markAsRead]);

    if (isLoading) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />;
    }
    if (!isSuccess) {
        return null;
    }

    return (
        <Paper sx={{ p: 3 }}>
            <Typography variant="body2" color="text.secondary">
                {formatNoticeDate(notice.sentAt)} ・ {notice.purpose.label}
            </Typography>
            <Typography variant="h5" component="h2" sx={{ mt: 1, mb: 3 }}>
                {notice.title}
            </Typography>
            <Typography component="div" variant="body1">
                <LinkifiedText text={notice.body} />
            </Typography>
        </Paper>
    );
};
