import AddIcon from "@mui/icons-material/Add";
import { Box, Divider, List, Typography } from "@mui/material";
import { useMemo, useRef } from "react";
import { flushSync } from "react-dom";
import { useParams } from "react-router";

import { Button } from "@/components/ui";
import {
    addNewEntry,
    EmptyEntryGuide,
    EntryListItem,
    getResumeKey,
    isListSection,
    isTempId,
    sections,
    useDeleteCareer,
    useDeleteCertification,
    useDeletePortfolio,
    useDeleteProject,
    useDeleteSelfPromotion,
    useDeleteSnsPlatform,
    useResumeStore,
} from "@/features/resume";

const SCROLL_THRESHOLD = 5;

const MAX_SCROLL_HEIGHT = 400;

interface EntryListProps {
    onResumeNotFound?: () => void;
    onEntryOpened?: () => void;
}

export const EntryList = ({ onResumeNotFound, onEntryOpened }: EntryListProps) => {
    const { id: resumeId } = useParams<{ id: string }>();

    const scrollContainerRef = useRef<HTMLDivElement>(null);

    const activeSection = useResumeStore((state) => state.activeSection);
    const resume = useResumeStore((state) => state.resume);
    const setActiveEntryId = useResumeStore((state) => state.setActiveEntryId);
    const activeEntryId = useResumeStore((state) => state.activeEntryId);
    const removeEntry = useResumeStore((state) => state.removeEntry);

    const deleteCareerMutation = useDeleteCareer(resumeId ?? "", { onResumeNotFound });
    const deleteProjectMutation = useDeleteProject(resumeId ?? "", { onResumeNotFound });
    const deleteCertificationMutation = useDeleteCertification(resumeId ?? "", { onResumeNotFound });
    const deletePortfolioMutation = useDeletePortfolio(resumeId ?? "", { onResumeNotFound });
    const deleteSnsPlatformMutation = useDeleteSnsPlatform(resumeId ?? "", { onResumeNotFound });
    const deleteSelfPromotionMutation = useDeleteSelfPromotion(resumeId ?? "", { onResumeNotFound });

    const entries = useMemo(() => {
        if (!resume) return [];
        const key = getResumeKey(activeSection);
        return key ? (resume[key] ?? []) : [];
    }, [resume, activeSection]);

    const title = sections.find((section) => section.key === activeSection)?.label + "一覧";

    const needsScroll = entries.length > SCROLL_THRESHOLD;

    const scrollToTop = () => {
        if (scrollContainerRef.current) {
            scrollContainerRef.current.scrollTo({ top: 0, behavior: "smooth" });
        }
    };

    const handleNewClick = () => {
        // 一覧が1件増えた後の画面を描画し終えないと、入力画面までスクロールする位置がずれる
        flushSync(addNewEntry);
        scrollToTop();
        onEntryOpened?.();
    };

    const handleDuplicate = () => {
        scrollToTop();
        onEntryOpened?.();
    };

    /**
     * @param needsDbSync DBへの同期が必要かどうか（既存エントリーの場合true）
     */
    const handleDeleteEntry = (entryId: string, needsDbSync: boolean) => {
        if (!resume) return;

        const sectionKey = getResumeKey(activeSection);
        if (!sectionKey) return;

        if (activeEntryId === entryId) {
            setActiveEntryId(null);
        }

        if (!needsDbSync || isTempId(entryId)) {
            removeEntry(sectionKey, entryId);
            return;
        }

        executeDeleteMutation(entryId);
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

    return (
        <Box sx={{ bgcolor: "background.paper", borderRadius: 2, boxShadow: 1 }}>
            <Box
                sx={{
                    display: "flex",
                    justifyContent: "space-between",
                    alignItems: "center",
                    p: 2,
                }}
            >
                <Typography variant="h6">{title}</Typography>
                <Button size="small" startIcon={<AddIcon />} onClick={handleNewClick}>
                    新規追加
                </Button>
            </Box>
            <Divider />
            <Box sx={{ p: 2 }}>
                {entries.length > 0 ? (
                    <Box
                        ref={scrollContainerRef}
                        role="region"
                        aria-label={title}
                        sx={{
                            maxHeight: needsScroll ? MAX_SCROLL_HEIGHT : "none",
                            overflowY: needsScroll ? "auto" : "visible",
                        }}
                    >
                        <List sx={{ width: "100%" }}>
                            {entries.map((entry: { id: string }) => (
                                <EntryListItem
                                    key={entry.id}
                                    entry={entry}
                                    onDeleteEntry={handleDeleteEntry}
                                    onSelect={onEntryOpened}
                                    onDuplicate={handleDuplicate}
                                />
                            ))}
                        </List>
                    </Box>
                ) : (
                    isListSection(activeSection) && <EmptyEntryGuide section={activeSection} onAdd={handleNewClick} />
                )}
            </Box>
        </Box>
    );
};
