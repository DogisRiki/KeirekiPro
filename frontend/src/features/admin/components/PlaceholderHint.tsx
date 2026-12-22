import { Alert, Box } from "@mui/material";
import { Fragment } from "react";

import type { AnnouncementCatalogResponsePlaceholdersItem } from "@/lib/api/generated/keirekiProAPI.schemas";

type PlaceholderHintProps = {
    placeholders: AnnouncementCatalogResponsePlaceholdersItem[];
};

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
