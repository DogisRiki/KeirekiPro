import ContentCopyIcon from "@mui/icons-material/ContentCopy";
import {
    Alert,
    Box,
    FormControl,
    FormControlLabel,
    FormHelperText,
    FormLabel,
    InputLabel,
    MenuItem,
    Paper,
    Radio,
    RadioGroup,
    Typography,
} from "@mui/material";
import dayjs from "dayjs";
import { useEffect, useRef, type ReactNode } from "react";
import { useLocation, useNavigate, useSearchParams } from "react-router";

import { Button, Checkbox, DatePicker, DateTimePicker, Loading, Select, TextField } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    AudienceSelector,
    CHANNEL_OPTIONS,
    INVALID_INPUT_MESSAGE,
    PlaceholderHint,
    draftFromCancelledAnnouncement,
    includesMail,
    includesNotice,
    isAudienceComplete,
    isReadyDraft,
    toAnnouncementInput,
    toUndeliverableCountInput,
    useAnnouncementCatalog,
    useAnnouncementDetail,
    useAnnouncementDraftStore,
    useAnnouncementTemplateOptions,
    useLoadAnnouncementTemplate,
    usePreviewAnnouncement,
    useUndeliverableCount,
    validateDraft,
} from "@/features/admin";
import { useScrollToFirstError } from "@/hooks";
import type { AnnouncementChannel } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

/** 欄の下に出す小さい注記 */
const Note = ({ children }: { children: ReactNode }) => (
    <Typography variant="caption" color="text.secondary" sx={{ display: "block", mt: 0.5, ml: 1.75 }}>
        {children}
    </Typography>
);

/** 送る画面の枠 */
const Section = ({ title, action, children }: { title: string; action?: ReactNode; children: ReactNode }) => (
    <Paper elevation={1} sx={{ p: 3, mb: 3 }}>
        <Box sx={{ display: "flex", alignItems: "center", justifyContent: "space-between", mb: 2 }}>
            <Typography variant="h6" component="h2">
                {title}
            </Typography>
            {action}
        </Box>
        {children}
    </Paper>
);

/**
 * 送る画面
 * テンプレート、配信設定、メール、お知らせの枠に欄を出し、書きかけを announcementDraftStore に置く
 * 「確認画面へ」で、画面の中で欄を確かめてから、送る前の人数を取り、確認する画面に移る
 * `?from=<送信の ID>` で開いたときは、取り消した予約の文を書きかけに入れる
 */
