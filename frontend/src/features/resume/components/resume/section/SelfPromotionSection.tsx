import { Box } from "@mui/material";

import { TextField } from "@/components/ui";
import { useResumeStore } from "@/features/resume";
import { stringListToBulletList } from "@/utils";

const DEFAULT_NAME = "新しい自己PR";

export const SelfPromotionSection = () => {
    const resume = useResumeStore((state) => state.resume);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const updateEntry = useResumeStore((state) => state.updateEntry);
    const getEntryErrors = useResumeStore((state) => state.getEntryErrors);

    const currentSelfPromotion = resume?.selfPromotions?.find((s) => s.id === activeEntryId) ?? null;

    if (!currentSelfPromotion) {
        return <Box sx={{ p: 2, color: "text.secondary" }}>一覧から自己PRを選択してください。</Box>;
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
                placeholder="（例）技術的な課題解決能力"
                value={currentSelfPromotion.title}
                onChange={(e) => updateEntry("selfPromotions", currentSelfPromotion.id, { title: e.target.value })}
                onFocus={handleTitleFocus}
                error={!!errors.title?.length}
                helperText={stringListToBulletList(errors.title)}
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
                sx={{ mb: 4 }}
            />
            <TextField
                label="内容"
                fullWidth
                required
                multiline
                minRows={10}
                placeholder="（例）常に技術トレンドをキャッチアップし、適切な技術選定と実装を行うことができます。 特に、パフォーマンス最適化とスケーラブルなアーキテクチャ設計に強みがあり、 前職では機能改善により平均レスポンスタイムを60%削減した実績があります。"
                value={currentSelfPromotion.content}
                onChange={(e) => updateEntry("selfPromotions", currentSelfPromotion.id, { content: e.target.value })}
                error={!!errors.content?.length}
                helperText={stringListToBulletList(errors.content)}
                slotProps={{ inputLabel: { shrink: true }, formHelperText: { sx: { whiteSpace: "pre-line" } } }}
            />
        </>
    );
};
