import { Alert, Box, Typography } from "@mui/material";
import dayjs from "dayjs";
import { useState, type ReactNode } from "react";
import { useNavigate, useParams } from "react-router";

import { Button, Dialog, Loading } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    AnnouncementSection,
    AnnouncementStatusChip,
    CountBox,
    DetailTable,
    RecipientTable,
    adminLabel,
    channelLabel,
    formatAdminDateTime,
    useAnnouncementDetail,
    useCancelAnnouncement,
    useWithdrawAnnouncementNotice,
} from "@/features/admin";
import type { AnnouncementDetail } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useNotificationStore } from "@/stores";

/** 中身の画面で、してよいかを尋ねる操作 */
type PendingAction = "cancel" | "withdraw";

/** 尋ねる画面の題と文 */
const CONFIRM_TEXTS: Record<PendingAction, { title: string; description: string }> = {
    cancel: { title: "予約をキャンセル", description: "この予約をキャンセルしますか?" },
    withdraw: {
        title: "掲載を終了する",
        description: "このお知らせの掲載を終了しますか?終了すると、ユーザーにお知らせが表示されなくなります。",
    },
};

/** 取り消しが 409 を返したあと、読み直した状態に合わせて出す文 */
const ALREADY_CANCELLED_MESSAGE = "この予約は既にキャンセルされています。";
const ALREADY_STARTED_MESSAGE = "この配信は既に開始されているため、キャンセルできません。";
/** 取り下げが 409 を返したときに出す文 */
const ALREADY_WITHDRAWN_MESSAGE = "このお知らせは既に掲載を終了しています。";

/**
 * 送り先の決め方を、中身の画面に出す文にする
 * @param audience 送信の送り先の決め方
 */
const audienceText = ({
    type,
    filterLabel,
    filterValueLabel,
    selectedUsers,
    withdrawnSelectedCount,
}: AnnouncementDetail["audience"]) => {
    switch (type) {
        case "selected": {
            const withdrawn = withdrawnSelectedCount > 0 ? `(うち退会済み ${withdrawnSelectedCount} 人)` : "";
            return `ユーザーを指定: ${selectedUsers.length + withdrawnSelectedCount} 人${withdrawn}`;
        }
        case "filter":
            return `条件で絞り込み: ${filterLabel}${filterValueLabel === "" ? "" : `(${filterValueLabel})`}`;
        default:
            return "全ユーザー";
    }
};

/**
 * 掲載終了日の欄。取り下げたときは取り下げた日時と管理者を、表示を終える日を過ぎてお知らせを出さなかったときは案内を付ける
 * @param detail 送信の中身
 */
const displayUntilText = (detail: AnnouncementDetail & { notice: NonNullable<AnnouncementDetail["notice"]> }) => {
    const date = dayjs(detail.notice.displayUntil).format("YYYY/MM/DD");
    const withdrawn =
        detail.noticeWithdrawnAt !== null && detail.noticeWithdrawnBy !== null
            ? ` ・ ${formatAdminDateTime(detail.noticeWithdrawnAt)} に ${adminLabel(detail.noticeWithdrawnBy)} が掲載を終了しました`
            : "";
    return (
        <>
            {date}
            {withdrawn}
            {detail.noticeSkippedExpired && (
                <Typography variant="body2" color="text.secondary" sx={{ mt: 0.5 }}>
                    掲載終了日を過ぎていたため、お知らせは表示していません。
                </Typography>
            )}
        </>
    );
};

/**
 * 状態の欄。送っている途中は、送り終えた宛先の数と残りの数を付ける
 * @param detail 送信の中身
 */
const statusCell = (detail: AnnouncementDetail): ReactNode => (
    <Box sx={{ display: "flex", alignItems: "center", gap: 1, flexWrap: "wrap" }}>
        <AnnouncementStatusChip status={detail.status} />
        {detail.status === "sending" && (
            <Typography variant="body2">
                配信済み {detail.progress.done.toLocaleString()} / 残り {detail.progress.remaining.toLocaleString()}
            </Typography>
        )}
    </Box>
);

/** 小さい見出し */
const SubHeading = ({ children }: { children: ReactNode }) => (
    <Typography variant="subtitle1" component="h3" sx={{ fontWeight: "bold", mt: 1, mb: 1 }}>
        {children}
    </Typography>
);

/**
 * 送った記録の中身の画面
 * 上から、送信の情報、配信内容、配信結果、配信先の4つの枠を出す。
 * 予約中は予約の取り消しを、取り消した送信はこの内容での新規作成を、お知らせを出している送信は掲載の終了を出す
 */
