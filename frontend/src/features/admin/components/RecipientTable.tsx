import { Box, Chip, type ChipProps, Table, TableBody, TableCell, TableHead, TableRow } from "@mui/material";
import { useState } from "react";

import { Loading } from "@/components/ui";
import {
    ANNOUNCEMENT_PAGE_SIZE,
    MAIL_STATUS_LABELS,
    NOT_SENT_REASON_LABELS,
    PageFooter,
    WITHDRAWN_USER_LABEL,
    useAnnouncementRecipients,
} from "@/features/admin";
import type { AnnouncementMailStatus } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 宛先の欄に出せる値が無いときに出す文 */
const EMPTY_VALUE = "-";

/** メールの結果ごとの色 */
const MAIL_STATUS_COLORS: Record<AnnouncementMailStatus, ChipProps["color"]> = {
    queued: "info",
    sending: "info",
    pending: "info",
    delivered: "success",
    failed: "error",
    unknown: "warning",
    not_sent: "default",
};

interface RecipientTableProps {
    /** 送信の ID */
    announcementId: string;
}

/**
 * 送信の宛先の表
 * ユーザー名、メールアドレス、配信結果、対象外の理由を20件ずつ出す。退会した宛先は、名前を「(退会済み)」、メールアドレスを「-」にする
 */
export const RecipientTable = ({ announcementId }: RecipientTableProps) => {
    const [pageIndex, setPageIndex] = useState(0);
    const { data, isLoading, isSuccess } = useAnnouncementRecipients(announcementId, pageIndex);

    if (isLoading) {
        return <Loading active variant="content" />;
    }
    if (!isSuccess) {
        return null;
    }

    return (
        <Box>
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
                    {data.items.map((recipient, index) => (
                        <TableRow key={pageIndex * ANNOUNCEMENT_PAGE_SIZE + index}>
                            <TableCell>{recipient.withdrawn ? WITHDRAWN_USER_LABEL : recipient.username}</TableCell>
                            <TableCell>{recipient.email ?? EMPTY_VALUE}</TableCell>
                            <TableCell>
                                {recipient.mailStatus === null ? (
                                    EMPTY_VALUE
                                ) : (
                                    <Chip
                                        label={MAIL_STATUS_LABELS[recipient.mailStatus]}
                                        size="small"
                                        color={MAIL_STATUS_COLORS[recipient.mailStatus]}
                                    />
                                )}
                            </TableCell>
                            <TableCell>
                                {recipient.notSentReason === null
                                    ? ""
                                    : NOT_SENT_REASON_LABELS[recipient.notSentReason]}
                            </TableCell>
                        </TableRow>
                    ))}
                </TableBody>
            </Table>
            <PageFooter
                total={data.total}
                pageIndex={pageIndex}
                pageSize={ANNOUNCEMENT_PAGE_SIZE}
                onChange={setPageIndex}
            />
        </Box>
    );
};
