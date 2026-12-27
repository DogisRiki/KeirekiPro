import { Typography } from "@mui/material";

import { TextField } from "@/components/ui";
import { InputGuide, useResumeStore, WORKING_CONDITION_FIELDS, WORKING_CONDITIONS_ENTRY_ID } from "@/features/resume";

export const WorkingConditionsSection = () => {
    const workingConditions = useResumeStore((state) => state.resume?.workingConditions);
    const updateWorkingConditions = useResumeStore((state) => state.updateWorkingConditions);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);

    if (!workingConditions) {
        return null;
    }

    const errors = getEntryErrors(WORKING_CONDITIONS_ENTRY_ID);

    return (
        <>
            <Typography variant="body2" sx={{ color: "text.secondary", mb: 4 }}>
                業務委託の案件に応募するときに入力してください。正社員などの求人に応募するときは、入力不要です。
                <br />
                入力した項目だけが、エクスポートした書類に表示されます。
            </Typography>
            {WORKING_CONDITION_FIELDS.map(({ name, label, example }, index) => (
                <TextField
                    key={name}
                    label={label}
                    fullWidth
                    value={workingConditions[name]}
                    onChange={(e) => updateWorkingConditions({ [name]: e.target.value })}
                    error={!!errors[name]?.length}
                    helperText={<InputGuide errors={errors[name]} example={example} />}
                    slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                    sx={index < WORKING_CONDITION_FIELDS.length - 1 ? { mb: 4 } : undefined}
                />
            ))}
        </>
    );
};
