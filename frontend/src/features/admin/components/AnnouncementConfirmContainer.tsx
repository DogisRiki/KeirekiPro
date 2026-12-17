import { Alert, Box, Paper, Table, TableBody, TableCell, TableRow, Typography } from "@mui/material";
import dayjs from "dayjs";
import { useState, type ReactNode } from "react";
import { Navigate, generatePath, useNavigate } from "react-router";

import { Autocomplete, Button, Loading, TextField } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    TemplateSaveDialog,
    audienceSummary,
    channelLabel,
    includesMail,
    includesNotice,
    isReadyDraft,
    isTemplateEdited,
    sendAtSummary,
    toAnnouncementInput,
    useAnnouncementCatalog,
    useAnnouncementDraftStore,
    useAnnouncementPreview,
    useAnnouncementTemplateOptions,
    useCreateAnnouncement,
    useRenderAnnouncementPreview,
    useSendAnnouncementTestMail,
} from "@/features/admin";
import type { DraftTemplateSnapshot } from "@/features/admin";
import { useDebouncedValue } from "@/hooks";
import type { AnnouncementPreviewResponseRecipientsItem } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useErrorMessageStore, useUserAuthStore } from "@/stores";

/** 宛先の見本の欄に入れ終えてから絞り直すまでの時間(ミリ秒) */
const RECIPIENT_SEARCH_DELAY_MS = 300;

/** 保存のしかたを尋ねる画面に渡す、確定した送信とテンプレート */
type SaveTarget = {
    announcementId: string;
    templateId: string;
    content: DraftTemplateSnapshot;
};

/** 共通の Autocomplete は値の型を広く取るので、宛先の見本だけを通す */
const isRecipient = (value: unknown): value is AnnouncementPreviewResponseRecipientsItem =>
    typeof value === "object" && value !== null && !Array.isArray(value);

/** 宛先の見本の名前 */
const recipientLabel = (recipient: AnnouncementPreviewResponseRecipientsItem) =>
    `${recipient.username}(${recipient.email})`;

/** 確認する画面の枠 */
const Section = ({ title, children }: { title: string; children: ReactNode }) => (
    <Paper elevation={1} sx={{ p: 3, mb: 3 }}>
        <Typography variant="h6" component="h2" sx={{ mb: 2 }}>
            {title}
        </Typography>
        {children}
    </Paper>
);

/** 項目の名前と中身を並べた表 */
const DetailTable = ({ label, rows }: { label: string; rows: [string, ReactNode][] }) => (
    <Table size="small" aria-label={label}>
        <TableBody>
            {rows.map(([name, value]) => (
                <TableRow key={name}>
                    <TableCell component="th" scope="row" sx={{ width: 160, color: "text.secondary", border: 0 }}>
                        {name}
                    </TableCell>
                    <TableCell sx={{ whiteSpace: "pre-wrap", wordBreak: "break-word" }}>{value}</TableCell>
                </TableRow>
            ))}
        </TableBody>
    </Table>
);

/** 人数を1つ出す箱 */
const CountBox = ({ label, count }: { label: string; count: number }) => (
    <Paper variant="outlined" sx={{ flex: 1, minWidth: 120, p: 2, textAlign: "center" }}>
        <Typography variant="caption" color="text.secondary">
            {label}
        </Typography>
        <Typography variant="h6" component="p">
            {count.toLocaleString()} 人
        </Typography>
    </Paper>
);

/**
 * 確認する画面
 * 送り先の人数、送信の内容、宛先1人から見た見え方、テストのメールのボタンを出し、
 * 「配信する」か「予約する」を押したときだけ送信を作る
 */
