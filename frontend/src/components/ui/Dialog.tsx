import {
    Button,
    DialogActions,
    DialogContent,
    DialogContentText,
    DialogTitle,
    Dialog as MuiDialog,
} from "@mui/material";
import { useEffect, useRef } from "react";

export interface DialogProps {
    open: boolean;
    title?: string;
    description?: string;
    variant?: "confirm" | "warning";
    /**
     * @param confirmed 「はい」または「OK」が押されたら true、「いいえ」なら false
     */
    onClose: (confirmed: boolean) => void;
}

export const Dialog = ({ open, title, description, variant, onClose }: DialogProps) => {
    const buttonRef = useRef<HTMLButtonElement>(null);

    useEffect(() => {
        if (open && buttonRef.current) {
            buttonRef.current.focus();
        }
    }, [open]);

    const handleYes = () => {
        onClose(true);
    };

    const handleNo = () => {
        onClose(false);
    };

    return (
        <MuiDialog open={open} onClose={handleNo} aria-labelledby="confirm-dialog-title">
            <DialogTitle id="confirm-dialog-title">{title}</DialogTitle>
            {description && (
                <DialogContent>
                    <DialogContentText>{description}</DialogContentText>
                </DialogContent>
            )}
            <DialogActions>
                {variant === "confirm" ? (
                    <>
                        <Button onClick={handleNo} ref={buttonRef}>
                            いいえ
                        </Button>
                        <Button onClick={handleYes}>はい</Button>
                    </>
                ) : (
                    <Button onClick={handleYes} ref={buttonRef}>
                        OK
                    </Button>
                )}
            </DialogActions>
        </MuiDialog>
    );
};
