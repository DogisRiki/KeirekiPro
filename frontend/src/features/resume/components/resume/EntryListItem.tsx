import ContentCopyIcon from "@mui/icons-material/ContentCopy";
import DeleteIcon from "@mui/icons-material/Delete";
import FiberManualRecordIcon from "@mui/icons-material/FiberManualRecord";
import { IconButton, ListItem, ListItemButton, ListItemText, Tooltip } from "@mui/material";
import { useState } from "react";
import { flushSync } from "react-dom";

import { Dialog } from "@/components/ui";
import type { Project } from "@/features/resume";
import { createTempId, getEntryText, isTempId, useResumeStore } from "@/features/resume";

interface EntryListItemProps {
    entry: { id: string };
    onDeleteEntry: (entryId: string, needsConfirm: boolean) => void;
    onSelect?: () => void;
    onDuplicate?: () => void;
}

export const EntryListItem = ({ entry, onDeleteEntry, onSelect, onDuplicate }: EntryListItemProps) => {
    const { activeSection, activeEntryId, setActiveEntryId, resume, updateSection } = useResumeStore();
    const dirtyEntryIds = useResumeStore((state) => state.dirtyEntryIds);

    const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);

    const isUnsaved = dirtyEntryIds.has(entry.id);

    const isTemp = isTempId(entry.id);

    const isProjectSection = activeSection === "project";
    const entryLabel = getEntryText(activeSection, entry)?.primary || "エントリー";

    const handleDeleteClick = (event: React.MouseEvent<HTMLElement>) => {
        event.stopPropagation();

        if (isTemp) {
            // 作成中に一覧から消すと、作成が完了したときに一覧へ戻る
            if (useResumeStore.getState().savingEntryId === entry.id) return;
            onDeleteEntry(entry.id, false);
            return;
        }

        setDeleteDialogOpen(true);
    };

    const handleDeleteDialogClose = (confirmed: boolean) => {
        setDeleteDialogOpen(false);
        if (confirmed) {
            onDeleteEntry(entry.id, true);
        }
    };

    const handleDuplicateClick = (event: React.MouseEvent<HTMLElement>) => {
        event.stopPropagation();

        if (!resume || activeSection !== "project") return;

        const sourceProject = resume.projects.find((p) => p.id === entry.id);
        if (!sourceProject) return;

        const tempId = createTempId();

        const duplicatedProject: Project = {
            ...sourceProject,
            id: tempId,
            name: `${sourceProject.name}（コピー）`,
            process: { ...sourceProject.process },
            techStack: {
                frontend: { ...sourceProject.techStack.frontend },
                backend: { ...sourceProject.techStack.backend },
                mobile: { ...sourceProject.techStack.mobile },
                embedded: { ...sourceProject.techStack.embedded },
                infrastructure: { ...sourceProject.techStack.infrastructure },
                dataAi: { ...sourceProject.techStack.dataAi },
                tools: { ...sourceProject.techStack.tools },
            },
        };

        const updatedProjects = [duplicatedProject, ...resume.projects];
        flushSync(() => {
            updateSection("projects", updatedProjects);
            setActiveEntryId(tempId);
        });

        onDuplicate?.();
    };

    const handleSelect = () => {
        // 入力画面を描画し終えないと、呼び出し元がスクロールする位置が決まらない
        flushSync(() => setActiveEntryId(entry.id));
        onSelect?.();
    };

    return (
        <>
            <ListItem disablePadding sx={{ mb: 1 }}>
                <ListItemButton
                    selected={activeEntryId === entry.id}
                    onClick={handleSelect}
                    sx={{
                        display: "flex",
                        justifyContent: "space-between",
                        alignItems: "center",
                    }}
                >
                    {isUnsaved && (
                        <Tooltip title="未保存" placement="top">
                            <FiberManualRecordIcon
                                sx={{
                                    fontSize: 12,
                                    color: "warning.main",
                                    mr: 1,
                                    flexShrink: 0,
                                }}
                            />
                        </Tooltip>
                    )}
                    <ListItemText
                        primary={entryLabel}
                        secondary={getEntryText(activeSection, entry)?.secondary || ""}
                        slotProps={{
                            primary: {
                                sx: {
                                    fontWeight: activeEntryId === entry.id ? "bold" : "normal",
                                    whiteSpace: "nowrap",
                                    overflow: "hidden",
                                    textOverflow: "ellipsis",
                                },
                            },
                            secondary: {
                                sx: {
                                    whiteSpace: "nowrap",
                                    overflow: "hidden",
                                    textOverflow: "ellipsis",
                                },
                            },
                        }}
                    />
                    {isProjectSection && (
                        <Tooltip title="複製" placement="top">
                            <IconButton
                                aria-label={`${entryLabel}を複製`}
                                edge="end"
                                onClick={handleDuplicateClick}
                                sx={{ mr: 0.5 }}
                            >
                                <ContentCopyIcon />
                            </IconButton>
                        </Tooltip>
                    )}
                    <Tooltip title="削除" placement="top">
                        <IconButton aria-label={`${entryLabel}を削除`} edge="end" onClick={handleDeleteClick}>
                            <DeleteIcon />
                        </IconButton>
                    </Tooltip>
                </ListItemButton>
            </ListItem>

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
