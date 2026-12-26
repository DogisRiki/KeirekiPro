import CheckIcon from "@mui/icons-material/Check";
import ChevronRightIcon from "@mui/icons-material/ChevronRight";
import { Box, ButtonBase, useTheme } from "@mui/material";
import { flushSync } from "react-dom";

import type { ExportRequirement } from "@/features/resume";
import {
    addNewEntry,
    BASIC_INFO_FIELD_IDS,
    EXTRA_WIDE_MIN_WIDTH,
    getEditScreenColors,
    getExportRequirements,
    getResumeKey,
    isTempId,
    SIDE_PREVIEW_MIN_WIDTH,
    SUMMARY_FIELD_ID,
    useResumeStore,
} from "@/features/resume";

interface ExportRequirementsProps {
    onEntryOpened: () => void;
}

export const ExportRequirements = ({ onEntryOpened }: ExportRequirementsProps) => {
    const colors = getEditScreenColors(useTheme());
    const resume = useResumeStore((state) => state.resume);

    if (!resume) return null;

    const requirements = getExportRequirements(resume);
    const missingCount = requirements.filter(({ isFilled }) => !isFilled).length;

    const openInput = (key: ExportRequirement["key"]) => {
        const { setActiveSection, setActiveEntryId } = useResumeStore.getState();

        if (key === "date" || key === "lastName" || key === "firstName") {
            // 別のタブを表示しているときは、基本のタブを描画し終えないと、カーソルを移す入力欄が無い
            flushSync(() => setActiveSection("basicInfo"));
            document.getElementById(BASIC_INFO_FIELD_IDS[key])?.focus();
            return;
        }

        if (key === "summary") {
            flushSync(() => setActiveSection("summary"));
            document.getElementById(SUMMARY_FIELD_ID)?.focus();
            return;
        }

        const listKey = getResumeKey(key);
        if (!listKey) return;
        flushSync(() => {
            setActiveSection(key);
            const unsavedEntry = resume[listKey].find(({ id }) => isTempId(id));
            if (unsavedEntry) {
                setActiveEntryId(unsavedEntry.id);
            } else {
                addNewEntry();
            }
        });
        onEntryOpened();
    };

    return (
        <Box
            component="section"
            aria-labelledby="export-requirements-title"
            sx={{
                bgcolor: "background.paper",
                borderRadius: 2,
                boxShadow: 1,
                mt: 2,
                px: { xs: "16px", sm: "20px" },
                py: { xs: "14px", sm: "16px" },
            }}
        >
            <Box sx={{ display: "flex", justifyContent: "space-between", alignItems: "baseline", mb: "12px" }}>
                <Box
                    component="h2"
                    id="export-requirements-title"
                    sx={{ m: 0, fontSize: 14, lineHeight: "20px", fontWeight: 700 }}
                >
                    エクスポートに必要な項目
                </Box>
                <Box
                    component="span"
                    sx={{
                        fontSize: 13,
                        lineHeight: "20px",
                        fontWeight: 500,
                        color: missingCount > 0 ? "primary.main" : colors.success,
                    }}
                >
                    {missingCount > 0 ? `あと${missingCount}項目` : "すべて入力済み"}
                </Box>
            </Box>
            <Box
                component="ul"
                sx={{
                    display: "grid",
                    gridTemplateColumns: {
                        xs: "repeat(3, 1fr)",
                        md: "repeat(4, 1fr)",
                        lg: "repeat(7, 1fr)",
                    },
                    // 書類を横に表示する幅では、7列にすると項目の名前が収まらない
                    [`@media (min-width:${SIDE_PREVIEW_MIN_WIDTH}px) and (max-width:${EXTRA_WIDE_MIN_WIDTH - 0.05}px)`]:
                        {
                            gridTemplateColumns: "repeat(4, 1fr)",
                        },
                    gap: "12px 8px",
                    listStyle: "none",
                    m: 0,
                    p: 0,
                    fontSize: { xs: 12, sm: 13 },
                    lineHeight: "20px",
                }}
            >
                {requirements.map(({ key, label, isFilled }) => (
                    <Box component="li" key={key} sx={{ minWidth: 0 }}>
                        <Box
                            sx={{
                                height: 4,
                                borderRadius: "2px",
                                mb: "8px",
                                bgcolor: isFilled ? "primary.main" : colors.track,
                            }}
                        />
                        {isFilled ? (
                            <Box sx={{ display: "flex", alignItems: "center", gap: "3px", color: colors.muted }}>
                                <CheckIcon titleAccess="入力済み" sx={{ fontSize: 15, color: colors.success }} />
                                {label}
                            </Box>
                        ) : (
                            <ButtonBase
                                onClick={() => openInput(key)}
                                sx={{
                                    font: "inherit",
                                    fontWeight: 700,
                                    color: "primary.main",
                                    gap: "3px",
                                    textAlign: "left",
                                    borderRadius: "4px",
                                    "&:hover": { textDecoration: "underline" },
                                    "&.Mui-focusVisible": { outline: "2px solid", outlineOffset: 2 },
                                    // 文字の高さのままでは指で押しにくいので、押せる範囲だけを上下に広げる
                                    "&::after": { content: '""', position: "absolute", inset: "-10px 0" },
                                }}
                            >
                                {label}を入力
                                <ChevronRightIcon sx={{ fontSize: 16 }} />
                            </ButtonBase>
                        )}
                    </Box>
                ))}
            </Box>
        </Box>
    );
};
