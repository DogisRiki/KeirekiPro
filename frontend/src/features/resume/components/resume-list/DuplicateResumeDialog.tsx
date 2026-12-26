import { DialogActions, DialogContent, DialogContentText, DialogTitle, Dialog as MuiDialog } from "@mui/material";
import { useId, useState } from "react";

import { Button, TextField } from "@/components/ui";
import { RESUME_NAME_MAX_LENGTH, toCopiedResumeName, useCreateResume } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { stringListToBulletList } from "@/utils";

export interface DuplicateResumeDialogProps {
    resumeId: string;
    resumeName: string;
    onClose: () => void;
}

/**
 * 同じ名前と件数の上限のエラーは、項目のエラーでなく message で返る
 */
const toNameError = (error: ApiError | null): string => {
    if (error?.status !== 400) return "";
    const data = error.data as Partial<ErrorResponse> | undefined;
    return stringListToBulletList(Object.values(data?.errors ?? {}).flat()) || (data?.message ?? "");
};

const focusOnMount = (input: HTMLInputElement | null) => input?.focus();

export const DuplicateResumeDialog = ({ resumeId, resumeName, onClose }: DuplicateResumeDialogProps) => {
    const titleId = useId();
    const [newName, setNewName] = useState(() => toCopiedResumeName(resumeName));
    const { clearErrors } = useErrorMessageStore();
    const createMutation = useCreateResume({ onCopySourceNotFound: onClose, replacesHistory: false });

    const nameError = toNameError(createMutation.error);

    const handleSubmit = () => {
        createMutation.mutate(
            { resumeName: newName, resumeId },
            {
                onError: (error) => {
                    // 入力欄の下に出すので、画面の上のエラーの表示には同じ文を出さない
                    if (toNameError(error)) clearErrors();
                },
            },
        );
    };

    const handleClose = () => {
        if (!createMutation.isPending) onClose();
    };

    return (
        <MuiDialog open maxWidth="sm" fullWidth onClose={handleClose} aria-labelledby={titleId}>
            <DialogTitle id={titleId}>職務経歴書の複製</DialogTitle>
            <form
                onSubmit={(event) => {
                    event.preventDefault();
                    handleSubmit();
                }}
            >
                {/* form で包むと見出しの隣の要素でなくなり、MUI が上の余白を消さない */}
                <DialogContent sx={{ pt: 0 }}>
                    <DialogContentText sx={{ overflowWrap: "anywhere" }}>
                        {`「${resumeName}」の内容を引き継いだ職務経歴書を作成します。日付は本日の日付になります。`}
                    </DialogContentText>
                    <TextField
                        label="職務経歴書名"
                        fullWidth
                        required
                        inputRef={focusOnMount}
                        value={newName}
                        onChange={(event) => setNewName(event.target.value)}
                        onFocus={(event) => event.target.select()}
                        error={nameError !== ""}
                        helperText={nameError}
                        slotProps={{
                            inputLabel: { shrink: true },
                            formHelperText: { sx: { whiteSpace: "pre-line" } },
                            htmlInput: { maxLength: RESUME_NAME_MAX_LENGTH },
                        }}
                        sx={{ mt: 3 }}
                    />
                </DialogContent>
                <DialogActions>
                    <Button variant="text" onClick={onClose} disabled={createMutation.isPending}>
                        キャンセル
                    </Button>
                    <Button type="submit" variant="text" disabled={createMutation.isPending}>
                        複製
                    </Button>
                </DialogActions>
            </form>
        </MuiDialog>
    );
};
