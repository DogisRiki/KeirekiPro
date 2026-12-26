import { Box, Divider, Typography, useMediaQuery, useTheme } from "@mui/material";
import Grid from "@mui/material/Grid";
import { useCallback, useRef, useState } from "react";
import { useParams } from "react-router";

import { NotFound } from "@/components/errors";
import { Dialog, Loading } from "@/components/ui";
import {
    BottomMenu,
    createCurrentSection,
    EntryList,
    ExportRequirements,
    isResumeNotFoundError,
    sections,
    SectionTabs,
    useAutoSave,
    useGetResumeInfo,
    useResumeStore,
    useSaveEntry,
} from "@/features/resume";
import { useNavigationBlocker, usePageName } from "@/hooks";

export const ResumeContainer = () => {
    const { id: resumeId } = useParams<{ id: string }>();

    const isDirty = useResumeStore((state) => state.isDirty);
    const { dialogProps } = useNavigationBlocker(isDirty);

    const activeSection = useResumeStore((state) => state.activeSection);
    const currentSection = sections.find((section) => section.key === activeSection)!;

    const resume = useResumeStore((state) => state.resume);

    const isStacked = useMediaQuery(useTheme().breakpoints.down("md"));
    const formRef = useRef<HTMLDivElement>(null);

    const title = currentSection.key === "summary" ? currentSection.label : currentSection.label + "情報";

    const [bottomMenuHeight, setBottomMenuHeight] = useState(0);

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

    return (
        <>
            <SectionTabs />
            <ExportRequirements onEntryOpened={scrollToForm} />

            <Grid container spacing={3} sx={{ mt: 2, mb: `${bottomMenuHeight}px` }}>
                {currentSection.type === "list" && (
                    <Grid size={{ xs: 12, md: 4 }}>
                        <EntryList onResumeNotFound={handleResumeNotFound} onEntryOpened={scrollToForm} />
                    </Grid>
                )}
                <Grid size={{ xs: 12, md: currentSection.type === "list" ? 8 : 12 }}>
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
            <BottomMenu ref={measuredRef} onSaveNow={saveNow} />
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
