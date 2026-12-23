import { DialogActions, DialogContent, DialogContentText, DialogTitle, Dialog as MuiDialog } from "@mui/material";

import { Button } from "@/components/ui";

export interface PasskeyRegistrationDialogProps {
    open: boolean;
    onClose: () => void;
    onRegister: () => void;
}

/**
 * 連携先のアカウントでの本人確認から戻ったときに出す。
 * ブラウザは、利用者が画面を押さないとパスキーの作成を断ることがあるので、戻ったあとに自動で始めない
 */
export const PasskeyRegistrationDialog = ({ open, onClose, onRegister }: PasskeyRegistrationDialogProps) => (
    <MuiDialog
        open={open}
        maxWidth="sm"
        fullWidth
        onClose={onClose}
        aria-labelledby="passkey-registration-dialog-title"
    >
        <DialogTitle id="passkey-registration-dialog-title">パスキーの登録</DialogTitle>
        <DialogContent>
            <DialogContentText>パスキーを登録すると、指紋認証や顔認証、端末のPINでログインできます。</DialogContentText>
        </DialogContent>
        <DialogActions>
            <Button variant="text" onClick={onClose}>
                キャンセル
            </Button>
            <Button variant="text" onClick={onRegister}>
                パスキーを登録
            </Button>
        </DialogActions>
    </MuiDialog>
);