export const AnnouncementConfirmContainer = () => {
    const navigate = useNavigate();
    const { draft, resetDraft } = useAnnouncementDraftStore();
    const { errors, clearErrors } = useErrorMessageStore();
    const adminEmail = useUserAuthStore((state) => state.user?.email ?? null);
    const catalog = useAnnouncementCatalog();
    const templateOptions = useAnnouncementTemplateOptions();
    const testMail = useSendAnnouncementTestMail();
    const create = useCreateAnnouncement();

    const [recipientInput, setRecipientInput] = useState("");
    const [recipientQuery, setRecipientQuery] = useState("");
    const debouncedQuery = useDebouncedValue(recipientQuery, RECIPIENT_SEARCH_DELAY_MS).trim();
    const [selectedRecipient, setSelectedRecipient] = useState<AnnouncementPreviewResponseRecipientsItem | null>(null);
    const [testMailSent, setTestMailSent] = useState(false);
    const [createdId, setCreatedId] = useState<string | null>(null);
    const [saveTarget, setSaveTarget] = useState<SaveTarget | null>(null);

    const input = isReadyDraft(draft) ? toAnnouncementInput(draft) : null;
    // 人数と、初めに見せる宛先は、絞らない答えから取る
    const preview = useAnnouncementPreview(input, "");
    const search = useAnnouncementPreview(debouncedQuery === "" ? null : input, debouncedQuery);
    const allRecipients = preview.data?.recipients ?? [];
    const shownRecipient = selectedRecipient ?? allRecipients[0] ?? null;
    const rendered = useRenderAnnouncementPreview(input, shownRecipient?.userId ?? null);

    // 書きかけが空のまま開いたときは、送る画面に移る。送信を作ったあとに書きかけを空にしたときは移らない
    if (!isReadyDraft(draft)) {
        return createdId === null ? <Navigate to={paths.admin.announcementNew} replace /> : null;
    }
    if (catalog.isPending || preview.isPending) {
        return <Loading active variant="content" />;
    }

    const filters = catalog.data?.filters ?? [];
    const purposeLabel =
        catalog.data?.purposes.find((purpose) => purpose.code === draft.purpose)?.label ?? draft.purpose;
    const withMail = includesMail(draft.channel);
    const withNotice = includesNotice(draft);
    const counts = preview.data;
    const recipientOptions = debouncedQuery === "" ? allRecipients : (search.data?.recipients ?? []);
    const options =
        shownRecipient !== null && !recipientOptions.some((r) => r.userId === shownRecipient.userId)
            ? [shownRecipient, ...recipientOptions]
            : recipientOptions;
    const testMailErrors = errors["testMail"] ?? [];
    const otherErrors = Object.entries(errors)
        .filter(([field]) => field !== "testMail")
        .flatMap(([, messages]) => messages);

    /** 送った記録の中身の画面に移り、書きかけを空にする */
    const finish = (announcementId: string) => {
        navigate(generatePath(paths.admin.announcementDetail, { id: announcementId }));
        resetDraft();
    };

    const handleTestMail = () => {
        clearErrors();
        setTestMailSent(false);
        testMail.mutate(
            { purpose: draft.purpose, mail: { subject: draft.subject, body: draft.body, important: draft.important } },
            { onSuccess: () => setTestMailSent(true) },
        );
    };

    const handleSubmit = () => {
        if (input === null) return;
        clearErrors();
        const edited = isTemplateEdited(draft);
        const templateId = draft.templateId;
        const content = { subject: draft.subject, body: draft.body, important: draft.important };
        create.mutate(input, {
            onSuccess: (created) => {
                setCreatedId(created.id);
                if (edited && templateId !== null) {
                    setSaveTarget({ announcementId: created.id, templateId, content });
                    return;
                }
                finish(created.id);
            },
        });
    };

    const mailRendered = rendered.data?.mail;
    const noticeRendered = rendered.data?.notice;

    return (
        <Box>
            <Section title="配信対象数">
                {counts !== undefined && (
                    <>
                        <Box sx={{ display: "flex", flexWrap: "wrap", gap: 2 }}>
                            <CountBox label="対象ユーザー" count={counts.total} />
                            {withMail && (
                                <>
                                    <CountBox label="メール配信" count={counts.mailSend} />
                                    <CountBox label="配信不可" count={counts.mailUndeliverable} />
                                    <CountBox label="メール受信停止中" count={counts.mailOptedOut} />
                                </>
                            )}
                        </Box>
                        {counts.mayChange && (
                            <Alert severity="info" sx={{ mt: 2 }}>
                                予約配信のため、実際の配信数は配信開始時点で変わる場合があります。
                            </Alert>
                        )}
                    </>
                )}
            </Section>

            <Section title="配信内容">
                <DetailTable
                    label="配信内容"
                    rows={[
                        ["配信方法", channelLabel(draft.channel)],
                        ["種別", purposeLabel],
                        ["配信対象", audienceSummary(draft, filters)],
                        ["配信日時", sendAtSummary(draft)],
                        ...(withMail
                            ? ([["重要なお知らせ", draft.important ? "はい" : "いいえ"]] as [string, string][])
                            : []),
                        ...(withNotice && draft.displayUntil !== null
                            ? ([["掲載終了日", dayjs(draft.displayUntil).format("YYYY/MM/DD")]] as [string, string][])
                            : []),
                    ]}
                />
            </Section>

            <Section title="プレビュー">
                <Autocomplete<AnnouncementPreviewResponseRecipientsItem>
                    options={options}
                    value={shownRecipient}
                    inputValue={recipientInput}
                    onInputChange={(_, value, reason) => {
                        setRecipientInput(value);
                        // 宛先を選んで欄が名前で埋まったときは、絞らない
                        setRecipientQuery(reason === "input" ? value : "");
                    }}
                    onChange={(_, recipient) => {
                        if (isRecipient(recipient)) setSelectedRecipient(recipient);
                    }}
                    disableClearable
                    // 絞る処理は backend がするので、候補を画面で絞らない
                    filterOptions={(x) => x}
                    getOptionLabel={(recipient) => (isRecipient(recipient) ? recipientLabel(recipient) : "")}
                    isOptionEqualToValue={(option, value) =>
                        isRecipient(option) && isRecipient(value) && option.userId === value.userId
                    }
                    loading={search.isFetching}
                    loadingText="検索中…"
                    noOptionsText="該当するユーザーがいません"
                    renderInput={(params) => <TextField {...params} label="表示するユーザー" />}
                />
                {withMail && (
                    <Box sx={{ mt: 3 }}>
                        <Typography variant="subtitle1" component="h3" sx={{ fontWeight: "bold" }}>
                            メール
                        </Typography>
                        <DetailTable
                            label="メールのプレビュー"
                            rows={[
                                ["件名", mailRendered?.subject ?? ""],
                                ["本文", mailRendered?.body ?? ""],
                            ]}
                        />
                    </Box>
                )}
                {withNotice && (
                    <Box sx={{ mt: 3 }}>
                        <Typography variant="subtitle1" component="h3" sx={{ fontWeight: "bold" }}>
                            お知らせ
                        </Typography>
                        <DetailTable
                            label="お知らせのプレビュー"
                            rows={[
                                ["タイトル", noticeRendered?.title ?? ""],
                                ["本文", noticeRendered?.body ?? ""],
                            ]}
                        />
                    </Box>
                )}
            </Section>

            {withMail && (
                <Section title="テスト送信">
                    <Typography variant="body2" sx={{ mb: 2 }}>
                        {`ログイン中の管理者のメールアドレス${adminEmail === null ? "" : `(${adminEmail})`}に、件名に【テスト】を付けて送信します。`}
                    </Typography>
                    <Button variant="outlined" onClick={handleTestMail} disabled={testMail.isPending}>
                        テスト送信
                    </Button>
                    {testMailSent && (
                        <Alert severity="success" sx={{ mt: 2 }}>
                            テストメールを送信しました。
                        </Alert>
                    )}
                    {testMailErrors.length > 0 && (
                        <Alert severity="error" sx={{ mt: 2, whiteSpace: "pre-line" }}>
                            {testMailErrors.join("\n")}
                        </Alert>
                    )}
                </Section>
            )}

            {otherErrors.length > 0 && (
                <Alert severity="error" sx={{ mb: 3, whiteSpace: "pre-line" }}>
                    {otherErrors.join("\n")}
                </Alert>
            )}

            <Box sx={{ display: "flex", justifyContent: "center", gap: 2 }}>
                <Button variant="outlined" onClick={() => navigate(paths.admin.announcementNew)} sx={{ width: 160 }}>
                    戻る
                </Button>
                <Button
                    onClick={handleSubmit}
                    disabled={counts === undefined || create.isPending || createdId !== null}
                    sx={{ width: 240 }}
                >
                    {draft.sendNow ? "配信する" : "予約する"}
                </Button>
            </Box>

            {saveTarget !== null && (
                <TemplateSaveDialog
                    open
                    templateId={saveTarget.templateId}
                    templateName={
                        templateOptions.data?.find((option) => option.id === saveTarget.templateId)?.name ?? ""
                    }
                    content={saveTarget.content}
                    onFinish={() => finish(saveTarget.announcementId)}
                />
            )}
        </Box>
    );
};
