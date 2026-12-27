import { TextField } from "@/components/ui";
import { InputGuide, LONG_TEXT_MAX_LENGTH, NoEntrySelected, getExamples, useResumeStore } from "@/features/resume";

const DEFAULT_NAME = "新しい自己PR";

export const SelfPromotionSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const updateEntry = useResumeStore((state) => state.updateEntry);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);
    const examples = getExamples(useResumeStore((state) => state.resume?.occupation)).selfPromotion;

    const currentSelfPromotion = resume?.selfPromotions?.find((s) => s.id === activeEntryId) ?? null;

    if (!currentSelfPromotion) {
        return <NoEntrySelected section="selfPromotion" message="一覧から自己PRを選択してください。" />;
    }

    const errors = getEntryErrors(currentSelfPromotion.id);

    const handleTitleFocus = () => {
        if (currentSelfPromotion.title === DEFAULT_NAME) {
            updateEntry("selfPromotions", currentSelfPromotion.id, { title: "" });
        }
    };

    return (
        <>
            <TextField
                label="タイトル"
                fullWidth
                required
                value={currentSelfPromotion.title}
                onChange={(e) => updateEntry("selfPromotions", currentSelfPromotion.id, { title: e.target.value })}
                onFocus={handleTitleFocus}
                error={!!errors.title?.length}
                helperText={<InputGuide errors={errors.title} example={examples.title} />}
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                sx={{ mb: 4 }}
            />
            <TextField
                label="内容"
                fullWidth
                required
                multiline
                minRows={10}
                value={currentSelfPromotion.content}
                onChange={(e) => updateEntry("selfPromotions", currentSelfPromotion.id, { content: e.target.value })}
                error={!!errors.content?.length}
                helperText={
                    <InputGuide
                        errors={errors.content}
                        example={examples.content}
                        count={{ value: currentSelfPromotion.content, max: LONG_TEXT_MAX_LENGTH }}
                    />
                }
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
            />
        </>
    );
};
