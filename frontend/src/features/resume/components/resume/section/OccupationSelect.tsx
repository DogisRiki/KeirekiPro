import { FormControl, FormHelperText, InputLabel, ListSubheader, MenuItem } from "@mui/material";
import { useId } from "react";

import { Select } from "@/components/ui";
import type { Occupation } from "@/features/resume";
import { OCCUPATION_GROUPS, useResumeStore } from "@/features/resume";

/** MUI の Select は子に role="option" を渡す。見出しが選択肢として読み上げられないように、受け取らない */
const GroupHeading = ({ children }: { children: string }) => (
    <ListSubheader role="presentation" disableSticky sx={{ lineHeight: "36px" }}>
        {children}
    </ListSubheader>
);

export const OccupationSelect = () => {
    const occupation = useResumeStore((state) => state.resume?.occupation);
    const updateOccupation = useResumeStore((state) => state.updateOccupation);
    const labelId = useId();

    return (
        <FormControl fullWidth sx={{ mb: 4 }}>
            <InputLabel shrink id={labelId}>
                職種
            </InputLabel>
            <Select
                labelId={labelId}
                label="職種"
                displayEmpty
                notched
                value={occupation ?? ""}
                onChange={(e) => updateOccupation((e.target.value || null) as Occupation | null)}
                sx={occupation ? undefined : { "& .MuiSelect-select": { color: "text.disabled" } }}
                MenuProps={{ slotProps: { paper: { style: { maxHeight: 440 } } } }}
            >
                <MenuItem value="" sx={{ color: "text.disabled", fontStyle: "italic" }}>
                    未選択
                </MenuItem>
                {OCCUPATION_GROUPS.flatMap((group) => [
                    <GroupHeading key={group.label}>{group.label}</GroupHeading>,
                    ...group.occupations.map(({ value, label }) => (
                        <MenuItem key={value} value={value} sx={{ pl: 4 }}>
                            {label}
                        </MenuItem>
                    )),
                ])}
            </Select>
            <FormHelperText>選択した職種に合わせて、作業工程の選択肢と記入例が変わります。</FormHelperText>
        </FormControl>
    );
};
