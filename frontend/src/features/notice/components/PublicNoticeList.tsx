import { Alert, AlertTitle, Box, Link, type SxProps, type Theme, Typography } from "@mui/material";
import { useState } from "react";

import { LinkifiedText } from "@/components/ui";
import { formatNoticeDate, usePublicNotices } from "@/features/notice";
import type { Notice } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 続きを読む前に出す本文の文字数 */
const PREVIEW_LENGTH = 100;

/**
 * 改行と続く空白を1つの空白にした本文の、始めの100文字に「…」を付けたもの。100文字に収まるときは null
 */
const toPreview = (body: string): string | null => {
    const characters = Array.from(body.replace(/\s+/g, " ").trim());
    return characters.length > PREVIEW_LENGTH ? `${characters.slice(0, PREVIEW_LENGTH).join("")}…` : null;
};

/**
 * お知らせ1件。長い本文は始めだけを出し、続きを読むで全体を出す
 */
const PublicNoticeItem = ({ notice }: { notice: Notice }) => {
    const [expanded, setExpanded] = useState(false);
    const preview = toPreview(notice.body);

    return (
        <Box component="li">
            <Typography variant="body2">
                <Box component="span" sx={{ fontWeight: "bold" }}>
                    {notice.title}
                </Box>
                ({formatNoticeDate(notice.sentAt)})
            </Typography>
            <Typography variant="body2" component="div">
                {preview === null || expanded ? (
                    <LinkifiedText text={notice.body} />
                ) : (
                    <>
                        {preview}{" "}
                        <Link component="button" variant="body2" color="inherit" onClick={() => setExpanded(true)}>
                            続きを読む
                        </Link>
                    </>
                )}
            </Typography>
        </Box>
    );
};

type PublicNoticeListProps = {
    /** 欄の外側の余白など */
    sx?: SxProps<Theme>;
};

/**
 * ログインしていない人に出すお知らせの欄
 * - 「全員」宛てのお知らせを、題名、送った日、本文の始めの100文字で出す
 * - お知らせが無いときと、取れなかったときは、欄を出さない
 * - 読んだ記録は残さない
 */
export const PublicNoticeList = ({ sx }: PublicNoticeListProps) => {
    const { data: notices } = usePublicNotices();

    if (!notices || notices.length === 0) {
        return null;
    }

    return (
        <Alert severity="warning" role="region" aria-labelledby="public-notice-title" sx={sx}>
            <AlertTitle id="public-notice-title">お知らせ</AlertTitle>
            <Box component="ul" sx={{ listStyle: "none", m: 0, p: 0, display: "grid", gap: 1.5 }}>
                {notices.map((notice) => (
                    <PublicNoticeItem key={notice.id} notice={notice} />
                ))}
            </Box>
        </Alert>
    );
};
