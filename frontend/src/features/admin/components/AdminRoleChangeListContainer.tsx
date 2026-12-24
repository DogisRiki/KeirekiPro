import { Box, Paper, Table, TableBody, TableCell, TableHead, TableRow, Typography } from "@mui/material";

import { NoData } from "@/components/errors";
import { Loading, NarrowList } from "@/components/ui";
import {
    ADMIN_PAGE_SIZE,
    ClippedText,
    PageFooter,
    ROLE_CHANGE_LABELS,
    formatAdminDateTime,
    personEmail,
    personName,
    useAdminRoleChangeList,
    usePageParam,
    useStayWithinPages,
} from "@/features/admin";
import { useIsNarrow } from "@/hooks";

const NarrowRow = ({ label, value }: { label: string; value: string }) => (
    <Box sx={{ display: "flex", gap: 1, mt: 0.5 }}>
        <Typography variant="caption" color="text.secondary" sx={{ width: 92, flexShrink: 0, pt: 0.25 }}>
            {label}
        </Typography>
        <Typography variant="body2" sx={{ overflowWrap: "anywhere" }}>
            {value}
        </Typography>
    </Box>
);

export const AdminRoleChangeListContainer = () => {
    const { pageIndex, setPageIndex } = usePageParam();
    const { data, isLoading, isSuccess } = useAdminRoleChangeList(pageIndex);
    const isPastLastPage = useStayWithinPages(pageIndex, data?.total, ADMIN_PAGE_SIZE);
    const isNarrow = useIsNarrow();

    if (isLoading || isPastLastPage) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />;
    }
    if (!isSuccess) {
        return null;
    }
    if (data.total === 0) {
        return (
            <Box sx={{ py: 8 }}>
                <NoData variant="h6" message="変更履歴がありません" />
            </Box>
        );
    }

    return (
        <Paper>
            {isNarrow ? (
                <NarrowList
                    label="権限変更履歴"
                    items={data.items}
                    renderItem={({ type, changedAt, actor, target }) => (
                        <>
                            <Typography variant="caption" color="text.secondary">
                                {formatAdminDateTime(changedAt)}
                            </Typography>
                            <Typography>{ROLE_CHANGE_LABELS[type]}</Typography>
                            <NarrowRow label="操作者" value={personName(actor)} />
                            <NarrowRow label="メールアドレス" value={personEmail(actor)} />
                            <Box sx={{ mt: 1 }} />
                            <NarrowRow label="対象者" value={personName(target)} />
                            <NarrowRow label="メールアドレス" value={personEmail(target)} />
                        </>
                    )}
                />
            ) : (
                <Table aria-label="権限変更履歴" sx={{ tableLayout: "fixed" }}>
                    <TableHead>
                        <TableRow>
                            <TableCell sx={{ width: 155 }}>日時</TableCell>
                            <TableCell sx={{ width: 185 }}>操作</TableCell>
                            <TableCell>操作者</TableCell>
                            <TableCell sx={{ width: 255 }}>操作者のメールアドレス</TableCell>
                            <TableCell>対象者</TableCell>
                            <TableCell sx={{ width: 255 }}>対象者のメールアドレス</TableCell>
                        </TableRow>
                    </TableHead>
                    <TableBody>
                        {data.items.map(({ id, type, changedAt, actor, target }) => (
                            <TableRow key={id} sx={{ height: 64 }}>
                                <TableCell>{formatAdminDateTime(changedAt)}</TableCell>
                                <TableCell>{ROLE_CHANGE_LABELS[type]}</TableCell>
                                <TableCell>
                                    <ClippedText>{personName(actor)}</ClippedText>
                                </TableCell>
                                <TableCell>
                                    <ClippedText>{personEmail(actor)}</ClippedText>
                                </TableCell>
                                <TableCell>
                                    <ClippedText>{personName(target)}</ClippedText>
                                </TableCell>
                                <TableCell>
                                    <ClippedText>{personEmail(target)}</ClippedText>
                                </TableCell>
                            </TableRow>
                        ))}
                    </TableBody>
                </Table>
            )}
            <PageFooter total={data.total} pageIndex={pageIndex} pageSize={ADMIN_PAGE_SIZE} onChange={setPageIndex} />
        </Paper>
    );
};
