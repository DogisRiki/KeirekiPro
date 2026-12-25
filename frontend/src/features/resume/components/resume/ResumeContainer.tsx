import DeleteIcon from "@mui/icons-material/Delete";
import SaveIcon from "@mui/icons-material/Save";
import { Box, Divider, Typography, useMediaQuery, useTheme } from "@mui/material";
import Grid from "@mui/material/Grid";
import { useIsMutating } from "@tanstack/react-query";
import { useCallback, useRef, useState } from "react";
import { useParams } from "react-router";

import { NotFound } from "@/components/errors";
import { Button, Dialog, Loading } from "@/components/ui";
import {
    BASIC_INFO_ENTRY_ID,
    BottomMenu,
    createCurrentSection,
    DELETE_ENTRY_MUTATION_KEY,
    EntryList,
    ExportRequirements,
    getResumeKey,
    isResumeNotFoundError,
    isTempId,
    sections,
    SectionTabs,
    useAutoSave,
    useDeleteCareer,
    useDeleteCertification,
    useDeletePortfolio,
    useDeleteProject,
    useDeleteSelfPromotion,
    useDeleteSnsPlatform,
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
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const removeEntry = useResumeStore((state) => state.removeEntry);
    const setActiveEntryId = useResumeStore((state) => state.setActiveEntryId);
    const dirtyEntryIds = useResumeStore((state) => state.dirtyEntryIds);

    const isStacked = useMediaQuery(useTheme().breakpoints.down("md"));
    const formRef = useRef<HTMLDivElement>(null);

    const isEntrySaving = useResumeStore((state) => state.savingEntryId !== null);
    const isEntryDeleting = useIsMutating({ mutationKey: DELETE_ENTRY_MUTATION_KEY }) > 0;
    const isSaving = isEntrySaving || isEntryDeleting;

    const title = currentSection.label + "情報";

    const [bottomMenuHeight, setBottomMenuHeight] = useState(0);

    const [autoSaveEnabled, setAutoSaveEnabled] = useState(true);

    const [isResumeNotFound, setIsResumeNotFound] = useState(false);

    const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);

    const { isLoading, isSuccess, isFetching, error } = useGetResumeInfo(resumeId ?? "");

    const isNotFound = isResumeNotFound || isResumeNotFoundError(error);
    usePageName(isNotFound || isLoading ? null : (resume?.resumeName ?? null));

    const mutationOptions = { onResumeNotFound: () => setIsResumeNotFound(true) };
    const saveEntry = useSaveEntry(resumeId ?? "", mutationOptions);
    const deleteCareerMutation = useDeleteCareer(resumeId ?? "", mutationOptions);
    const deleteProjectMutation = useDeleteProject(resumeId ?? "", mutationOptions);
    const deleteCertificationMutation = useDeleteCertification(resumeId ?? "", mutationOptions);
    const deletePortfolioMutation = useDeletePortfolio(resumeId ?? "", mutationOptions);
    const deleteSnsPlatformMutation = useDeleteSnsPlatform(resumeId ?? "", mutationOptions);
    const deleteSelfPromotionMutation = useDeleteSelfPromotion(resumeId ?? "", mutationOptions);

    // 読み込みが終わるまでは、ストアに前の画面で開いた内容が残っている
    const isResumeReady = isSuccess && !isFetching && resume?.id === resumeId;
    useAutoSave({ enabled: autoSaveEnabled && isResumeReady && !isNotFound, saveEntry });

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

    const handleDeleteCurrentEntry = () => {
        if (!activeEntryId || !resume) return;

        if (isTempId(activeEntryId)) {
            // 作成中に一覧から消すと、作成が完了したときに一覧へ戻る
            if (useResumeStore.getState().savingEntryId === activeEntryId) return;
            deleteFromStore(activeEntryId);
            return;
        }

        setDeleteDialogOpen(true);
    };

    const deleteFromStore = (entryId: string) => {
        const sectionKey = getResumeKey(activeSection);
        if (!sectionKey || !resume) return;

        removeEntry(sectionKey, entryId);
        setActiveEntryId(null);
    };

    const handleDeleteDialogClose = (confirmed: boolean) => {
        setDeleteDialogOpen(false);
        if (confirmed && activeEntryId && resume) {
            executeDeleteMutation(activeEntryId);
        }
    };

    const executeDeleteMutation = (entryId: string) => {
        switch (activeSection) {
            case "career":
                deleteCareerMutation.mutate(entryId);
                break;
            case "project":
                deleteProjectMutation.mutate(entryId);
                break;
            case "certification":
                deleteCertificationMutation.mutate(entryId);
                break;
            case "portfolio":
                deletePortfolioMutation.mutate(entryId);
                break;
            case "snsPlatform":
                deleteSnsPlatformMutation.mutate(entryId);
                break;
            case "selfPromotion":
                deleteSelfPromotionMutation.mutate(entryId);
                break;
        }
    };

    const handleSaveCurrentEntry = () => {
        const entryId = activeSection === "basicInfo" ? BASIC_INFO_ENTRY_ID : activeEntryId;
        if (entryId !== null) void saveEntry(entryId);
    };

    if (isNotFound) {
        return <NotFound variant="content" />;
    }

    if (isLoading || !resume) {
        return <Loading active variant="content" sx={{ minHeight: "calc(100vh - 240px)" }} />;
    }

    const showButtons = activeSection === "basicInfo" || activeEntryId !== null;

    const isActiveEntryDirty =
        activeSection === "basicInfo"
            ? dirtyEntryIds.has(BASIC_INFO_ENTRY_ID)
            : activeEntryId !== null && dirtyEntryIds.has(activeEntryId);

    return (
        <>
            <SectionTabs />
            <ExportRequirements onEntryOpened={scrollToForm} />

            <Grid container spacing={3} sx={{ mt: 2, mb: `${bottomMenuHeight}px` }}>
                {currentSection.type === "list" && (
                    <Grid size={{ xs: 12, md: 4 }}>
                        <EntryList onResumeNotFound={() => setIsResumeNotFound(true)} />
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
                        <Box
                            sx={{
                                display: "flex",
                                alignItems: "center",
                                justifyContent: "space-between",
                                p: 2,
                            }}
                        >
                            <Typography variant="h6">{title}</Typography>
                            {showButtons && (
                                <Box sx={{ display: "flex", gap: 1 }}>
                                    <Button
                                        aria-label={`${title}を保存`}
                                        color="info"
                                        size="small"
                                        startIcon={<SaveIcon />}
                                        onClick={handleSaveCurrentEntry}
                                        disabled={isSaving || !isActiveEntryDirty}
                                    >
                                        保存
                                    </Button>
                                    {currentSection.type === "list" && (
                                        <Button
                                            aria-label={`${title}を削除`}
                                            color="error"
                                            size="small"
                                            startIcon={<DeleteIcon />}
                                            onClick={handleDeleteCurrentEntry}
                                        >
                                            削除
                                        </Button>
                                    )}
                                </Box>
                            )}
                        </Box>
                        <Divider />
                        <Box sx={{ display: "flex", flexDirection: "column", justifyContent: "center", p: 3 }}>
                            {createCurrentSection(activeSection)}
                        </Box>
                    </Box>
                </Grid>
            </Grid>
            <BottomMenu
                ref={measuredRef}
                autoSaveEnabled={autoSaveEnabled}
                onAutoSaveToggle={setAutoSaveEnabled}
                onSave={handleSaveCurrentEntry}
                isSaving={isSaving}
                canSave={isActiveEntryDirty}
            />
            <Dialog
                open={dialogProps.open}
                variant="confirm"
                title="このページを離れますか？"
                description="保存されていない変更があります。このまま離れると、変更内容は失われます。"
                onClose={dialogProps.onClose}
            />
            <Dialog
                open={deleteDialogOpen}
                variant="confirm"
                title="削除確認"
                description="このエントリーを削除しますか？この操作は取り消せません。"
                onClose={handleDeleteDialogClose}
            />
        </>
    );
};
