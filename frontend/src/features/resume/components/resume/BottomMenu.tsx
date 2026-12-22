import DeleteIcon from "@mui/icons-material/Delete";
import FileDownloadIcon from "@mui/icons-material/FileDownload";
import KeyboardArrowDownIcon from "@mui/icons-material/KeyboardArrowDown";
import KeyboardArrowUpIcon from "@mui/icons-material/KeyboardArrowUp";
import SaveIcon from "@mui/icons-material/Save";
import {
    alpha,
    Box,
    FormControlLabel,
    FormGroup,
    IconButton,
    Menu,
    MenuItem,
    Paper,
    Tooltip,
    useMediaQuery,
    useTheme,
} from "@mui/material";
import type { ChangeEvent, MouseEvent, Ref } from "react";
import { useCallback, useState } from "react";
import { useNavigate } from "react-router";

import { Button, Dialog, Switch } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    ResumePdfPreviewModal,
    useDeleteResume,
    useExportResume,
    useResumePdfPreview,
    useResumeStore,
} from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

interface BottomMenuProps {
    autoSaveEnabled: boolean;
    onAutoSaveToggle: (enabled: boolean) => void;
    onSave: () => void;
    isSaving: boolean;
    canSave: boolean;
    ref?: Ref<HTMLDivElement>;
}

