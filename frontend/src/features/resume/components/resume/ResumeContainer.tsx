import { Box, Dialog as FullScreenDialog, Divider, Typography, useMediaQuery, useTheme } from "@mui/material";
import Grid from "@mui/material/Grid";
import { useCallback, useId, useRef, useState } from "react";
import { useParams } from "react-router";

import { NotFound } from "@/components/errors";
import { Dialog, Loading } from "@/components/ui";
import {
    BottomMenu,
    createCurrentSection,
    EntryList,
    ExportRequirements,
    EXTRA_WIDE_MIN_WIDTH,
    isResumeNotFoundError,
    ResumePreview,
    sections,
    SectionTabs,
    SIDE_PREVIEW_MIN_WIDTH,
    useAutoSave,
    useGetResumeInfo,
    useResumePdfSettings,
    useResumeStore,
    useSaveEntry,
} from "@/features/resume";
import { useNavigationBlocker, usePageName } from "@/hooks";
import { useLocationBarStore } from "@/stores";

export const ResumeContainer = () => {
    const { id: resumeId } = useParams<{ id: string }>();

    const isDirty = useResumeStore((state) => state.isDirty);
    const { dialogProps } = useNavigationBlocker(isDirty);

    const activeSection = useResumeStore((state) => state.activeSection);
    const currentSection = sections.find((section) => section.key === activeSection)!;

    const resume = useResumeStore((state) => state.resume);

    const isStacked = useMediaQuery(useTheme().breakpoints.down("md"));
    const isWide = useMediaQuery(`(min-width:${SIDE_PREVIEW_MIN_WIDTH}px)`);
    const isExtraWide = useMediaQuery(`(min-width:${EXTRA_WIDE_MIN_WIDTH}px)`);
    const listColumns = isWide && !isExtraWide ? 5 : 4;
    const formRef = useRef<HTMLDivElement>(null);

    const { key, label } = currentSection;
    const title = key === "summary" || key === "workingConditions" ? label : label + "情報";

    const [bottomMenuHeight, setBottomMenuHeight] = useState(0);

    const isLocationHidden = useLocationBarStore((state) => state.isHidden);
    const pdfSettings = useResumePdfSettings(resumeId ?? "");
    const previewTitleId = useId();
    const [isPreviewOpen, setIsPreviewOpen] = useState(false);

    const [isResumeNotFound, setIsResumeNotFound] = useState(false);

    const { isLoading, isSuccess, isFetching, error } = useGetResumeInfo(resumeId ?? "");

    const isNotFound = isResumeNotFound || isResumeNotFoundError(error);
    usePageName(isNotFound || isLoading ? null : (resume?.resumeName ?? null));

    const handleResumeNotFound = () => setIsResumeNotFound(true);
    const saveEntry = useSaveEntry(resumeId ?? "", { onResumeNotFound: handleResumeNotFound });

    // 読み込みが終わるまでは、ストアに前の画面で開いた内容が残っている
    const isResumeReady = isSuccess && !isFetching && resume?.id === resumeId;
    const saveNow = useAutoSave({ enabled: isResumeReady && !isNotFound, saveEntry });

    const measuredRef = useCallback((node: HTMLDivElement | null) => {
        if (node === null) return;
        const observer = new ResizeObserver(() => setBottomMenuHeight(node.offsetHeight));
        observer.observe(node);
        return () => observer.disconnect();
    }, []);

    // 一覧と入力画面が縦に並ぶ幅では、入力画面が一覧の下に隠れる
    const scrollToForm = () => {
        if (isStacked) formRef.current?.scrollIntoView({ behavior: "smooth", block: "start" });
    };

    if (isNotFound) {
        return <NotFound variant="content" />;
    }

    if (isLoading || !resume) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 240px)" }} />;
    }

    // 画面に固定したヘッダーの高さに、余白を加えた値
    const previewTop = isLocationHidden ? 96 : 120;
    const preview = (
        <ResumePreview
            titleId={previewTitleId}
            resume={resume}
            settings={pdfSettings.settings}
            isSettingsEditable={pdfSettings.isEditable}
            onSettingsChange={pdfSettings.updateSettings}
            onClose={isWide ? undefined : () => setIsPreviewOpen(false)}
        />
    );

    return (
        <>
            <Box
                sx={{
                    mb: `${bottomMenuHeight}px`,
                    // 書類を横に表示するときだけ、ほかの画面と同じ幅の枠より広げて、画面の中央に置く
                    ...(isWide && {
                        "--editor-width": "min(100vw - 48px, 2026px)",
                        display: "flex",
                        alignItems: "flex-start",
                        gap: 3,
                        width: "var(--editor-width)",
                        ml: "calc((100% - var(--editor-width)) / 2)",
                    }),
                }}
            >
                <Box sx={{ flex: 1, minWidth: 0 }}>
                    <SectionTabs />
                    <ExportRequirements onEntryOpened={scrollToForm} />

                    <Grid container spacing={3} sx={{ mt: 2 }}>
                        {currentSection.type === "list" && (
                            <Grid size={{ xs: 12, md: listColumns }}>
                                <EntryList onResumeNotFound={handleResumeNotFound} onEntryOpened={scrollToForm} />
                            </Grid>
                        )}
                        <Grid size={{ xs: 12, md: currentSection.type === "list" ? 12 - listColumns : 12 }}>
                            <Box
                                ref={formRef}
                                sx={{
                                    bgcolor: "background.paper",
                                    borderRadius: 2,
                                    boxShadow: 1,
                                    scrollMarginTop: 120,
                                }}
                            >
                                <Typography variant="h6" sx={{ p: 2 }}>
                                    {title}
                                </Typography>
                                <Divider />
                                <Box sx={{ display: "flex", flexDirection: "column", justifyContent: "center", p: 3 }}>
                                    {createCurrentSection(activeSection)}
                                </Box>
                            </Box>
                        </Grid>
                    </Grid>
                </Box>
                {isWide && (
                    <Box
                        sx={{
                            position: "sticky",
                            top: previewTop,
                            flex: "none",
                            width: "clamp(540px, 39vw, 850px)",
                            height: `calc(100vh - ${previewTop + bottomMenuHeight + 24}px)`,
                            borderRadius: 2,
                            boxShadow: 1,
                            overflow: "hidden",
                        }}
                    >
                        {preview}
                    </Box>
                )}
            </Box>
            <FullScreenDialog
                fullScreen
                open={isPreviewOpen && !isWide}
                onClose={() => setIsPreviewOpen(false)}
                aria-labelledby={previewTitleId}
            >
                {preview}
            </FullScreenDialog>
            <BottomMenu
                ref={measuredRef}
                onSaveNow={saveNow}
                pdfSettings={pdfSettings.isEditable ? (pdfSettings.settings ?? undefined) : undefined}
                onPreviewOpen={isWide ? undefined : () => setIsPreviewOpen(true)}
            />
            <Dialog
                open={dialogProps.open}
                variant="confirm"
                title="このページを離れますか？"
                description="保存されていない変更があります。このまま離れると、変更内容は失われます。"
                onClose={dialogProps.onClose}
            />
        </>
    );
};
