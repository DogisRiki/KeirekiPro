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

import { Button, NarrowList } from "@/components/ui";
import type { DraftSelectedUser } from "@/features/admin";
import { useIsNarrow } from "@/hooks";

const PAGE_SIZE = 10;

interface SelectedUserTableProps {
    /** 選んだ順に並ぶ */
    users: DraftSelectedUser[];
    onRemove: (userId: string) => void;
    onClear: () => void;
}

/**
 * 選んだ利用者は書きかけに持つので、ページの切り替えで API を呼ばない
 */
export const SelectedUserTable = ({ users, onRemove, onClear }: SelectedUserTableProps) => {
    const [page, setPage] = useState(1);
    const isNarrow = useIsNarrow();

    if (users.length === 0) return null;

    const pageCount = Math.ceil(users.length / PAGE_SIZE);
    // 外して人数が減り、今のページが無くなったときは、最後のページを出す
    const currentPage = Math.min(page, pageCount);
    const first = (currentPage - 1) * PAGE_SIZE;
    const pageUsers = users.slice(first, first + PAGE_SIZE);

    const removeButton = (user: DraftSelectedUser) => (
        <IconButton size="small" aria-label={`${user.username} を外す`} onClick={() => onRemove(user.id)}>
            <CancelIcon fontSize="small" />
        </IconButton>
    );

    return (
        <Box sx={{ mt: 2 }}>
            <Box sx={{ display: "flex", alignItems: "center", justifyContent: "space-between", mb: 1 }}>
                <Typography variant="body2">{users.length} 人を選択中</Typography>
                <Button variant="text" onClick={onClear}>
                    すべて外す
                </Button>
            </Box>
            <TableContainer component={Paper} variant="outlined">
                {isNarrow ? (
                    <NarrowList
                        label="選択したユーザー"
                        items={pageUsers}
                        renderItem={(user) => (
                            <Box sx={{ display: "flex", alignItems: "center", gap: 1 }}>
                                <Box sx={{ flexGrow: 1, minWidth: 0 }}>
                                    <Typography sx={{ overflowWrap: "anywhere" }}>{user.username}</Typography>
                                    <Typography
                                        variant="body2"
                                        color="text.secondary"
                                        sx={{ overflowWrap: "anywhere" }}
                                    >
                                        {user.email}
                                    </Typography>
                                </Box>
                                {removeButton(user)}
                            </Box>
                        )}
                    />
                ) : (
                    <Table size="small" aria-label="選択したユーザー">
                        <TableBody>
                            {pageUsers.map((user) => (
                                <TableRow key={user.id}>
                                    <TableCell>{user.username}</TableCell>
                                    <TableCell>{user.email}</TableCell>
                                    <TableCell align="right" padding="checkbox">
                                        {removeButton(user)}
                                    </TableCell>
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