export const AnnouncementDetailContainer = () => {
    const { id = "" } = useParams<{ id: string }>();
    const navigate = useNavigate();
    const detail = useAnnouncementDetail(id, { pollWhileSending: true });
    const cancel = useCancelAnnouncement();
    const withdraw = useWithdrawAnnouncementNotice();
    const setNotification = useNotificationStore((state) => state.setNotification);
    const [pendingAction, setPendingAction] = useState<PendingAction | null>(null);
    const [conflictMessage, setConflictMessage] = useState<string | null>(null);

    if (detail.isPending) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />;
    }
    if (!detail.isSuccess) {
        return null;
    }
    const announcement = detail.data;
    // 送る手段に無いほう(メールかお知らせ)は、答えが null になる。メールを送れない利用者にだけ出したお知らせも、お知らせとして出す
    const mail = announcement.mail;
    const notice = announcement.notice;
    const started = announcement.status === "sending" || announcement.status === "sent";
    const canWithdraw =
        notice !== null && started && announcement.noticeWithdrawnAt === null && !announcement.noticeSkippedExpired;
    const busy = cancel.isPending || withdraw.isPending;

    const runCancel = () => {
        setConflictMessage(null);
        cancel.mutate(announcement.id, {
            onSuccess: () => setNotification("予約をキャンセルしました。", "success"),
            onError: async (error: ApiError) => {
                if (error.status !== 409) return;
                const reloaded = await detail.refetch();
                setConflictMessage(
                    reloaded.data?.status === "cancelled" ? ALREADY_CANCELLED_MESSAGE : ALREADY_STARTED_MESSAGE,
                );
            },
        });
    };

    const runWithdraw = () => {
        setConflictMessage(null);
        withdraw.mutate(announcement.id, {
            onSuccess: () => setNotification("お知らせの掲載を終了しました。", "success"),
            onError: async (error: ApiError) => {
                if (error.status !== 409) return;
                setConflictMessage(ALREADY_WITHDRAWN_MESSAGE);
                await detail.refetch();
            },
        });
    };

    const handleConfirm = (confirmed: boolean) => {
        const action = pendingAction;
        setPendingAction(null);
        if (!confirmed) return;
        if (action === "cancel") runCancel();
        if (action === "withdraw") runWithdraw();
    };

    const startedRow: [string, ReactNode] =
        announcement.startedAt !== null
            ? ["配信開始日時", formatAdminDateTime(announcement.startedAt)]
            : ["予約日時", formatAdminDateTime(announcement.scheduledAt)];

    return (
        <Box>
            <AnnouncementSection>
                {conflictMessage !== null && (
                    <Alert severity="warning" sx={{ mb: 2 }}>
                        {conflictMessage}
                    </Alert>
                )}
                <DetailTable
                    label="配信情報"
                    columns={2}
                    rows={[
                        ["ステータス", statusCell(announcement)],
                        ["作成者", adminLabel(announcement.createdBy)],
                        ["作成日時", formatAdminDateTime(announcement.createdAt)],
                        startedRow,
                        ["配信方法", channelLabel(announcement.channel)],
                        ["種別", announcement.purpose.label],
                        ["配信対象", audienceText(announcement.audience)],
                        ...(mail !== null
                            ? ([["重要なお知らせ", mail.important ? "はい" : "いいえ"]] as [string, ReactNode][])
                            : []),
                        ...(notice !== null
                            ? ([["掲載終了日", displayUntilText({ ...announcement, notice })]] as [string, ReactNode][])
                            : []),
                    ]}
                />
                <Box sx={{ display: "flex", justifyContent: "flex-end", gap: 2, mt: 2 }}>
                    {announcement.status === "scheduled" && (
                        <Button color="error" disabled={busy} onClick={() => setPendingAction("cancel")}>
                            予約をキャンセル
                        </Button>
                    )}
                    {announcement.status === "cancelled" && (
                        <Button
                            onClick={() =>
                                navigate(`${paths.admin.announcementNew}?from=${encodeURIComponent(announcement.id)}`)
                            }
                        >
                            この内容で新規作成
                        </Button>
                    )}
                    {canWithdraw && (
                        <Button color="error" disabled={busy} onClick={() => setPendingAction("withdraw")}>
                            掲載を終了する
                        </Button>
                    )}
                </Box>
            </AnnouncementSection>

            <AnnouncementSection title="配信内容">
                {mail !== null && (
                    <>
                        <SubHeading>メール</SubHeading>
                        <DetailTable
                            label="メール"
                            rows={[
                                ["件名", mail.subject],
                                ["本文", mail.body],
                            ]}
                        />
                    </>
                )}
                {notice !== null && (
                    <>
                        <SubHeading>お知らせ</SubHeading>
                        <DetailTable
                            label="お知らせ"
                            rows={[
                                ["タイトル", notice.title],
                                ["本文", notice.body],
                            ]}
                        />
                    </>
                )}
            </AnnouncementSection>

            <AnnouncementSection title="配信結果">
                {mail !== null && (
                    <>
                        <SubHeading>メール</SubHeading>
                        <Box sx={{ display: "flex", flexWrap: "wrap", gap: 2, mb: 2 }}>
                            <CountBox label="配信成功" count={announcement.mailCounts.delivered} />
                            <CountBox label="配信失敗" count={announcement.mailCounts.failed} />
                            <CountBox label="確認中" count={announcement.mailCounts.pending} />
                            <CountBox label="不明" count={announcement.mailCounts.unknown} />
                            <CountBox label="対象外" count={announcement.mailCounts.notSent} />
                        </Box>
                    </>
                )}
                {notice !== null && (
                    <>
                        <SubHeading>お知らせ</SubHeading>
                        {announcement.noticeSkippedExpired ? (
                            <Typography variant="body2" color="text.secondary">
                                表示していません
                            </Typography>
                        ) : (
                            <Box sx={{ display: "flex", maxWidth: 200 }}>
                                <CountBox label="既読" count={announcement.readCount} />
                            </Box>
                        )}
                    </>
                )}
            </AnnouncementSection>

            <AnnouncementSection title="配信先">
                <RecipientTable announcementId={announcement.id} />
            </AnnouncementSection>

            {pendingAction !== null && (
                <Dialog
                    open
                    variant="confirm"
                    title={CONFIRM_TEXTS[pendingAction].title}
                    description={CONFIRM_TEXTS[pendingAction].description}
                    onClose={handleConfirm}
                />
            )}
        </Box>
    );
};
