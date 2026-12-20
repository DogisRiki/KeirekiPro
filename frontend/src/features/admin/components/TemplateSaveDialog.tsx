import {
    Dialog,
    DialogActions,
    DialogContent,
    DialogContentText,
    DialogTitle,
    FormControlLabel,
    Radio,
    RadioGroup,
    Typography,
} from "@mui/material";
import { useState } from "react";

import { Button, TextField } from "@/components/ui";
import { toastMessage } from "@/config/messages";
import { useSaveAnnouncementTemplate } from "@/features/admin";
import type { DraftTemplateSnapshot } from "@/features/admin";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

/** 保存のしかた */
type SaveMode = "overwrite" | "new";

export interface TemplateSaveDialogProps {
    /** 開いているかどうか */
    open: boolean;
    /** 元のテンプレートの ID と名前 */
    templateId: string;
    templateName: string;
    /** 確定した送信の件名と本文と重要な連絡 */
    content: DraftTemplateSnapshot;
    /** 保存したか、保存しないを選んだか、保存に失敗して閉じたときに呼ぶ */
    onFinish: () => void;
}

/**
 * 失敗の答えから、管理者に見せる理由を取る
 * @param error 失敗した要求の誤り
 */
const failureReason = (error: ApiError): string => {
    const data = error.data as Partial<ErrorResponse> | undefined;
    const fieldMessages = Object.values(data?.errors ?? {}).flat();
    if (fieldMessages.length > 0) return fieldMessages.join(" ");
    if (error.status === 400 || error.status === 404) return data?.message ?? toastMessage.serverError;
    return toastMessage.serverError;
};

/**
 * 保存のしかたを尋ねる画面
 * 送信を確定したあと、テンプレートから入れた文を書き換えていたときに出す。配信は、どれを選んでも確定したままにする
 */
export const TemplateSaveDialog = ({ open, templateId, templateName, content, onFinish }: TemplateSaveDialogProps) => {
    const [mode, setMode] = useState<SaveMode>("overwrite");
    const [name, setName] = useState(templateName);
    const save = useSaveAnnouncementTemplate();
    const { errors, clearErrors } = useErrorMessageStore();
    const setNotification = useNotificationStore((state) => state.setNotification);
    const nameError = mode === "new" ? (errors["name"] ?? []).join("\n") : "";

    const handleSave = () => {
        clearErrors();
        const saveName = mode === "overwrite" ? templateName : name;
        save.mutate(
            { templateId: mode === "overwrite" ? templateId : null, input: { name: saveName, ...content } },
            {
                onSuccess: onFinish,
                onError: (error) => {
                    // 同じ名前の 400 は、閉じずに名前の欄の下に文を出す
                    const data = error.data as Partial<ErrorResponse> | undefined;
                    if (mode === "new" && error.status === 400 && (data?.errors?.["name"]?.length ?? 0) > 0) return;
                    setNotification(
                        `配信は確定しました。テンプレートは保存できませんでした: ${failureReason(error)}`,
                        "error",
                    );
                    onFinish();
                },
            },
        );
    };

    const handleSkip = () => {
        clearErrors();
        onFinish();
    };

    return (
        <Dialog open={open} aria-labelledby="template-save-dialog-title" maxWidth="sm" fullWidth>
            <DialogTitle id="template-save-dialog-title">テンプレートの保存</DialogTitle>
            <DialogContent>
                <DialogContentText sx={{ whiteSpace: "pre-line" }}>
                    {`テンプレート「${templateName}」の内容が変更されています。\n変更内容をテンプレートに保存しますか?`}
                </DialogContentText>
                <Typography variant="caption" color="text.secondary" sx={{ display: "block", mt: 0.5 }}>
                    ※配信は、保存するかどうかにかかわらず確定しています。
                </Typography>
                <RadioGroup
                    aria-label="保存のしかた"
                    value={mode}
                    onChange={(e) => setMode(e.target.value as SaveMode)}
                    sx={{ mt: 2 }}
                >
                    <FormControlLabel value="overwrite" control={<Radio />} label="上書き保存" />
                    <FormControlLabel value="new" control={<Radio />} label="新しいテンプレートとして保存" />
                </RadioGroup>
                {mode === "new" && (
                    <TextField
                        label="テンプレート名"
                        required
                        fullWidth
                        value={name}
                        onChange={(e) => setName(e.target.value)}
                        error={nameError !== ""}
                        helperText={nameError || undefined}
                        sx={{ mt: 2 }}
                    />
                )}
            </DialogContent>
            <DialogActions>
                <Button variant="text" onClick={handleSkip} disabled={save.isPending}>
                    保存しない
                </Button>
                <Button variant="text" onClick={handleSave} disabled={save.isPending}>
                    保存
                </Button>
            </DialogActions>
        </Dialog>
    );
};
