import { TextField } from "@/components/ui";
import { env } from "@/config/env";
import { InputGuide, LONG_TEXT_MAX_LENGTH, NoEntrySelected, getExamples, useResumeStore } from "@/features/resume";

const DEFAULT_NAME = "新しいポートフォリオ";

export const PortfolioSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const updateEntry = useResumeStore((state) => state.updateEntry);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);
    const examples = getExamples(useResumeStore((state) => state.resume?.occupation)).portfolio;

    const currentPortfolio = resume?.portfolios?.find((p) => p.id === activeEntryId) ?? null;

    if (!currentPortfolio) {
        return <NoEntrySelected section="portfolio" message="一覧からポートフォリオを選択してください。" />;
    }

    const errors = getEntryErrors(currentPortfolio.id);

    const handleNameFocus = () => {
        if (currentPortfolio.name === DEFAULT_NAME) {
            updateEntry("portfolios", currentPortfolio.id, { name: "" });
        }
    };

    return (
        <>
            <TextField
                label="ポートフォリオ名"
                fullWidth
                required
                value={currentPortfolio.name}
                onChange={(e) => updateEntry("portfolios", currentPortfolio.id, { name: e.target.value })}
                onFocus={handleNameFocus}
                error={!!errors.name?.length}
                helperText={<InputGuide errors={errors.name} example={examples.name} />}
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                sx={{ mb: 4 }}
            />
            <TextField
                label="ポートフォリオ概要"
                fullWidth
                required
                multiline
                minRows={8}
                value={currentPortfolio.overview}
                onChange={(e) => updateEntry("portfolios", currentPortfolio.id, { overview: e.target.value })}
                error={!!errors.overview?.length}
                helperText={
                    <InputGuide
                        errors={errors.overview}
                        example={examples.overview}
                        count={{ value: currentPortfolio.overview, max: LONG_TEXT_MAX_LENGTH }}
                    />
                }
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                sx={{ mb: 4 }}
            />
            <TextField
                type="url"
                label="リンク"
                fullWidth
                required
                value={currentPortfolio.link}
                onChange={(e) => updateEntry("portfolios", currentPortfolio.id, { link: e.target.value })}
                error={!!errors.link?.length}
                helperText={<InputGuide errors={errors.link} example={env.APP_URL} />}
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                sx={{ mb: 4 }}
            />
            <TextField
                label="技術スタック"
                fullWidth
                multiline
                minRows={4}
                value={currentPortfolio.techStack ?? ""}
                onChange={(e) => updateEntry("portfolios", currentPortfolio.id, { techStack: e.target.value })}
                error={!!errors.techStack?.length}
                helperText={
                    <InputGuide
                        errors={errors.techStack}
                        example={examples.techStack}
                        count={{ value: currentPortfolio.techStack ?? "", max: LONG_TEXT_MAX_LENGTH }}
                    />
                }
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
            />
        </>
    );
};
