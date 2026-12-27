import AddIcon from "@mui/icons-material/Add";
import { Box, Typography } from "@mui/material";
import { Fragment } from "react";

import { Button } from "@/components/ui";
import type { ListSectionName } from "@/features/resume";
import { ENTRY_LABELS, getEntryExamples, useResumeStore } from "@/features/resume";

interface EmptyEntryGuideProps {
    section: ListSectionName;
    onAdd: () => void;
}

export const EmptyEntryGuide = ({ section, onAdd }: EmptyEntryGuideProps) => {
    const occupation = useResumeStore((state) => state.resume?.occupation);
    const label = ENTRY_LABELS[section];
    const examples = getEntryExamples(section, occupation);

    return (
        <>
            <Typography variant="body2" sx={{ mb: 2 }}>
                {`${label}はまだ登録されていません。`}
            </Typography>
            <Box
                sx={{
                    border: "1px dashed",
                    borderColor: "action.disabled",
                    borderRadius: 2,
                    px: 2,
                    pt: 1.5,
                    pb: 2,
                    mb: 2,
                }}
            >
                <Typography variant="caption" component="p" sx={{ color: "text.secondary", fontWeight: 500, mb: 1 }}>
                    記入例
                </Typography>
                <Box
                    component="dl"
                    sx={{
                        m: 0,
                        display: "grid",
                        gridTemplateColumns: "auto minmax(0, 1fr)",
                        columnGap: 2,
                        rowGap: 0.5,
                        fontSize: "0.875rem",
                    }}
                >
                    {examples.map(({ name, value }) => (
                        <Fragment key={name}>
                            <Box component="dt" sx={{ color: "text.secondary" }}>
                                {name}
                            </Box>
                            <Box component="dd" sx={{ m: 0, overflowWrap: "anywhere" }}>
                                {value}
                            </Box>
                        </Fragment>
                    ))}
                </Box>
            </Box>
            <Box sx={{ textAlign: "center" }}>
                <Button startIcon={<AddIcon />} onClick={onAdd}>
                    {`${label}を追加`}
                </Button>
            </Box>
        </>
    );
};
