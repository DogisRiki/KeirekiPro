import { Box, Paper, Table, TableBody, TableCell, TableHead, TableRow, Typography } from "@mui/material";
import { generatePath, useNavigate } from "react-router";

import { NoData } from "@/components/errors";
import { Button, LabeledItem, Loading, NarrowList } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    ANNOUNCEMENT_PAGE_SIZE,
    AnnouncementStatusChip,
    PageFooter,
    adminLabel,
    channelLabel,
    formatAdminDateTime,
    useAnnouncementList,
    usePageParam,
    useStayWithinPages,
} from "@/features/admin";
import { useIsNarrow } from "@/hooks";

export const AnnouncementListContainer = () => {
    const navigate = useNavigate();
    const { pageIndex, setPageIndex } = usePageParam();

    const { data, isLoading, isSuccess } = useAnnouncementList(pageIndex);
    const isPastLastPage = useStayWithinPages(pageIndex, data?.total, ANNOUNCEMENT_PAGE_SIZE);
    const isNarrow = useIsNarrow();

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
                {isNarrow ? (
                    <NarrowList
                        label="配信履歴"
                        items={data.items}
                        onItemClick={({ id }) => openAnnouncement(id)}
                        renderItem={({
                            status,
                            progress,
                            startedAt,
                            scheduledAt,
                            title,
                            channel,
                            purpose,
                            createdBy,
                        }) => (
                            <>
                                <Box sx={{ display: "flex", alignItems: "center", flexWrap: "wrap", gap: 1 }}>
                                    <AnnouncementStatusChip status={status} progress={progress} />
                                    <Typography variant="body2" color="text.secondary">
                                        {formatAdminDateTime(startedAt ?? scheduledAt)}
                                    </Typography>
                                </Box>
                                <Typography sx={{ mt: 0.5, overflowWrap: "anywhere" }}>{title}</Typography>
                                <LabeledItem label="配信方法">{channelLabel(channel)}</LabeledItem>
                                <LabeledItem label="種別">{purpose.label}</LabeledItem>
                                <LabeledItem label="作成者">{adminLabel(createdBy)}</LabeledItem>
                            </>
                        )}
                    />
                ) : (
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
                )}
                <PageFooter
                    total={data.total}
                    pageIndex={pageIndex}
                    pageSize={ANNOUNCEMENT_PAGE_SIZE}
                    onChange={setPageIndex}
                />
            </Paper>
        </>
    );
};
