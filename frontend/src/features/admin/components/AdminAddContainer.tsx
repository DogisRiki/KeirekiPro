import SearchIcon from "@mui/icons-material/Search";
import {
    Box,
    Chip,
    InputAdornment,
    Paper,
    Table,
    TableBody,
    TableCell,
    TableHead,
    TableRow,
    Typography,
} from "@mui/material";
import dayjs from "dayjs";
import { useState } from "react";
import { useNavigate } from "react-router";

import { NoData } from "@/components/errors";
import { Button, Dialog, Loading, TextField } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    ADMIN_CANDIDATE_LIMIT,
    AdminRoleDialog,
    ClippedText,
    LabeledItem,
    NarrowList,
    NO_VALUE,
    PasskeyChip,
    useGrantAdmin,
    useIsNarrow,
    useSearchAdminCandidates,
} from "@/features/admin";
import type { AdminListLocationState } from "@/features/admin";
import { useDebouncedValue } from "@/hooks";
import type { AdminCandidate } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useNotificationStore } from "@/stores";

/** 入れ終えてから探すまでの時間(ミリ秒) */
const SEARCH_DELAY_MS = 300;

const rejectReason = (candidate: AdminCandidate): string | null => {
    if (!candidate.hasPasskey) return "管理者権限の付与には、パスキーの登録が必要です。";
    if (!candidate.hasVerifiedEmail) return "管理者権限の付与には、確認済みのメールアドレスが必要です。";
    return null;
};

export const AdminAddContainer = () => {
    const navigate = useNavigate();
    const isNarrow = useIsNarrow();
    const [inputValue, setInputValue] = useState("");
    const query = useDebouncedValue(inputValue, SEARCH_DELAY_MS).trim();
    const { data, isLoading } = useSearchAdminCandidates(query);
    const setNotification = useNotificationStore((state) => state.setNotification);
    const grant = useGrantAdmin();
    const [target, setTarget] = useState<AdminCandidate | null>(null);
    const [rejected, setRejected] = useState<string | null>(null);

    const select = (candidate: AdminCandidate) => {
        const reason = rejectReason(candidate);
        if (reason === null) setTarget(candidate);
        else setRejected(reason);
    };

    const handleGrant = (userId: string, email: string) => {
        grant.mutate(
            { userId, email },
            {
                onSuccess: ({ mailSent }) => {
                    if (mailSent) setNotification("管理者権限を付与しました。", "success");
                    const state: AdminListLocationState | null = mailSent ? null : { grantMailFailed: true };
                    void navigate(paths.admin.admins, { state });
                },
                onSettled: () => setTarget(null),
            },
        );
    };

    const name = (candidate: AdminCandidate) => candidate.username || NO_VALUE;
    const email = (candidate: AdminCandidate) => candidate.email || NO_VALUE;
    const registeredOn = (candidate: AdminCandidate) => dayjs(candidate.createdAt).format("YYYY/MM/DD");
    const action = (candidate: AdminCandidate) =>
        candidate.isAdmin ? (
            <Chip size="small" label="管理者" color="primary" />
        ) : (
            <Button size="small" variant="outlined" onClick={() => select(candidate)}>
                権限を付与
            </Button>
        );

    const results = () => {
        if (query === "") return <Message text="ユーザー名かメールアドレスを入力してください" />;
        if (isLoading) return <Loading active variant="content" sx={{ minHeight: 200 }} />;
        if (data === undefined) return null;
        if (data.length === 0) return <Message text="該当するユーザーがいません" />;
        return (
            <>
                {data.length >= ADMIN_CANDIDATE_LIMIT && (
                    <Typography variant="body2" color="text.secondary" sx={{ mb: 1 }}>
                        上限の50件を表示しています。条件を絞り込んでください。
                    </Typography>
                )}
                <Paper>
                    {isNarrow ? (
                        <NarrowList
                            label="検索結果"
                            items={data}
                            renderItem={(candidate) => (
                                <>
                                    <Typography sx={{ overflowWrap: "anywhere" }}>{name(candidate)}</Typography>
                                    <Typography
                                        variant="body2"
                                        color="text.secondary"
                                        sx={{ overflowWrap: "anywhere" }}
                                    >
                                        {email(candidate)}
                                    </Typography>
                                    <LabeledItem label="登録日">{registeredOn(candidate)}</LabeledItem>
                                    <LabeledItem label="パスキー">
                                        <PasskeyChip registered={candidate.hasPasskey} />
                                    </LabeledItem>
                                    <Box sx={{ display: "flex", justifyContent: "flex-end", mt: 1 }}>
                                        {action(candidate)}
                                    </Box>
                                </>
                            )}
                        />
                    ) : (
                        <Table aria-label="検索結果" sx={{ tableLayout: "fixed" }}>
                            <TableHead>
                                <TableRow>
                                    <TableCell>ユーザー名</TableCell>
                                    <TableCell>メールアドレス</TableCell>
                                    <TableCell sx={{ width: 130 }}>登録日</TableCell>
                                    <TableCell sx={{ width: 110 }}>パスキー</TableCell>
                                    <TableCell sx={{ width: 150 }} />
                                </TableRow>
                            </TableHead>
                            <TableBody>
                                {data.map((candidate) => (
                                    <TableRow key={candidate.id} sx={{ height: 64 }}>
                                        <TableCell>
                                            <ClippedText>{name(candidate)}</ClippedText>
                                        </TableCell>
                                        <TableCell>
                                            <ClippedText>{email(candidate)}</ClippedText>
                                        </TableCell>
                                        <TableCell>{registeredOn(candidate)}</TableCell>
                                        <TableCell>
                                            <PasskeyChip registered={candidate.hasPasskey} />
                                        </TableCell>
                                        <TableCell align="right">{action(candidate)}</TableCell>
                                    </TableRow>
                                ))}
                            </TableBody>
                        </Table>
                    )}
                </Paper>
            </>
        );
    };

    return (
        <>
            <TextField
                label="ユーザー名かメールアドレス"
                fullWidth
                value={inputValue}
                onChange={(e) => setInputValue(e.target.value)}
                slotProps={{
                    input: {
                        endAdornment: (
                            <InputAdornment position="end">
                                <SearchIcon />
                            </InputAdornment>
                        ),
                    },
                }}
                sx={{ mb: 3 }}
            />
            {results()}
            {rejected !== null && (
                <Dialog
                    open
                    title="管理者権限を付与できません"
                    description={rejected}
                    onClose={() => setRejected(null)}
                />
            )}
            {target && (
                <AdminRoleDialog
                    title="管理者権限の付与"
                    description={`${name(target)}（${target.email}）に管理者権限を付与します。\n確認のため、付与するユーザーのメールアドレスを入力してください。`}
                    emailToConfirm={target.email}
                    isPending={grant.isPending}
                    onClose={() => setTarget(null)}
                    onConfirm={(confirmedEmail) => handleGrant(target.id, confirmedEmail)}
                />
            )}
        </>
    );
};

const Message = ({ text }: { text: string }) => (
    <Box sx={{ py: 8 }}>
        <NoData variant="h6" message={text} />
    </Box>
);
