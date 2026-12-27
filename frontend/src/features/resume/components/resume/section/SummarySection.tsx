import { TextField } from "@/components/ui";
import {
    InputGuide,
    getExamples,
    SUMMARY_ENTRY_ID,
    SUMMARY_FIELD_ID,
    SUMMARY_MAX_LENGTH,
    useResumeStore,
} from "@/features/resume";

export const SummarySection = () => {
    const summary = useResumeStore((state) => state.resume?.summary);
    const updateSummary = useResumeStore((state) => state.updateSummary);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);
    const examples = getExamples(useResumeStore((state) => state.resume?.occupation));

    if (summary === undefined) {
        return null;
    }

    const errors = getEntryErrors(SUMMARY_ENTRY_ID);

    return (
        <TextField
            id={SUMMARY_FIELD_ID}
            label="職務要約"
            fullWidth
            required
            multiline
            minRows={8}
            value={summary}
            onChange={(e) => updateSummary(e.target.value)}
            error={!!errors.summary?.length}
            helperText={
                <InputGuide
                    errors={errors.summary}
                    example={examples.summary}
                    count={{ value: summary, max: SUMMARY_MAX_LENGTH }}
                />
            }
            slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
        />
    );
};
