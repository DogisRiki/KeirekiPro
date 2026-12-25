import DeleteIcon from "@mui/icons-material/Delete";
import SaveIcon from "@mui/icons-material/Save";
import { Box, Divider, Typography } from "@mui/material";
import Grid from "@mui/material/Grid";
import dayjs from "dayjs";
import { useState } from "react";
import { useParams } from "react-router";

import { NotFound } from "@/components/errors";
import { Button, Dialog, Loading } from "@/components/ui";
import {
    BASIC_INFO_ENTRY_ID,
    BottomMenu,
    buildPayloadForEntry,
    createCurrentSection,
    EntryList,
    getResumeKey,
    isResumeNotFoundError,
    isTempId,
    sections,
    SectionTabs,
    useAutoSave,
    useCreateCareer,
    useCreateCertification,
    useCreatePortfolio,
    useCreateProject,
    useCreateSelfPromotion,
    useCreateSnsPlatform,
    useDeleteCareer,
    useDeleteCertification,
    useDeletePortfolio,
    useDeleteProject,
    useDeleteSelfPromotion,
    useDeleteSnsPlatform,
    useGetResumeInfo,
    useResumeStore,
    useUpdateCareer,
    useUpdateCertification,
    useUpdatePortfolio,
    useUpdateProject,
    useUpdateResumeBasic,
    useUpdateSelfPromotion,
    useUpdateSnsPlatform,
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

    const title = currentSection.label + "情報";

    const [bottomMenuHeight, setBottomMenuHeight] = useState(0);

    const [autoSaveEnabled, setAutoSaveEnabled] = useState(false);

    const [isResumeNotFound, setIsResumeNotFound] = useState(false);

    const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);

    const { isLoading, error } = useGetResumeInfo(resumeId ?? "");

    const isNotFound = isResumeNotFound || isResumeNotFoundError(error);
    usePageName(isNotFound || isLoading ? null : (resume?.resumeName ?? null));

    const updateBasicMutation = useUpdateResumeBasic(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });

    const createCareerMutation = useCreateCareer(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const updateCareerMutation = useUpdateCareer(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const deleteCareerMutation = useDeleteCareer(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });

    const createProjectMutation = useCreateProject(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const updateProjectMutation = useUpdateProject(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const deleteProjectMutation = useDeleteProject(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });

    const createCertificationMutation = useCreateCertification(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const updateCertificationMutation = useUpdateCertification(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const deleteCertificationMutation = useDeleteCertification(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });

    const createPortfolioMutation = useCreatePortfolio(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const updatePortfolioMutation = useUpdatePortfolio(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const deletePortfolioMutation = useDeletePortfolio(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });

    const createSnsPlatformMutation = useCreateSnsPlatform(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const updateSnsPlatformMutation = useUpdateSnsPlatform(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const deleteSnsPlatformMutation = useDeleteSnsPlatform(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });

    const createSelfPromotionMutation = useCreateSelfPromotion(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const updateSelfPromotionMutation = useUpdateSelfPromotion(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });
    const deleteSelfPromotionMutation = useDeleteSelfPromotion(resumeId ?? "", {
        onResumeNotFound: () => setIsResumeNotFound(true),
    });

    useAutoSave({
        enabled: autoSaveEnabled,
        resumeId: resumeId ?? "",
        updateBasicMutation,
        createCareerMutation,
        updateCareerMutation,
        createProjectMutation,
        updateProjectMutation,
        createCertificationMutation,
        updateCertificationMutation,
        createPortfolioMutation,
        updatePortfolioMutation,
        createSnsPlatformMutation,
        updateSnsPlatformMutation,
        createSelfPromotionMutation,
        updateSelfPromotionMutation,
    });

    const measuredRef = (node: HTMLDivElement | null) => {
        if (node !== null) {
            setBottomMenuHeight(node.offsetHeight);
        }
    };

    const handleDeleteCurrentEntry = () => {
        if (!activeEntryId || !resume) return;

        if (isTempId(activeEntryId)) {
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

    const formatDateSafe = (date: string | null | undefined): string => {
        if (!date) return "";
        const parsed = dayjs(date);
        return parsed.isValid() ? parsed.format("YYYY-MM-DD") : "";
    };

    const handleSaveCurrentEntry = () => {
        if (!resume || !resumeId) return;

        if (activeSection === "basicInfo") {
            updateBasicMutation.mutate({
                resumeName: resume.resumeName,
                date: formatDateSafe(resume.date),
                lastName: resume.lastName ?? "",
                firstName: resume.firstName ?? "",
            });
            return;
        }

        const sectionKey = getResumeKey(activeSection);
        if (!sectionKey || !activeEntryId) return;

        const list = resume[sectionKey];
        const activeEntry = list.find((item) => item.id === activeEntryId);
        if (!activeEntry) return;

        const isNew = isTempId(activeEntryId);

        executeSaveMutation(activeEntry, activeEntryId, isNew);
    };

    const executeSaveMutation = (activeEntry: any, entryId: string, isNew: boolean) => {
        switch (activeSection) {
            case "career":
                if (isNew) {
                    createCareerMutation.mutate({
                        tempId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                } else {
                    updateCareerMutation.mutate({
                        careerId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                }
                break;
            case "project":
                if (isNew) {
                    createProjectMutation.mutate({
                        tempId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                } else {
                    updateProjectMutation.mutate({
                        projectId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                }
                break;
            case "certification":
                if (isNew) {
                    createCertificationMutation.mutate({
                        tempId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                } else {
                    updateCertificationMutation.mutate({
                        certificationId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                }
                break;
            case "portfolio":
                if (isNew) {
                    createPortfolioMutation.mutate({
                        tempId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                } else {
                    updatePortfolioMutation.mutate({
                        portfolioId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                }
                break;
            case "snsPlatform":
                if (isNew) {
                    createSnsPlatformMutation.mutate({
                        tempId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                } else {
                    updateSnsPlatformMutation.mutate({
                        snsPlatformId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                }
                break;
            case "selfPromotion":
                if (isNew) {
                    createSelfPromotionMutation.mutate({
                        tempId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                } else {
                    updateSelfPromotionMutation.mutate({
                        selfPromotionId: entryId,
                        payload: buildPayloadForEntry(activeSection, activeEntry),
                    });
                }
                break;
        }
    };

    const isSaving =
        updateBasicMutation.isPending ||
        createCareerMutation.isPending ||
        updateCareerMutation.isPending ||
        deleteCareerMutation.isPending ||
        createProjectMutation.isPending ||
        updateProjectMutation.isPending ||
        deleteProjectMutation.isPending ||
        createCertificationMutation.isPending ||
        updateCertificationMutation.isPending ||
        deleteCertificationMutation.isPending ||
        createPortfolioMutation.isPending ||
        updatePortfolioMutation.isPending ||
        deletePortfolioMutation.isPending ||
        createSnsPlatformMutation.isPending ||
        updateSnsPlatformMutation.isPending ||
        deleteSnsPlatformMutation.isPending ||
        createSelfPromotionMutation.isPending ||
        updateSelfPromotionMutation.isPending ||
        deleteSelfPromotionMutation.isPending;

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

            <Grid container spacing={3} sx={{ mt: 2, mb: `${bottomMenuHeight}px` }}>
                {currentSection.type === "list" && (
                    <Grid size={{ xs: 12, md: 4 }}>
                        <EntryList onResumeNotFound={() => setIsResumeNotFound(true)} />
                    </Grid>
                )}
                <Grid size={{ xs: 12, md: currentSection.type === "list" ? 8 : 12 }}>
                    <Box
                        sx={{
                            bgcolor: "background.paper",
                            borderRadius: 2,
                            boxShadow: 1,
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
