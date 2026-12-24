import {
    Box,
    Chip,
    Link,
    Pagination,
    Paper,
    Table,
    TableBody,
    TableCell,
    TableHead,
    TableRow,
    Typography,
} from "@mui/material";
import { useEffect } from "react";
import { Link as RouterLink, useNavigate, useSearchParams } from "react-router";

import { NoData } from "@/components/errors";
import { LabeledItem, Loading, NarrowList } from "@/components/ui";
import { paths } from "@/config/paths";
import { formatNoticeDate, NOTICE_PAGE_SIZE, useNoticeList } from "@/features/notice";
import { useIsNarrow } from "@/hooks";
import type { NoticeSummary } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * URL の page(1から数える)を、0から数えたページの番号にする。数でないときと1より小さいときは最初のページにする
 */
const toPageIndex = (page: string | null): number => {
    const value = Number(page);
    return Number.isInteger(value) && value >= 1 ? value - 1 : 0;
};

const ReadStatus = ({ read }: { read: boolean }) =>
    read ? (
        <Typography variant="body2" color="text.secondary">
            既読
        </Typography>
    ) : (
        <Chip label="未読" size="small" color="primary" />
    );

const NoticeTitleLink = ({ notice }: { notice: NoticeSummary }) => (
    <Link
        component={RouterLink}
        to={paths.notices.detail.replace(":id", notice.id)}
        color="inherit"
        underline="hover"
        sx={{ fontWeight: notice.read ? "normal" : "bold" }}
        // 行を押したときの移動と重ならないようにする
        onClick={(event) => event.stopPropagation()}
    >
        {notice.title}
    </Link>
);

/**
 * 一覧を出しただけでは、読んだ記録を残さない
 */
export const NoticeListContainer = () => {
    const navigate = useNavigate();
    const [searchParams, setSearchParams] = useSearchParams();
    const pageIndex = toPageIndex(searchParams.get("page"));
    const isNarrow = useIsNarrow();

    const { data, isLoading, isSuccess } = useNoticeList(pageIndex);
    const pageCount = isSuccess ? Math.ceil(data.total / NOTICE_PAGE_SIZE) : 0;
    // 表示を終える日時を過ぎたお知らせなどで、開いていたページが無くなったときは、最後のページに移る
    const isPastLastPage = pageCount > 0 && pageIndex >= pageCount;

    useEffect(() => {
        if (isPastLastPage) {
            setSearchParams({ page: String(pageCount) }, { replace: true });
        }
    }, [isPastLastPage, pageCount, setSearchParams]);

    if (isLoading || isPastLastPage) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />;
    }
    if (!isSuccess) {
        return null;
    }
    if (data.total === 0) {
        return (
            <Box sx={{ display: "flex", justifyContent: "center", py: 8 }}>
                <NoData variant="h6" message="お知らせはありません。" />
            </Box>
        );
    }

    const first = pageIndex * NOTICE_PAGE_SIZE + 1;
    const last = Math.min((pageIndex + 1) * NOTICE_PAGE_SIZE, data.total);

    const openNotice = (noticeId: string) => {
        navigate(paths.notices.detail.replace(":id", noticeId));
    };

    return (
        <Paper>
            {isNarrow ? (
                <NarrowList
                    label="お知らせ"
                    items={data.items}
                    onItemClick={({ id }) => openNotice(id)}
                    renderItem={(notice) => (
                        <>
                            <Box sx={{ display: "flex", alignItems: "center", gap: 1 }}>
                                <ReadStatus read={notice.read} />
                                <Typography variant="body2" color="text.secondary">
                                    {formatNoticeDate(notice.sentAt)}
                                </Typography>
                            </Box>
                            <Typography sx={{ mt: 0.5, overflowWrap: "anywhere" }}>
                                <NoticeTitleLink notice={notice} />
                            </Typography>
                            <LabeledItem label="種別">{notice.purpose.label}</LabeledItem>
                        </>
                    )}
                />
            ) : (
                <Table>
                    <TableHead>
                        <TableRow>
                            <TableCell sx={{ width: 80 }} />
                            <TableCell>タイトル</TableCell>
                            <TableCell sx={{ width: 120 }}>日付</TableCell>
                            <TableCell sx={{ width: 200 }}>種別</TableCell>
                        </TableRow>
                    </TableHead>
                    <TableBody>
                        {data.items.map((notice) => (
                            <TableRow
                                key={notice.id}
                                hover
                                onClick={() => openNotice(notice.id)}
                                sx={{ cursor: "pointer" }}
                            >
                                <TableCell>
                                    <ReadStatus read={notice.read} />
                                </TableCell>
                                <TableCell>
                                    <NoticeTitleLink notice={notice} />
                                </TableCell>
                                <TableCell>{formatNoticeDate(notice.sentAt)}</TableCell>
                                <TableCell>{notice.purpose.label}</TableCell>
                            </TableRow>
                        ))}
                    </TableBody>
                </Table>
            )}
            <Box
                sx={{
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "space-between",
                    flexWrap: "wrap",
                    gap: 1,
                    px: 2,
                    py: 1.5,
                }}
            >
                <Typography variant="body2" color="text.secondary">
                    全 {data.total} 件中 {first}〜{last} 件を表示
                </Typography>
                {pageCount > 1 && (
                    <Pagination
                        count={pageCount}
                        page={pageIndex + 1}
                        onChange={(_, page) => setSearchParams({ page: String(page) })}
                        color="primary"
                        getItemAriaLabel={(type, page) =>
                            type === "page"
                                ? `${page}ページ目へ`
                                : type === "previous"
                                  ? "前のページへ"
                                  : "次のページへ"
                        }
                    />
                )}
            </Box>
        </Paper>
    );
};
