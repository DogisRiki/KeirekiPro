import DeleteIcon from "@mui/icons-material/Delete";
import EditIcon from "@mui/icons-material/Edit";
import ExpandMoreIcon from "@mui/icons-material/ExpandMore";
import FileDownloadIcon from "@mui/icons-material/FileDownload";
import MoreHorizIcon from "@mui/icons-material/MoreHoriz";
import { Box, IconButton, Menu, MenuItem } from "@mui/material";
import { useRef, useState } from "react";
import { useNavigate } from "react-router";

import { Dialog } from "@/components/ui";
import { paths } from "@/config/paths";
import { ResumePdfPreviewModal, useDeleteResume, useExportResume, useResumePdfPreview } from "@/features/resume";

interface ResumeCardMenuProps {
    resumeId: string;
    resumeName: string;
}

export const ResumeCardMenu = ({ resumeId, resumeName }: ResumeCardMenuProps) => {
    const navigate = useNavigate();

    const deleteMutation = useDeleteResume();

    const exportMutation = useExportResume();
    const pdfPreview = useResumePdfPreview();

    const [menuAnchorEl, setMenuAnchorEl] = useState<HTMLElement | null>(null);
    const [exportMenuAnchorEl, setExportMenuAnchorEl] = useState<HTMLElement | null>(null);
    const [openMenuId, setOpenMenuId] = useState<string | null>(null);
    const timeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null);
    const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);

    const handleEdit = (event: React.MouseEvent) => {
        event.stopPropagation();
        handleCardMenuClose();
        const editPath = paths.resume.edit.replace(":id", resumeId);
        navigate(editPath);
    };

    const handleDeleteClick = (event: React.MouseEvent) => {
        event.stopPropagation();
        handleCardMenuClose();
        setDeleteDialogOpen(true);
    };

    const handleDeleteDialogClose = (confirmed: boolean) => {
        setDeleteDialogOpen(false);
        if (confirmed) {
            deleteMutation.mutate(resumeId);
        }
    };

    const handleCardMenuClick = (event: React.MouseEvent<HTMLElement>, targetResumeId: string) => {
        event.stopPropagation();
        setMenuAnchorEl(event.currentTarget);
        setOpenMenuId(targetResumeId);
    };

    const handleCardMenuClose = () => {
        setMenuAnchorEl(null);
        setExportMenuAnchorEl(null);
        setOpenMenuId(null);
    };

    const handleExportMouseEnter = (event: React.MouseEvent<HTMLElement>) => {
        if (timeoutRef.current) {
            clearTimeout(timeoutRef.current);
        }
        setExportMenuAnchorEl(event.currentTarget);
    };

    const handleExportMouseLeave = () => {
        if (timeoutRef.current) {
            clearTimeout(timeoutRef.current);
        }
        timeoutRef.current = setTimeout(() => {
            setExportMenuAnchorEl(null);
        }, 100);
    };

    const handlePaperMouseEnter = () => {
        if (timeoutRef.current) {
            clearTimeout(timeoutRef.current);
        }
    };

    const handleExportPdf = (event: React.MouseEvent) => {
        event.stopPropagation();
        handleCardMenuClose();
        pdfPreview.openPreview(resumeId);
    };

    const handleExportMarkdown = (event: React.MouseEvent) => {
        event.stopPropagation();
        handleCardMenuClose();
        exportMutation.mutate({ resumeId, format: "markdown" });
    };

    const exportMenuList = [
        {
            label: "PDFでエクスポート",
            icon: <FileDownloadIcon sx={{ mr: 1 }} />,
            action: handleExportPdf,
        },
        {
            label: "Markdownでエクスポート",
            icon: <FileDownloadIcon sx={{ mr: 1 }} />,
            action: handleExportMarkdown,
        },
    ];

    return (
        <Box component="span" onClick={(event) => event.stopPropagation()}>
            <IconButton
                aria-label="職務経歴書メニューを開く"
                onClick={(event) => handleCardMenuClick(event, resumeId)}
                sx={{
                    position: "absolute",
                    top: 8,
                    right: 8,
                }}
            >
                <MoreHorizIcon />
            </IconButton>
            <Menu
                anchorEl={menuAnchorEl}
                open={openMenuId === resumeId}
                onClose={handleCardMenuClose}
                anchorOrigin={{
                    vertical: "bottom",
                    horizontal: "right",
                }}
                transformOrigin={{
                    vertical: "top",
                    horizontal: "right",
                }}
            >
                <MenuItem
                    onClick={handleEdit}
                    onMouseEnter={handleExportMouseLeave}
                    sx={{ color: "primary.main", display: "flex", alignItems: "center", gap: 1 }}
                >
                    <EditIcon sx={{ mr: 1 }} />
                    編集
                </MenuItem>
                <MenuItem
                    onClick={handleDeleteClick}
                    onMouseEnter={handleExportMouseLeave}
                    sx={{ color: "primary.main", display: "flex", alignItems: "center", gap: 1 }}
                >
                    <DeleteIcon sx={{ mr: 1 }} />
                    削除
                </MenuItem>
                <MenuItem
                    onMouseEnter={handleExportMouseEnter}
                    onMouseLeave={handleExportMouseLeave}
                    sx={{ color: "primary.main", display: "flex", alignItems: "center", gap: 1 }}
                >
                    <ExpandMoreIcon sx={{ mr: 1 }} />
                    エクスポート
                </MenuItem>
            </Menu>
            <Menu
                anchorEl={exportMenuAnchorEl}
                open={Boolean(exportMenuAnchorEl)}
                onClose={() => setExportMenuAnchorEl(null)}
                onMouseEnter={handlePaperMouseEnter}
                onMouseLeave={handleExportMouseLeave}
                anchorOrigin={{
                    vertical: "bottom",
                    horizontal: "left",
                }}
                transformOrigin={{
                    vertical: "top",
                    horizontal: "left",
                }}
                slotProps={{
                    paper: {
                        onMouseLeave: handleExportMouseLeave,
                        onMouseEnter: handlePaperMouseEnter,
                    },
                }}
            >
                {exportMenuList.map((menu, index) => (
                    <MenuItem
                        key={`export-${index}`}
                        onClick={menu.action}
                        disabled={exportMutation.isPending || pdfPreview.isPending}
                        sx={{ color: "primary.main", display: "flex", alignItems: "center", gap: 1 }}
                    >
                        {menu.icon}
                        {menu.label}
                    </MenuItem>
                ))}
            </Menu>
            {/* イベント伝播を止めるためBoxでラップ */}
            <Box onClick={(e) => e.stopPropagation()}>
                <Dialog
                    open={deleteDialogOpen}
                    variant="confirm"
                    title="削除確認"
                    description={`「${resumeName}」を削除しますか？この操作は取り消せません。`}
                    onClose={handleDeleteDialogClose}
                />
            </Box>
            <ResumePdfPreviewModal
                open={pdfPreview.open}
                previewUrl={pdfPreview.previewUrl}
                settings={pdfPreview.settings}
                onSettingsChange={pdfPreview.updateSettings}
                onRefresh={pdfPreview.refresh}
                onReset={pdfPreview.resetSettings}
                onExport={pdfPreview.exportPdf}
                onClose={pdfPreview.close}
            />
        </Box>
    );
};
