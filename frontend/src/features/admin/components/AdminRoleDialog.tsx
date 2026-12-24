import { DialogActions, DialogContent, DialogContentText, DialogTitle, Dialog as MuiDialog } from "@mui/material";
import { useState } from "react";

import { Button, TextField } from "@/components/ui";

export interface AdminRoleDialogProps {
    title: string;
    description: string;
    /** 渡したときは、このメールアドレスを入力するまで先に進めない */
    emailToConfirm?: string;
    isPending: boolean;
    onClose: () => void;
    /** @param email 入力したメールアドレス。emailToConfirm を渡していないときは空 */
    onConfirm: (email: string) => void;
}

export const AdminRoleDialog = ({
    title,
    description,
    emailToConfirm,
    isPending,
    onClose,
    onConfirm,
}: AdminRoleDialogProps) => {
    const [inputValue, setInputValue] = useState("");
    // 貼り付けたときに付いた前後の空白は比べない
    const email = inputValue.trim();
    const isMatched = emailToConfirm === undefined || email === emailToConfirm;
    const hasError = email !== "" && !isMatched;

    return (
        <MuiDialog
            open
            maxWidth="sm"
            fullWidth
            // 本人確認の途中で閉じると、閉じたあとに操作が成立してしまう
            onClose={isPending ? undefined : onClose}
            aria-labelledby="admin-role-dialog-title"
        >
            <DialogTitle id="admin-role-dialog-title">{title}</DialogTitle>
            <form
                onSubmit={(e) => {
                    e.preventDefault();
                    if (isMatched && !isPending) onConfirm(email);
                }}
            >
                {/* form で包むと見出しの隣の要素でなくなり、MUI が上の余白を消さない */}
                <DialogContent sx={{ pt: 0 }}>
                    <DialogContentText sx={{ whiteSpace: "pre-line", overflowWrap: "anywhere" }}>
                        {description}
                    </DialogContentText>
                    {emailToConfirm !== undefined && (
                        <TextField
                            label="メールアドレス"
                            fullWidth
                            required
                            autoComplete="off"
                            value={inputValue}
                            onChange={(e) => setInputValue(e.target.value)}
                            error={hasError}
                            helperText={hasError ? "メールアドレスが一致しません" : undefined}
                            sx={{ mt: 3 }}
                        />
                    )}
                </DialogContent>
                <DialogActions>
                    <Button variant="text" onClick={onClose} disabled={isPending}>
                        キャンセル
                    </Button>
                    <Button type="submit" variant="text" disabled={!isMatched || isPending}>
                        パスキーで確認
                    </Button>
                </DialogActions>
            </form>
        </MuiDialog>
    );
};
