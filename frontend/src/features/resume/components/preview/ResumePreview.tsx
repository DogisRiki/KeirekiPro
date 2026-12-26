import CloseIcon from "@mui/icons-material/Close";
import ExpandLessIcon from "@mui/icons-material/ExpandLess";
import TuneIcon from "@mui/icons-material/Tune";
import { Box, Button, Divider, IconButton, Typography } from "@mui/material";
import { useDeferredValue, useMemo, useState } from "react";

import type { Resume } from "@/features/resume";
import { buildResumeDocument, PdfSettingsForm, ResumePages } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";

interface ResumePreviewProps {
    /** 「プレビュー」の見出しの ID */
    titleId: string;
    resume: Resume;
    /** 読み込みが終わるまでは null */
    settings: PdfSettings | null;
    isSettingsEditable: boolean;
    onSettingsChange: (settings: PdfSettings) => void;
    onClose?: () => void;
}

export const ResumePreview = ({
    titleId,
    resume,
    settings,
    isSettingsEditable,
    onSettingsChange,
    onClose,
}: ResumePreviewProps) => {
    const [showsSettings, setShowsSettings] = useState(false);

    // 書類の表示に時間がかかっても、文字の入力が遅れないようにする
    const deferredResume = useDeferredValue(resume);
    const deferredSettings = useDeferredValue(settings);
    const resumeDocument = useMemo(() => buildResumeDocument(deferredResume), [deferredResume]);

    return (
        <Box
            component="section"
            aria-labelledby={titleId}
            sx={{ display: "flex", flexDirection: "column", height: "100%", bgcolor: "background.paper" }}
        >
            <Box sx={{ display: "flex", alignItems: "center", gap: 1, px: 2, height: 64, flex: "none" }}>
                <Typography id={titleId} variant="h6" component="h2" sx={{ flex: 1 }}>
                    プレビュー
                </Typography>
                <Button
                    size="small"
                    variant="outlined"
                    startIcon={<TuneIcon />}
                    endIcon={showsSettings ? <ExpandLessIcon /> : undefined}
                    aria-expanded={showsSettings}
                    disabled={!isSettingsEditable}
                    onClick={() => setShowsSettings((shows) => !shows)}
                >
                    PDFの設定
                </Button>
                {onClose && (
                    <IconButton aria-label="プレビューを閉じる" onClick={onClose}>
                        <CloseIcon />
                    </IconButton>
                )}
            </Box>
            <Divider />
            {showsSettings && settings && (
                <>
                    <PdfSettingsForm settings={settings} onChange={onSettingsChange} />
                    <Divider />
                </>
            )}
            <Box
                role="region"
                aria-label="書類"
                // キーボードでもスクロールできるようにする
                tabIndex={0}
                sx={{
                    flex: 1,
                    minHeight: 0,
                    overflowY: "scroll",
                    p: 2,
                    bgcolor: (theme) => (theme.palette.mode === "dark" ? "background.default" : "#E0E3E7"),
                }}
            >
                <Box sx={{ maxWidth: 900, mx: "auto" }}>
                    {deferredSettings && <ResumePages resumeDocument={resumeDocument} settings={deferredSettings} />}
                </Box>
            </Box>
        </Box>
    );
};
