import { Box, Pagination, Typography } from "@mui/material";

interface PageFooterProps {
    /** 全体の件数 */
    total: number;
    /** 0から数えたページの番号 */
    pageIndex: number;
    /** 1ページの件数 */
    pageSize: number;
    /** 押したページの番号(0から数える)を受け取る */
    onChange: (pageIndex: number) => void;
}

/**
 * 表の下の「全 N 件中 a〜b 件を表示」とページの切り替え
 */
export const PageFooter = ({ total, pageIndex, pageSize, onChange }: PageFooterProps) => {
    const pageCount = Math.ceil(total / pageSize);
    const first = total === 0 ? 0 : pageIndex * pageSize + 1;
    const last = Math.min((pageIndex + 1) * pageSize, total);
    return (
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
                全 {total.toLocaleString()} 件中 {first.toLocaleString()}〜{last.toLocaleString()} 件を表示
            </Typography>
            {pageCount > 1 && (
                <Pagination
                    count={pageCount}
                    page={pageIndex + 1}
                    onChange={(_, page) => onChange(page - 1)}
                    color="primary"
                    getItemAriaLabel={(type, page) =>
                        type === "page" ? `${page}ページ目へ` : type === "previous" ? "前のページへ" : "次のページへ"
                    }
                />
            )}
        </Box>
    );
};
