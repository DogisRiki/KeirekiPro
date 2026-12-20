import CancelIcon from "@mui/icons-material/Cancel";
import {
    Box,
    IconButton,
    Pagination,
    Paper,
    Table,
    TableBody,
    TableCell,
    TableContainer,
    TableRow,
    Typography,
} from "@mui/material";
import { useState } from "react";

import { Button } from "@/components/ui";
import type { DraftSelectedUser } from "@/features/admin";

/** 表の1ページに出す人数 */
const PAGE_SIZE = 10;

interface SelectedUserTableProps {
    /** 選んだ利用者。選んだ順に並ぶ */
    users: DraftSelectedUser[];
    /** 1人を外す */
    onRemove: (userId: string) => void;
    /** すべて外す */
    onClear: () => void;
}

/**
 * 送り先に選んだ利用者の表
 * ユーザー名とメールアドレスを10人ずつ出す。選んだ利用者は書きかけに持つので、ページの切り替えで API を呼ばない
 */
export const SelectedUserTable = ({ users, onRemove, onClear }: SelectedUserTableProps) => {
    const [page, setPage] = useState(1);

    if (users.length === 0) return null;

    const pageCount = Math.ceil(users.length / PAGE_SIZE);
    // 外して人数が減り、今のページが無くなったときは、最後のページを出す
    const currentPage = Math.min(page, pageCount);
    const first = (currentPage - 1) * PAGE_SIZE;
    const pageUsers = users.slice(first, first + PAGE_SIZE);

    return (
        <Box sx={{ mt: 2 }}>
            <Box sx={{ display: "flex", alignItems: "center", justifyContent: "space-between", mb: 1 }}>
                <Typography variant="body2">{users.length} 人を選択中</Typography>
                <Button variant="text" onClick={onClear}>
                    すべて外す
                </Button>
            </Box>
            <TableContainer component={Paper} variant="outlined">
                <Table size="small" aria-label="選択したユーザー">
                    <TableBody>
                        {pageUsers.map((user) => (
                            <TableRow key={user.id}>
                                <TableCell>{user.username}</TableCell>
                                <TableCell>{user.email}</TableCell>
                                <TableCell align="right" padding="checkbox">
                                    <IconButton
                                        size="small"
                                        aria-label={`${user.username} を外す`}
                                        onClick={() => onRemove(user.id)}
                                    >
                                        <CancelIcon fontSize="small" />
                                    </IconButton>
                                </TableCell>
                            </TableRow>
                        ))}
                    </TableBody>
                </Table>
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
                        全 {users.length} 人中 {first + 1}〜{first + pageUsers.length} 人を表示
                    </Typography>
                    {pageCount > 1 && (
                        <Pagination
                            count={pageCount}
                            page={currentPage}
                            onChange={(_, next) => setPage(next)}
                            color="primary"
                            getItemAriaLabel={(type, itemPage) =>
                                type === "page"
                                    ? `${itemPage}ページ目へ`
                                    : type === "previous"
                                      ? "前のページへ"
                                      : "次のページへ"
                            }
                        />
                    )}
                </Box>
            </TableContainer>
        </Box>
    );
};
