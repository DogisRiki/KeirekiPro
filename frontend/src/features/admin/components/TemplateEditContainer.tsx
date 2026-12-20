import { Box, FormControlLabel, Typography } from "@mui/material";
import { useRef, useState } from "react";
import { useParams } from "react-router";

import { Button, Checkbox, Dialog, Loading, TextField } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    AnnouncementSection,
    PlaceholderHint,
    useAnnouncementCatalog,
    useAnnouncementTemplate,
    useDeleteAnnouncementTemplate,
    useSaveAnnouncementTemplate,
} from "@/features/admin";
import { useGoBack, useScrollToFirstError } from "@/hooks";
import type {
    AnnouncementCatalogResponsePlaceholdersItem,
    AnnouncementTemplateInput,
} from "@/lib/api/generated/keirekiProAPI.schemas";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

/** テンプレートの名前の上限の文字数 */
export const TEMPLATE_NAME_MAX_LENGTH = 50;

/** 新しく作るテンプレートの初めの中身 */
const EMPTY_TEMPLATE: AnnouncementTemplateInput = { name: "", subject: "", body: "", important: false };

type TemplateFormProps = {
    /** 直すテンプレートの ID。新しく作るときは null */
    templateId: string | null;
    /** 欄の初めの中身 */
    initial: AnnouncementTemplateInput;
    /** 差し込める項目の一覧 */
    placeholders: AnnouncementCatalogResponsePlaceholdersItem[];
};

/**
 * テンプレートの欄と、保存と削除のボタン
 */
const TemplateForm = ({ templateId, initial, placeholders }: TemplateFormProps) => {
    const goBackToList = useGoBack(paths.admin.templates);
    const formRef = useRef<HTMLDivElement>(null);
    const [input, setInput] = useState<AnnouncementTemplateInput>(initial);
    const [confirmingDelete, setConfirmingDelete] = useState(false);
    const save = useSaveAnnouncementTemplate();
    const remove = useDeleteAnnouncementTemplate();
    const { errors, clearErrors } = useErrorMessageStore();
    useScrollToFirstError(formRef, errors);
    const setNotification = useNotificationStore((state) => state.setNotification);
    const busy = save.isPending || remove.isPending;

    const fieldError = (field: string) => stringListToBulletList(errors[field]);
    const hasError = (field: string) => !!errors[field]?.length;
    const update = (patch: Partial<AnnouncementTemplateInput>) => setInput((current) => ({ ...current, ...patch }));
    // 名前の文字数は、backend と同じく文字(コードポイント)の数で数える
    const nameLength = Array.from(input.name).length;

    const handleSave = () => {
        clearErrors();
        save.mutate(
            { templateId, input },
            {
                onSuccess: () => {
                    setNotification("テンプレートを保存しました。", "success");
                    goBackToList();
                },
            },
        );
    };

    const handleDelete = (confirmed: boolean) => {
        setConfirmingDelete(false);
        if (!confirmed || templateId === null) return;
        remove.mutate(templateId, {
            onSuccess: () => {
                setNotification("テンプレートを削除しました。", "success");
                goBackToList();
            },
        });
    };

    return (
        <AnnouncementSection
            ref={formRef}
            title={templateId === null ? "テンプレートの新規作成" : "テンプレートの編集"}
        >
            <TextField
                label="テンプレート名"
                fullWidth
                required
                multiline
                value={input.name}
                // 全文を折り返して出すために複数行の欄にするが、名前に改行は入れない
                onChange={(e) => update({ name: e.target.value.replace(/[\r\n]/g, "") })}
                error={hasError("name") || nameLength > TEMPLATE_NAME_MAX_LENGTH}
                helperText={
                    <Box component="span" sx={{ display: "flex", justifyContent: "space-between", gap: 2 }}>
                        <Box component="span" sx={{ whiteSpace: "pre-line" }}>
                            {fieldError("name")}
                        </Box>
                        <Box component="span" sx={{ flexShrink: 0 }}>
                            {`${nameLength} / ${TEMPLATE_NAME_MAX_LENGTH}`}
                        </Box>
                    </Box>
                }
                sx={{ mb: 3 }}
            />
            <PlaceholderHint placeholders={placeholders} />
            <TextField
                label="件名"
                fullWidth
                required
                value={input.subject}
                onChange={(e) => update({ subject: e.target.value })}
                error={hasError("subject")}
                helperText={fieldError("subject")}
                slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                sx={{ mb: 3 }}
            />
            <TextField
                label="本文"
                fullWidth
                required
                multiline
                minRows={6}
                value={input.body}
                onChange={(e) => update({ body: e.target.value })}
                error={hasError("body")}
                helperText={fieldError("body")}
                slotProps={{ formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                sx={{ mb: 2 }}
            />
            <FormControlLabel
                control={
                    <Checkbox checked={input.important} onChange={(e) => update({ important: e.target.checked })} />
                }
                label="重要なお知らせとして配信する"
            />
            <Typography variant="caption" color="text.secondary" sx={{ display: "block", mt: 0.5, ml: 1.75 }}>
                ※メールの受信を停止しているユーザーにも配信されます。
            </Typography>
            <Box sx={{ display: "flex", justifyContent: "space-between", gap: 2, mt: 3 }}>
                <Box>
                    {templateId !== null && (
                        <Button color="error" disabled={busy} onClick={() => setConfirmingDelete(true)}>
                            削除
                        </Button>
                    )}
                </Box>
                <Button disabled={busy} onClick={handleSave} sx={{ minWidth: 160 }}>
                    保存
                </Button>
            </Box>
            <Dialog
                open={confirmingDelete}
                variant="confirm"
                title="テンプレートを削除"
                description="このテンプレートを削除しますか?"
                onClose={handleDelete}
            />
        </AnnouncementSection>
    );
};

/**
 * テンプレートの編集の画面。経路に ID があればそのテンプレートを直し、無ければ新しく作る
 * - 名前、件名、本文、重要なお知らせの欄と、差し込みの案内を出す
 * - 名前の欄は全文を出し、欄の下に文字数と上限の50を出す
 * - 400 の欄ごとの文(同じ名前、使用できない差し込み項目など)は、その欄の下に出す
 * - 削除は、尋ねてから消す
 */
export const TemplateEditContainer = () => {
    const { id } = useParams<{ id: string }>();
    const template = useAnnouncementTemplate(id);
    const catalog = useAnnouncementCatalog();
    const placeholders = catalog.data?.placeholders ?? [];

    if (id === undefined) {
        return <TemplateForm templateId={null} initial={EMPTY_TEMPLATE} placeholders={placeholders} />;
    }
    if (template.isPending) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />;
    }
    if (!template.isSuccess) {
        return null;
    }
    const { name, subject, body, important } = template.data;
    return <TemplateForm templateId={id} initial={{ name, subject, body, important }} placeholders={placeholders} />;
};