export const BottomMenu = ({ autoSaveEnabled, onAutoSaveToggle, onSave, isSaving, canSave, ref }: BottomMenuProps) => {
    const theme = useTheme();
    const isXs = useMediaQuery(theme.breakpoints.down("sm"));
    const navigate = useNavigate();

    const resume = useResumeStore((state) => state.resume);
    const deleteMutation = useDeleteResume();
    const handleExportResumeNotFound = useCallback(
        (errorResponse?: ErrorResponse) => navigate(paths.resume.list, { state: { errorResponse } }),
        [navigate],
    );
    const exportMutation = useExportResume({ onResumeNotFound: handleExportResumeNotFound });
    const pdfPreview = useResumePdfPreview({ onResumeNotFound: handleExportResumeNotFound });

    const [anchorEl, setAnchorEl] = useState<null | HTMLElement>(null);
    const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);
    const [isCollapsed, setIsCollapsed] = useState(false);

    const handleExportButtonClick = (event: MouseEvent<HTMLElement>) => {
        setAnchorEl(event.currentTarget);
    };

    const handleExportButtonClose = () => {
        setAnchorEl(null);
    };

    const handleExportPdf = () => {
        handleExportButtonClose();
        if (resume) {
            pdfPreview.openPreview(resume.id);
        }
    };

    const handleExportMarkdown = () => {
        handleExportButtonClose();
        if (resume) {
            exportMutation.mutate({ resumeId: resume.id, format: "markdown" });
        }
    };

    const exportMenuItems = [
        {
            label: "PDFでエクスポート",
            icon: <FileDownloadIcon />,
            action: handleExportPdf,
        },
        {
            label: "Markdownでエクスポート",
            icon: <FileDownloadIcon />,
            action: handleExportMarkdown,
        },
    ];

    const handleDeleteClick = () => {
        setDeleteDialogOpen(true);
    };

    const handleDeleteDialogClose = (confirmed: boolean) => {
        setDeleteDialogOpen(false);
        if (confirmed && resume) {
            deleteMutation.mutate(resume.id, {
                onSuccess: () => {
                    navigate(paths.resume.list);
                },
            });
        }
    };

    const handleAutoSaveChange = (event: ChangeEvent<HTMLInputElement>) => {
        onAutoSaveToggle(event.target.checked);
    };

    const handleToggleCollapse = () => {
        setIsCollapsed(!isCollapsed);
    };

    const pdfPreviewModal = (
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
    );

    if (isCollapsed) {
        return (
            <>
                <Paper
                    ref={ref}
                    elevation={3}
                    sx={{
                        position: "fixed",
                        bottom: 0,
                        left: 0,
                        right: 0,
                        zIndex: 1200,
                        display: "flex",
                        alignItems: "center",
                        justifyContent: "center",
                        p: 0.5,
                        bgcolor: alpha(theme.palette.background.paper, 0.9),
                    }}
                >
                    <Tooltip title="メニューを展開">
                        <IconButton onClick={handleToggleCollapse} size="small">
                            <KeyboardArrowUpIcon />
                        </IconButton>
                    </Tooltip>
                </Paper>
                {pdfPreviewModal}
            </>
        );
    }

    if (isXs) {
        return (
            <>
                <Paper
                    ref={ref}
                    elevation={3}
                    sx={{
                        position: "fixed",
                        bottom: 0,
                        left: 0,
                        right: 0,
                        zIndex: 1200,
                        display: "flex",
                        alignItems: "center",
                        justifyContent: "space-around",
                        p: 1,
                        bgcolor: alpha(theme.palette.background.paper, 0.95),
                    }}
                >
                    <IconButton
                        onClick={handleToggleCollapse}
                        size="small"
                        sx={{
                            position: "absolute",
                            left: "50%",
                            top: -16,
                            transform: "translateX(-50%)",
                            bgcolor: "background.paper",
                            boxShadow: 1,
                            width: 24,
                            height: 24,
                            "&:hover": {
                                bgcolor: "grey.100",
                            },
                        }}
                    >
                        <KeyboardArrowDownIcon fontSize="small" />
                    </IconButton>

                    <Tooltip title="職務経歴書を削除">
                        <IconButton color="error" onClick={handleDeleteClick} disabled={deleteMutation.isPending}>
                            <DeleteIcon />
                        </IconButton>
                    </Tooltip>

                    <Tooltip title="保存">
                        <span>
                            <IconButton color="info" onClick={onSave} disabled={isSaving || !canSave}>
                                <SaveIcon />
                            </IconButton>
                        </span>
                    </Tooltip>

                    <Tooltip title="エクスポート">
                        <IconButton
                            color="primary"
                            onClick={handleExportButtonClick}
                            disabled={exportMutation.isPending || pdfPreview.isPending}
                        >
                            <FileDownloadIcon />
                        </IconButton>
                    </Tooltip>

                    <FormGroup>
                        <FormControlLabel
                            control={
                                <Switch
                                    color="success"
                                    checked={autoSaveEnabled}
                                    onChange={handleAutoSaveChange}
                                    size="small"
                                />
                            }
                            label="自動"
                            sx={{
                                m: 0,
                                "& .MuiFormControlLabel-label": {
                                    fontSize: "0.75rem",
                                },
                            }}
                        />
                    </FormGroup>
                </Paper>

                <Menu anchorEl={anchorEl} open={Boolean(anchorEl)} onClose={handleExportButtonClose}>
                    {exportMenuItems.map((item, index) => (
                        <MenuItem
                            key={index}
                            onClick={item.action}
                            disabled={exportMutation.isPending || pdfPreview.isPending}
                            sx={{
                                color: "primary.main",
                                display: "flex",
                                alignItems: "center",
                                gap: 1,
                            }}
                        >
                            {item.icon}
                            {item.label}
                        </MenuItem>
                    ))}
                </Menu>

                <Dialog
                    open={deleteDialogOpen}
                    variant="confirm"
                    title="削除確認"
                    description={`「${resume?.resumeName ?? ""}」を削除しますか？この操作は取り消せません。`}
                    onClose={handleDeleteDialogClose}
                />
                {pdfPreviewModal}
            </>
        );
    }

    return (
        <>
            <Paper
                ref={ref}
                elevation={3}
                sx={{
                    position: "fixed",
                    bottom: 0,
                    left: 0,
                    right: 0,
                    zIndex: 1200,
                    display: "flex",
                    alignItems: "center",
                    gap: 3,
                    p: 2,
                    bgcolor: alpha(theme.palette.background.paper, 0.5),
                }}
            >
                <Tooltip title="メニューを折りたたむ">
                    <IconButton
                        onClick={handleToggleCollapse}
                        size="small"
                        sx={{
                            position: "absolute",
                            left: "50%",
                            top: -20,
                            transform: "translateX(-50%)",
                            bgcolor: "background.paper",
                            boxShadow: 1,
                            "&:hover": {
                                bgcolor: "grey.100",
                            },
                        }}
                    >
                        <KeyboardArrowDownIcon />
                    </IconButton>
                </Tooltip>

                <Button
                    color="error"
                    startIcon={<DeleteIcon />}
                    size="medium"
                    onClick={handleDeleteClick}
                    disabled={deleteMutation.isPending}
                >
                    職務経歴書を削除
                </Button>

                <Box sx={{ display: "flex", gap: 2, marginLeft: "auto", alignItems: "center" }}>
                    <Button
                        color="info"
                        startIcon={<SaveIcon />}
                        size="medium"
                        onClick={onSave}
                        disabled={isSaving || !canSave}
                    >
                        保存
                    </Button>

                    <Button
                        startIcon={<FileDownloadIcon />}
                        size="medium"
                        onClick={handleExportButtonClick}
                        disabled={exportMutation.isPending || pdfPreview.isPending}
                    >
                        エクスポート
                    </Button>

                    <Menu anchorEl={anchorEl} open={Boolean(anchorEl)} onClose={handleExportButtonClose}>
                        {exportMenuItems.map((item, index) => (
                            <MenuItem
                                key={index}
                                onClick={item.action}
                                disabled={exportMutation.isPending || pdfPreview.isPending}
                                sx={{
                                    color: "primary.main",
                                    display: "flex",
                                    alignItems: "center",
                                    gap: 1,
                                }}
                            >
                                {item.icon}
                                {item.label}
                            </MenuItem>
                        ))}
                    </Menu>

                    <FormGroup>
                        <FormControlLabel
                            control={
                                <Switch color="success" checked={autoSaveEnabled} onChange={handleAutoSaveChange} />
                            }
                            label="自動保存"
                        />
                    </FormGroup>
                </Box>
            </Paper>

            <Dialog
                open={deleteDialogOpen}
                variant="confirm"
                title="削除確認"
                description={`「${resume?.resumeName ?? ""}」を削除しますか？この操作は取り消せません。`}
                onClose={handleDeleteDialogClose}
            />
            {pdfPreviewModal}
        </>
    );
};
