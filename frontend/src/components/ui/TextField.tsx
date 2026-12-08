import type { TextFieldProps as MUITextFieldProps } from "@mui/material";
import { TextField as MUITextField } from "@mui/material";
import type { Ref } from "react";

type TextFieldProps = MUITextFieldProps & {
    /** 入力欄の外枠の要素への参照 */
    ref?: Ref<HTMLDivElement>;
};

/**
 * テキストフィールド
 */
export const TextField = ({ ref, ...props }: TextFieldProps) => {
    return <MUITextField ref={ref} {...props} />;
};
