import { Box, Chip, Paper, Table, TableBody, TableCell, TableHead, TableRow, Typography } from "@mui/material";
import { useState } from "react";
import { useLocation, useNavigate } from "react-router";

import { Button, Dialog, LabeledItem, Loading, NarrowList } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    ADMIN_PAGE_SIZE,
    AdminRoleDialog,
    ClippedText,
    NO_VALUE,
    PageFooter,
    PasskeyChip,
    formatAdminDateTime,
    useAdminList,
    usePageParam,
    useRevokeAdmin,
    useStayWithinPages,
} from "@/features/admin";
import { useIsNarrow } from "@/hooks";
import type { AdminSummary } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useNotificationStore, useUserAuthStore } from "@/stores";

export interface AdminListLocationState {
    /** 管理者を追加する画面で、権限は付与できたがメールを送れなかった */
    grantMailFailed?: boolean;
}

export const AdminListContainer = () => {
    const navigate = useNavigate();
    const { pathname, search, state } = useLocation();
    const { pageIndex, setPageIndex } = usePageParam();
    const { data, isLoading, isSuccess } = useAdminList(pageIndex);
    const isPastLastPage = useStayWithinPages(pageIndex, data?.total, ADMIN_PAGE_SIZE);
    const isNarrow = useIsNarrow();
    const myId = useUserAuthStore((s) => s.user?.id);
    const setNotification = useNotificationStore((s) => s.setNotification);
    const revoke = useRevokeAdmin();
    const [target, setTarget] = useState<AdminSummary | null>(null);
    const [revokeMailFailed, setRevokeMailFailed] = useState(false);
    const grantMailFailed = (state as AdminListLocationState | null)?.grantMailFailed === true;

    const header = (
        <Box sx={{ display: "flex", justifyContent: "flex-end", gap: 2, mb: 2 }}>
            <Button variant="outlined" onClick={() => navigate(paths.admin.roleChanges)}>
                権限変更履歴
            </Button>
            <Button onClick={() => navigate(paths.admin.adminNew)}>管理者を追加</Button>
        </Box>
    );

    const handleRevoke = ({ id }: AdminSummary) => {
        revoke.mutate(id, {
            onSuccess: ({ mailSent }) => {
                if (mailSent) setNotification("管理者権限を解除しました。", "success");
                else setRevokeMailFailed(true);
            },
            onSettled: () => setTarget(null),
        });
    };

    const closeMailFailure = () => {
        setRevokeMailFailed(false);
        if (grantMailFailed) void navigate({ pathname, search }, { replace: true, state: null });
    };

    const name = (admin: AdminSummary) => admin.username || NO_VALUE;
    const email = (admin: AdminSummary) => admin.email || NO_VALUE;
    const selfChip = <Chip size="small" variant="outlined" label="自分" />;
    const revokeButton = (admin: AdminSummary) => (
        <Button
            size="small"
            variant="outlined"
            color="error"
            disabled={admin.id === myId}
            onClick={() => setTarget(admin)}
        >
            権限を解除
        </Button>
    );

    const list = () => {
        if (isLoading || isPastLastPage) {
            return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />;
        }
        if (!isSuccess) {
            return header;
        }
        return (
            <>
                {header}
                <Paper>
                    {isNarrow ? (
                        <NarrowList
                            label="管理者一覧"
                            items={data.items}
                            renderItem={(admin) => (
                                <>
                                    <Box sx={{ display: "flex", gap: 1, alignItems: "center" }}>
                                        <Typography sx={{ overflowWrap: "anywhere" }}>{name(admin)}</Typography>
                                        {admin.id === myId && selfChip}
                                    </Box>
                                    <Typography
                                        variant="body2"
                                        color="text.secondary"
                                        sx={{ overflowWrap: "anywhere" }}
                                    >
                                        {email(admin)}
                                    </Typography>
                                    <LabeledItem label="権限付与日時">
                                        {formatAdminDateTime(admin.grantedAt)}
                                    </LabeledItem>
                                    <LabeledItem label="パスキー">
                                        <PasskeyChip registered={admin.hasPasskey} />
                                    </LabeledItem>
                                    <Box sx={{ display: "flex", justifyContent: "flex-end", mt: 1 }}>
                                        {revokeButton(admin)}
                                    </Box>
                                </>
                            )}
                        />
                    ) : (
                        <Table aria-label="管理者一覧" sx={{ tableLayout: "fixed" }}>
                            <TableHead>
                                <TableRow>
                                    <TableCell>ユーザー名</TableCell>
                                    <TableCell>メールアドレス</TableCell>
                                    <TableCell sx={{ width: 170 }}>権限付与日時</TableCell>
                                    <TableCell sx={{ width: 110 }}>パスキー</TableCell>
                                    <TableCell sx={{ width: 190 }} />
                                </TableRow>
                            </TableHead>
                            <TableBody>
                                {data.items.map((admin) => (
                                    <TableRow key={admin.id} sx={{ height: 64 }}>
                                        <TableCell>
                                            <Box sx={{ display: "flex", gap: 1, alignItems: "center" }}>
                                                <ClippedText>{name(admin)}</ClippedText>
                                                {admin.id === myId && selfChip}
                                            </Box>
                                        </TableCell>
                                        <TableCell>
                                            <ClippedText>{email(admin)}</ClippedText>
                                        </TableCell>
                                        <TableCell>{formatAdminDateTime(admin.grantedAt)}</TableCell>
                                        <TableCell>
                                            <PasskeyChip registered={admin.hasPasskey} />
                                        </TableCell>
                                        <TableCell align="right">{revokeButton(admin)}</TableCell>
                                    </TableRow>
                                ))}
                            </TableBody>
                        </Table>
                    )}
                    <PageFooter
                        total={data.total}
                        pageIndex={pageIndex}
                        pageSize={ADMIN_PAGE_SIZE}
                        onChange={setPageIndex}
                    />
                </Paper>
            </>
        );
    };

    return (
        <>
            {list()}
            {target && (
                <AdminRoleDialog
                    title="管理者権限の解除"
                    description={`${name(target)}（${email(target)}）の管理者権限を解除します。`}
                    isPending={revoke.isPending}
                    onClose={() => setTarget(null)}
                    onConfirm={() => handleRevoke(target)}
                />
            )}
            {(grantMailFailed || revokeMailFailed) && (
                <Dialog
                    open
                    title="通知メールの送信エラー"
                    description={`管理者権限を${revokeMailFailed ? "解除" : "付与"}しましたが、通知メールを送信できませんでした。`}
                    onClose={closeMailFailure}
                />
            )}
        </>
    );
};
