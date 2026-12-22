import type { CheckboxProps } from "@mui/material";
import { Checkbox as MUICheckbox } from "@mui/material";

export const Checkbox = (props: CheckboxProps) => {
    return <MUICheckbox {...props} />;
};