export const AnnouncementComposeContainer = () => {
    const navigate = useNavigate();
    const { key } = useLocation();
    const [searchParams, setSearchParams] = useSearchParams();
    const fromId = searchParams.get("from");
    const source = useAnnouncementDetail(fromId);
    const catalog = useAnnouncementCatalog();
    const templateOptions = useAnnouncementTemplateOptions();
    const loadTemplate = useLoadAnnouncementTemplate();
    const preview = usePreviewAnnouncement();
    const {
        draft,
        selectChannel,
        setMailSubject,
        setMailBody,
        setNoticeTitle,
        setNoticeBody,
        applyTemplate,
        copyMailToNotice,
        replaceDraft,
        updateDraft,
    } = useAnnouncementDraftStore();
    const { errors, setErrors, clearErrors } = useErrorMessageStore();
    const formRef = useRef<HTMLDivElement>(null);
    useScrollToFirstError(formRef, errors);

    const purposes = catalog.data?.purposes ?? [];
    const placeholders = catalog.data?.placeholders ?? [];
    const filters = catalog.data?.filters ?? [];

    // 取り消した予約を書きかけに入れたら、URL から from を消す。確認する画面から戻ったときに、入れ直さないためである
    const sourceDetail = source.data;
    useEffect(() => {
        if (sourceDetail === undefined) return;
        replaceDraft(draftFromCancelledAnnouncement(sourceDetail));
        setSearchParams({}, { replace: true });
    }, [sourceDetail, replaceDraft, setSearchParams]);

    // 「メールだけ」で送り先の決め方を選んだら、メールを送れない人数を数える
    const undeliverableCount = useUndeliverableCount(
        draft.channel === "mail" && isAudienceComplete(draft, filters) && isReadyDraft(draft) && purposes.length > 0
            ? toUndeliverableCountInput(draft, purposes[0].code)
            : null,
    );
    // 送り先を替えてメールを送れない人がいなくなったら、お知らせも出すチェックを外す
    const noUndeliverable = undeliverableCount === 0;
    useEffect(() => {
        if (noUndeliverable && draft.notifyUndeliverable) {
            updateDraft({ notifyUndeliverable: false });
        }
    }, [noUndeliverable, draft.notifyUndeliverable, updateDraft]);

    // 用途が1つしか無いときは、その用途を選んだ状態にする
    const onlyPurpose = purposes.length === 1 ? purposes[0].code : null;
    useEffect(() => {
        if (onlyPurpose !== null && draft.purpose === "") {
            updateDraft({ purpose: onlyPurpose });
        }
    }, [onlyPurpose, draft.purpose, updateDraft]);

    if (catalog.isPending || (fromId !== null && source.isPending)) {
        return <Loading active variant="content" />;
    }

    /** 欄の誤りの文 */
    const fieldError = (field: string) => stringListToBulletList(errors[field]);
    const hasError = (field: string) => !!errors[field]?.length;

    // 送る手段を選んでいないときは、メールとお知らせの両方の枠を出す
    const showMail = draft.channel === null || includesMail(draft.channel);
    const showNotice = draft.channel === null || includesNotice(draft);
    const notifiesUndeliverable = draft.channel === "mail" && draft.notifyUndeliverable;
    const showUndeliverableWarning =
        draft.channel === "mail" && undeliverableCount !== undefined && undeliverableCount > 0;

    const handleTemplateChange = (templateId: string) => {
        if (!templateId) return;
        loadTemplate.mutate(templateId, { onSuccess: (template) => applyTemplate(template) });
    };

    const handleConfirm = () => {
        clearErrors();
        const fieldErrors = validateDraft(draft, dayjs(), filters);
        if (Object.keys(fieldErrors).length > 0 || !isReadyDraft(draft)) {
            setErrors({ message: INVALID_INPUT_MESSAGE, errors: fieldErrors });
            return;
        }
        preview.mutate(toAnnouncementInput(draft), {
            // 確認の画面に、この画面を URL で直接開いたか(履歴にアプリの前の画面が無いか)を渡す
            onSuccess: () =>
                navigate(paths.admin.announcementConfirm, { state: { composeOpenedDirectly: key === "default" } }),
        });
    };

    return (
        <Box ref={formRef}>
            <Section title="テンプレート">
                <FormControl fullWidth>
                    <InputLabel id="announcement-template-label" shrink>
                        テンプレート
                    </InputLabel>
                    <Select
                        labelId="announcement-template-label"
                        label="テンプレート"
                        value={draft.templateId ?? ""}
                        onChange={(e) => handleTemplateChange(e.target.value)}
                        displayEmpty
                        notched
                        disabled={loadTemplate.isPending}
                        renderValue={(selected) => {
                            if (!selected) {
                                return (
                                    <Box sx={{ color: (theme) => theme.palette.text.disabled }}>選択してください</Box>
                                );
                            }
                            return templateOptions.data?.find((option) => option.id === selected)?.name ?? "";
                        }}
                    >
                        {(templateOptions.data ?? []).map((option) => (
                            <MenuItem key={option.id} value={option.id}>
                                {option.name}
                            </MenuItem>
                        ))}
                    </Select>
                    <FormHelperText>
                        テンプレートを選択すると、件名・本文・重要なお知らせの設定が上書きされます。
                    </FormHelperText>
                </FormControl>
            </Section>

            <Section title="配信設定">
                <FormControl component="fieldset" required error={hasError("channel")} sx={{ mb: 3 }}>
                    <FormLabel component="legend" id="announcement-channel-label">
                        配信方法
                    </FormLabel>
                    <RadioGroup
                        row
                        aria-labelledby="announcement-channel-label"
                        value={draft.channel ?? ""}
                        onChange={(e) => selectChannel(e.target.value as AnnouncementChannel)}
                    >
                        {CHANNEL_OPTIONS.map((option) => (
                            <FormControlLabel
                                key={option.value}
                                value={option.value}
                                control={<Radio />}
                                label={option.label}
                            />
                        ))}
                    </RadioGroup>
                    <FormHelperText sx={{ whiteSpace: "pre-line" }}>{fieldError("channel")}</FormHelperText>
                </FormControl>

                <FormControl fullWidth required error={hasError("purpose")} sx={{ mb: 3 }}>
                    <InputLabel id="announcement-purpose-label">種別</InputLabel>
                    <Select
                        labelId="announcement-purpose-label"
                        label="種別"
                        value={draft.purpose}
                        onChange={(e) => updateDraft({ purpose: e.target.value })}
                    >
                        {purposes.map((purpose) => (
                            <MenuItem key={purpose.code} value={purpose.code}>
                                {purpose.label}
                            </MenuItem>
                        ))}
                    </Select>
                    <FormHelperText sx={{ whiteSpace: "pre-line" }}>{fieldError("purpose")}</FormHelperText>
                </FormControl>

                <AudienceSelector filters={filters} />

                <FormControl component="fieldset" required>
                    <FormLabel component="legend" id="announcement-send-at-label">
                        配信日時
                    </FormLabel>
                    <RadioGroup
                        row
                        aria-labelledby="announcement-send-at-label"
                        value={draft.sendNow ? "now" : "scheduled"}
                        onChange={(e) => updateDraft({ sendNow: e.target.value === "now" })}
                    >
                        <FormControlLabel value="now" control={<Radio />} label="今すぐ配信" />
                        <FormControlLabel value="scheduled" control={<Radio />} label="日時を指定" />
                    </RadioGroup>
                </FormControl>
                <Box sx={{ mt: 1, maxWidth: 280 }}>
                    <DateTimePicker
                        label="日時"
                        value={draft.scheduledAt}
                        onChange={(scheduledAt) => updateDraft({ scheduledAt })}
                        disabled={draft.sendNow}
                        error={hasError("scheduledAt")}
                        helperText={fieldError("scheduledAt") || undefined}
                    />
                </Box>
                {!draft.sendNow && <Note>※サービス停止中の日時を指定した場合は、再開後に配信されます。</Note>}
                {showUndeliverableWarning && (
                    <Alert severity="warning" sx={{ mt: 3 }}>
                        配信対象のうち {undeliverableCount}{" "}
                        人は、メールアドレスが未確認か、メールが届かないアドレスのため、メールを配信できません。
                        <FormControlLabel
                            sx={{ display: "flex", mt: 0.5 }}
                            control={
                                <Checkbox
                                    size="small"
                                    checked={draft.notifyUndeliverable}
                                    onChange={(e) => updateDraft({ notifyUndeliverable: e.target.checked })}
                                />
                            }
                            label={`この ${undeliverableCount} 人にはお知らせで配信する`}
                        />
                    </Alert>
                )}
            </Section>

            {showMail && (
                <Section title="メール">
                    <PlaceholderHint placeholders={placeholders} />
                    <TextField
                        label="件名"
                        fullWidth
                        required
                        value={draft.subject}
                        onChange={(e) => setMailSubject(e.target.value)}
                        error={hasError("mail.subject")}
                        helperText={fieldError("mail.subject")}
                        slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                        sx={{ mb: 3 }}
                    />
                    <TextField
                        label="本文"
                        fullWidth
                        required
                        multiline
                        minRows={6}
                        value={draft.body}
                        onChange={(e) => setMailBody(e.target.value)}
                        error={hasError("mail.body")}
                        helperText={fieldError("mail.body")}
                        slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                        sx={{ mb: 2 }}
                    />
                    <FormControlLabel
                        control={
                            <Checkbox
                                checked={draft.important}
                                onChange={(e) => updateDraft({ important: e.target.checked })}
                            />
                        }
                        label="重要なお知らせとして配信する"
                    />
                    <Note>※メールの受信を停止しているユーザーにも配信されます。</Note>
                </Section>
            )}

            {showNotice && (
                <Section
                    title="お知らせ"
                    action={
                        (draft.channel === "both" || notifiesUndeliverable) && (
                            <Button variant="outlined" startIcon={<ContentCopyIcon />} onClick={copyMailToNotice}>
                                メールの内容をコピー
                            </Button>
                        )
                    }
                >
                    {draft.channel === "notice" && <PlaceholderHint placeholders={placeholders} />}
                    {notifiesUndeliverable && undeliverableCount !== undefined && (
                        <Alert severity="info" sx={{ mb: 3 }}>
                            メールを配信できない {undeliverableCount} 人にだけ表示されます。
                        </Alert>
                    )}
                    {draft.channel === "both" && (
                        <Alert severity="info" sx={{ mb: 3 }}>
                            配信方法が「メールとお知らせ」の場合、編集しない限り、メールと同じ件名・本文が入ります。
                        </Alert>
                    )}
                    <TextField
                        label="タイトル"
                        fullWidth
                        required
                        value={draft.noticeTitle}
                        onChange={(e) => setNoticeTitle(e.target.value)}
                        error={hasError("notice.title")}
                        helperText={fieldError("notice.title")}
                        slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                        sx={{ mb: 3 }}
                    />
                    <TextField
                        label="本文"
                        fullWidth
                        required
                        multiline
                        minRows={6}
                        value={draft.noticeBody}
                        onChange={(e) => setNoticeBody(e.target.value)}
                        error={hasError("notice.body")}
                        helperText={fieldError("notice.body")}
                        slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                        sx={{ mb: 3 }}
                    />
                    <Box sx={{ maxWidth: 280 }}>
                        <DatePicker
                            label="掲載終了日"
                            value={draft.displayUntil ? dayjs(draft.displayUntil) : null}
                            onChange={(value) =>
                                updateDraft({
                                    displayUntil: value?.isValid() ? value.format("YYYY-MM-DD") : null,
                                })
                            }
                            format="YYYY/MM/DD"
                            slotProps={{
                                textField: {
                                    required: true,
                                    error: hasError("notice.displayUntil"),
                                    helperText: fieldError("notice.displayUntil") || undefined,
                                },
                            }}
                        />
                    </Box>
                    <Note>※この日の23:59まで掲載されます。</Note>
                </Section>
            )}

            <Box sx={{ display: "flex", justifyContent: "center" }}>
                <Button onClick={handleConfirm} disabled={preview.isPending} sx={{ width: 240 }}>
                    確認画面へ
                </Button>
            </Box>
        </Box>
    );
};
