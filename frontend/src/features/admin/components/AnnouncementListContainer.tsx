import { Box, Paper, Table, TableBody, TableCell, TableHead, TableRow, Typography } from "@mui/material";
import { useEffect } from "react";
import { generatePath, useNavigate, useSearchParams } from "react-router";

import { NoData } from "@/components/errors";
import { Button, Loading } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    ANNOUNCEMENT_PAGE_SIZE,
    AnnouncementStatusChip,
    PageFooter,
    adminLabel,
    channelLabel,
    formatAdminDateTime,
    useAnnouncementList,
} from "@/features/admin";

/**
 * URL の page(1から数える)を、0から数えたページの番号にする。数でないときと1より小さいときは最初のページにする
 */
const toPageIndex = (page: string | null): number => {
    const value = Number(page);
    return Number.isInteger(value) && value >= 1 ? value - 1 : 0;
};

/**
 * 送った記録の一覧
 * - 送信を、作った日時の新しい順に20件ずつ、状態、配信日時、件名、配信方法、種別、作成者で出す
 * - 行を押すと、送った記録の中身の画面を開く
 */
export const AnnouncementListContainer = () => {
    const navigate = useNavigate();
    const [searchParams, setSearchParams] = useSearchParams();
    const pageIndex = toPageIndex(searchParams.get("page"));

    const { data, isLoading, isSuccess } = useAnnouncementList(pageIndex);
    const pageCount = isSuccess ? Math.ceil(data.total / ANNOUNCEMENT_PAGE_SIZE) : 0;
    // 開いていたページが無くなったときは、最後のページに移る
    const isPastLastPage = pageCount > 0 && pageIndex >= pageCount;

    useEffect(() => {
        if (isPastLastPage) {
            setSearchParams({ page: String(pageCount) }, { replace: true });
        }
    }, [isPastLastPage, pageCount, setSearchParams]);

    const header = (
        <Box sx={{ display: "flex", justifyContent: "flex-end", gap: 2, mb: 2 }}>
            <Button variant="outlined" onClick={() => navigate(paths.admin.templates)}>
                テンプレート
            </Button>
            <Button onClick={() => navigate(paths.admin.announcementNew)}>新規配信</Button>
        </Box>
    );

    if (isLoading || isPastLastPage) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />;
    }
    if (!isSuccess) {
        return header;
    }
    if (data.total === 0) {
        return (
            <>
                {header}
                <Box sx={{ display: "flex", justifyContent: "center", py: 8 }}>
                    <NoData variant="h6" message="配信履歴はありません。" />
                </Box>
            </>
        );
    }

    const openAnnouncement = (announcementId: string) => {
        navigate(generatePath(paths.admin.announcementDetail, { id: announcementId }));
    };

    return (
        <>
            {header}
            <Paper>
                <Table aria-label="配信履歴" sx={{ tableLayout: "fixed" }}>
                    <TableHead>
                        <TableRow>
                            <TableCell sx={{ width: 150 }}>ステータス</TableCell>
                            <TableCell sx={{ width: 150 }}>配信日時</TableCell>
                            <TableCell>件名</TableCell>
                            <TableCell sx={{ width: 140 }}>配信方法</TableCell>
                            <TableCell sx={{ width: 180 }}>種別</TableCell>
                            <TableCell sx={{ width: 120 }}>作成者</TableCell>
                        </TableRow>
                    </TableHead>
                    <TableBody>
                        {data.items.map((announcement) => (
                            <TableRow
                                key={announcement.id}
                                hover
                                onClick={() => openAnnouncement(announcement.id)}
                                sx={{ cursor: "pointer" }}
                            >
                                <TableCell>
                                    <AnnouncementStatusChip
                                        status={announcement.status}
                                        progress={announcement.progress}
                                    />
                                </TableCell>
                                <TableCell>
                                    {formatAdminDateTime(announcement.startedAt ?? announcement.scheduledAt)}
                                </TableCell>
                                <TableCell>
                                    {/* 長い件名は1行に収め、収まらない部分を「…」で省く */}
                                    <Typography variant="body2" noWrap title={announcement.title}>
                                        {announcement.title}
                                    </Typography>
                                </TableCell>
                                <TableCell>{channelLabel(announcement.channel)}</TableCell>
                                <TableCell>{announcement.purpose.label}</TableCell>
                                <TableCell>{adminLabel(announcement.createdBy)}</TableCell>
                            </TableRow>
                        ))}
                    </TableBody>
                </Table>
                <PageFooter
                    total={data.total}
                    pageIndex={pageIndex}
                    pageSize={ANNOUNCEMENT_PAGE_SIZE}
                    onChange={(next) => setSearchParams({ page: String(next + 1) })}
                />
            </Paper>
        </>
    );
};
