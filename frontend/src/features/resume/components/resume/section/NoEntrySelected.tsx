import { Box } from "@mui/material";

import type { ListSectionName } from "@/features/resume";
import { ENTRY_GUIDES, getResumeKey, useResumeStore } from "@/features/resume";

interface NoEntrySelectedProps {
    section: ListSectionName;
    message: string;
}

export const NoEntrySelected = ({ section, message }: NoEntrySelectedProps) => {
    const listKey = getResumeKey(section);
    const isEmpty = useResumeStore((state) => !!listKey && state.resume?.[listKey].length === 0);

    return (
        <Box sx={{ p: 2, color: "text.secondary" }}>
            {isEmpty ? `「${ENTRY_GUIDES[section].label}を追加」を押すと、ここに入力項目が表示されます。` : message}
        </Box>
    );
};
