import { Box, Paper, Table, TableBody, TableCell, TableHead, TableRow, Tooltip, Typography } from "@mui/material";
import { useEffect } from "react";
import { generatePath, useNavigate, useSearchParams } from "react-router";

import { NoData } from "@/components/errors";
import { Button, Loading } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    ANNOUNCEMENT_TEMPLATE_PAGE_SIZE,
    PageFooter,
    formatAdminDateTime,
    useAnnouncementTemplateList,
} from "@/features/admin";

/**
 * URL の page(1から数える)を、0から数えたページの番号にする。数でないときと1より小さいときは最初のページにする
 */
const toPageIndex = (page: string | null): number => {
    const value = Number(page);
    return Number.isInteger(value) && value >= 1 ? value - 1 : 0;
};

/**
 * テンプレートの一覧
 * - テンプレートを、名前の順に20件ずつ、名前、重要なお知らせかどうか、直した日時で出す
 * - 長い名前は1行に収め、収まらない部分を「…」で省き、マウスを重ねると全文を出す
 * - 行を押すと、そのテンプレートの編集の画面を開く
 */
export const TemplateListContainer = () => {
    const navigate = useNavigate();
    const [searchParams, setSearchParams] = useSearchParams();
    const pageIndex = toPageIndex(searchParams.get("page"));

    const { data, isLoading, isSuccess } = useAnnouncementTemplateList(pageIndex);
    const pageCount = isSuccess ? Math.ceil(data.total / ANNOUNCEMENT_TEMPLATE_PAGE_SIZE) : 0;
    // 開いていたページが無くなったときは、最後のページに移る
    const isPastLastPage = pageCount > 0 && pageIndex >= pageCount;

    useEffect(() => {
        if (isPastLastPage) {
            setSearchParams({ page: String(pageCount) }, { replace: true });
        }
    }, [isPastLastPage, pageCount, setSearchParams]);

    const header = (
        <Box sx={{ display: "flex", justifyContent: "flex-end", mb: 2 }}>
            <Button onClick={() => navigate(paths.admin.templateNew)}>新規作成</Button>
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
                    <NoData variant="h6" message="テンプレートはありません。" />
                </Box>
            </>
        );
    }

    return (
        <>
            {header}
            <Paper>
                <Table aria-label="テンプレート" sx={{ tableLayout: "fixed" }}>
                    <TableHead>
                        <TableRow>
                            <TableCell>テンプレート名</TableCell>
                            <TableCell sx={{ width: 80 }}>重要</TableCell>
                            <TableCell sx={{ width: 160 }}>更新日時</TableCell>
                        </TableRow>
                    </TableHead>
                    <TableBody>
                        {data.items.map((template) => (
                            <TableRow
                                key={template.id}
                                hover
                                onClick={() => navigate(generatePath(paths.admin.templateEdit, { id: template.id }))}
                                sx={{ cursor: "pointer" }}
                            >
                                <TableCell>
                                    <Tooltip title={template.name} placement="bottom-start">
                                        <Typography variant="body2" noWrap>
                                            {template.name}
                                        </Typography>
                                    </Tooltip>
                                </TableCell>
                                <TableCell>{template.important ? "はい" : "いいえ"}</TableCell>
                                <TableCell>{formatAdminDateTime(template.updatedAt)}</TableCell>
                            </TableRow>
                        ))}
                    </TableBody>
                </Table>
                <PageFooter
                    total={data.total}
                    pageIndex={pageIndex}
                    pageSize={ANNOUNCEMENT_TEMPLATE_PAGE_SIZE}
                    onChange={(next) => setSearchParams({ page: String(next + 1) })}
                />
            </Paper>
        </>
    );
};
