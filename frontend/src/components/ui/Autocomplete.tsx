import type { AutocompleteProps } from "@mui/material";
import { Autocomplete as MUIAutocomplete } from "@mui/material";

export const Autocomplete = <Value,>(props: AutocompleteProps<Value, any, any, any>) => {
    return <MUIAutocomplete {...props} />;
};
