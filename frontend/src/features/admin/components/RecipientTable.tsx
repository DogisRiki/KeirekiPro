import { Box, Chip, type ChipProps, Table, TableBody, TableCell, TableHead, TableRow, Typography } from "@mui/material";
import { useState } from "react";

import { LabeledItem, Loading, NarrowList } from "@/components/ui";
import {
    ANNOUNCEMENT_PAGE_SIZE,
    MAIL_STATUS_LABELS,
    NOT_SENT_REASON_LABELS,
    PageFooter,
    WITHDRAWN_USER_LABEL,
    useAnnouncementRecipients,
} from "@/features/admin";
import { useIsNarrow } from "@/hooks";
import type {
    AnnouncementMailStatus,
    AnnouncementRecipientListResponseItemsItem,
} from "@/lib/api/generated/keirekiProAPI.schemas";

const EMPTY_VALUE = "-";

const MAIL_STATUS_COLORS: Record<AnnouncementMailStatus, ChipProps["color"]> = {
    queued: "info",
    sending: "info",
    pending: "info",
    delivered: "success",
    failed: "error",
    unknown: "warning",
    not_sent: "default",
};

const mailStatusCell = ({ mailStatus }: AnnouncementRecipientListResponseItemsItem) =>
    mailStatus === null ? (
        EMPTY_VALUE
    ) : (
        <Chip label={MAIL_STATUS_LABELS[mailStatus]} size="small" color={MAIL_STATUS_COLORS[mailStatus]} />
    );

interface RecipientTableProps {
    announcementId: string;
}

/**
 * 退会した宛先は、名前を「(退会済み)」、メールアドレスを「-」にする
 */
export const RecipientTable = ({ announcementId }: RecipientTableProps) => {
    const [pageIndex, setPageIndex] = useState(0);
    const { data, isLoading, isSuccess } = useAnnouncementRecipients(announcementId, pageIndex);
    const isNarrow = useIsNarrow();

    if (isLoading) {
        return <Loading active variant="content" />;
    }
    if (!isSuccess) {
        return null;
    }

    // 宛先は番号を持たず、同じ名前の宛先も並ぶので、一覧の中の位置で見分ける
    const recipients = data.items.map((recipient, index) => ({
        id: String(pageIndex * ANNOUNCEMENT_PAGE_SIZE + index),
        name: recipient.withdrawn ? WITHDRAWN_USER_LABEL : recipient.username,
        email: recipient.email ?? EMPTY_VALUE,
        mailStatus: mailStatusCell(recipient),
        notSentReason: recipient.notSentReason === null ? "" : NOT_SENT_REASON_LABELS[recipient.notSentReason],
    }));

    return (
        <Box>
            {isNarrow ? (
                <NarrowList
                    label="配信先"
                    items={recipients}
                    renderItem={({ name, email, mailStatus, notSentReason }) => (
                        <>
                            <Typography sx={{ overflowWrap: "anywhere" }}>{name}</Typography>
                            <Typography variant="body2" color="text.secondary" sx={{ overflowWrap: "anywhere" }}>
                                {email}
                            </Typography>
                            <LabeledItem label="配信結果">{mailStatus}</LabeledItem>
                            {notSentReason !== "" && <LabeledItem label="対象外の理由">{notSentReason}</LabeledItem>}
                        </>
                    )}
                />
            ) : (
                <Table aria-label="配信先">
                    <TableHead>
                        <TableRow>
                            <TableCell>ユーザー名</TableCell>
                            <TableCell>メールアドレス</TableCell>
                            <TableCell sx={{ width: 140 }}>配信結果</TableCell>
                            <TableCell sx={{ width: 200 }}>対象外の理由</TableCell>
                        </TableRow>
                    </TableHead>
                    <TableBody>
                        {recipients.map(({ id, name, email, mailStatus, notSentReason }) => (
                            <TableRow key={id}>
                                <TableCell>{name}</TableCell>
                                <TableCell>{email}</TableCell>
                                <TableCell>{mailStatus}</TableCell>
                                <TableCell>{notSentReason}</TableCell>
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
        </Box>
    );
};
