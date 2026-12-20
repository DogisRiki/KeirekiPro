import { Alert, Box } from "@mui/material";
import { Fragment } from "react";

import type { AnnouncementCatalogResponsePlaceholdersItem } from "@/lib/api/generated/keirekiProAPI.schemas";

type PlaceholderHintProps = {
    /** 差し込める項目の一覧(カタログの答えのまま) */
    placeholders: AnnouncementCatalogResponsePlaceholdersItem[];
};

/**
 * 差し込める項目と、その差し込みの文字列の書き方の案内
 * 項目ごとに、`{{キー}}` の書き方と、項目の名前と、値が空のときに入れる言葉を出す
 */
export const PlaceholderHint = ({ placeholders }: PlaceholderHintProps) => {
    if (placeholders.length === 0) return null;

    return (
        <Alert severity="info" sx={{ mb: 3 }}>
            差し込み項目:{" "}
            {placeholders.map((placeholder, index) => (
                <Fragment key={placeholder.key}>
                    {index > 0 && "、"}
                    <Box component="strong">{`{{${placeholder.key}}}`}</Box> {placeholder.label}
                    (未設定の場合は「{placeholder.fallback}」)
                </Fragment>
            ))}
        </Alert>
    );
};
