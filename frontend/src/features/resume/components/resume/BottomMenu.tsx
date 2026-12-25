import DeleteIcon from "@mui/icons-material/Delete";
import FileDownloadIcon from "@mui/icons-material/FileDownload";
import KeyboardArrowDownIcon from "@mui/icons-material/KeyboardArrowDown";
import KeyboardArrowUpIcon from "@mui/icons-material/KeyboardArrowUp";
import SaveIcon from "@mui/icons-material/Save";
import {
    alpha,
    Box,
    ButtonBase,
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
    getEditScreenColors,
    ResumePdfPreviewModal,
    SaveStatusLabel,
    useDeleteResume,
    useExportResume,
    useResumePdfPreview,
    useResumeStore,
} from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

const mobileItemSx = {
    display: "flex",
    flexDirection: "column",
    alignItems: "center",
    gap: "3px",
    fontFamily: "inherit",
    fontSize: 11,
    lineHeight: "16px",
    fontWeight: 500,
    "&.Mui-disabled": { color: "text.primary", opacity: 0.35 },
    "&.Mui-focusVisible": { outline: "2px solid", outlineOffset: -2 },
} as const;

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
    const colors = getEditScreenColors(theme);
    const isDark = theme.palette.mode === "dark";
    const isNarrow = useMediaQuery(theme.breakpoints.down("md"));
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

    const isExportDisabled = exportMutation.isPending || pdfPreview.isPending;
    const isSaveDisabled = isSaving || !canSave;

    const collapseButton = (
        <Tooltip title="メニューを折りたたむ">
            <IconButton
                onClick={handleToggleCollapse}
                size="small"
                sx={{
                    position: "absolute",
                    left: "50%",
                    top: isNarrow ? -16 : -20,
                    transform: "translateX(-50%)",
                    bgcolor: "background.paper",
                    boxShadow: 1,
                    ...(isNarrow && { width: 24, height: 24 }),
                    "&:hover": { bgcolor: isDark ? "grey.800" : "grey.100" },
                }}
            >
                <KeyboardArrowDownIcon fontSize={isNarrow ? "small" : "medium"} />
            </IconButton>
        </Tooltip>
    );

    const mobileMenu = (
        <>
            {collapseButton}
            <Box
                sx={{
                    display: "flex",
                    justifyContent: "center",
                    pt: "17px",
                    pb: "7px",
                    borderBottom: `1px solid ${colors.line}`,
                }}
            >
                <SaveStatusLabel layout="inline" />
            </Box>
            <Box sx={{ display: "grid", gridTemplateColumns: "repeat(4, 1fr)", py: "8px" }}>
                <ButtonBase
                    aria-label="職務経歴書を削除"
                    onClick={handleDeleteClick}
                    disabled={deleteMutation.isPending}
                    sx={{ ...mobileItemSx, color: colors.error }}
                >
                    <DeleteIcon />
                    削除
                </ButtonBase>
                <ButtonBase onClick={onSave} disabled={isSaveDisabled} sx={{ ...mobileItemSx, color: "primary.main" }}>
                    <SaveIcon />
                    保存
                </ButtonBase>
                <ButtonBase
                    onClick={handleExportButtonClick}
                    disabled={isExportDisabled}
                    sx={{ ...mobileItemSx, color: "primary.main" }}
                >
                    <FileDownloadIcon />
                    エクスポート
                </ButtonBase>
                <Box component="label" sx={{ ...mobileItemSx, cursor: "pointer" }}>
                    <Box component="span" sx={{ height: 24, display: "flex", alignItems: "center" }}>
                        <Switch
                            disableRipple
                            checked={autoSaveEnabled}
                            onChange={handleAutoSaveChange}
                            sx={{
                                width: 36,
                                height: 20,
                                p: 0,
                                "& .MuiSwitch-switchBase": {
                                    p: "2px",
                                    color: "common.white",
                                    "&.Mui-checked": { color: "common.white", transform: "translateX(16px)" },
                                    "&.Mui-checked + .MuiSwitch-track": { bgcolor: colors.success, opacity: 1 },
                                    "&.Mui-focusVisible + .MuiSwitch-track": {
                                        outline: "2px solid",
                                        outlineColor: theme.palette.primary.main,
                                        outlineOffset: "2px",
                                    },
                                },
                                "& .MuiSwitch-thumb": { width: 16, height: 16, boxShadow: "none" },
                                "& .MuiSwitch-track": { borderRadius: "10px", bgcolor: colors.muted, opacity: 1 },
                            }}
                        />
                    </Box>
                    <Box component="span" sx={{ color: autoSaveEnabled ? "text.primary" : colors.muted }}>
                        自動保存
                    </Box>
                </Box>
            </Box>
        </>
    );

    const desktopMenu = (
        <>
            {collapseButton}
            <Button
                startIcon={<DeleteIcon />}
                size="medium"
                onClick={handleDeleteClick}
                disabled={deleteMutation.isPending}
                sx={{
                    bgcolor: "background.paper",
                    color: colors.error,
                    border: `1px solid ${alpha(colors.error, 0.4)}`,
                    boxShadow: "none",
                    px: "15px",
                    py: "5px",
                    "&:hover": { bgcolor: isDark ? "grey.800" : "grey.100", boxShadow: "none" },
                }}
            >
                職務経歴書を削除
            </Button>

            <Box
                sx={{
                    display: "flex",
                    flexWrap: "wrap",
                    justifyContent: "flex-end",
                    columnGap: 2,
                    rowGap: 1,
                    marginLeft: "auto",
                    alignItems: "center",
                }}
            >
                <Box sx={{ mr: "12px", pr: "20px", borderRight: `1px solid ${colors.line}` }}>
                    <SaveStatusLabel layout="stacked" />
                </Box>
                <Button
                    color="info"
                    startIcon={<SaveIcon />}
                    size="medium"
                    onClick={onSave}
                    disabled={isSaveDisabled}
                    sx={{ boxShadow: "none" }}
                >
                    保存
                </Button>
                <Button
                    startIcon={<FileDownloadIcon />}
                    size="medium"
                    onClick={handleExportButtonClick}
                    disabled={isExportDisabled}
                    sx={{ boxShadow: "none" }}
                >
                    エクスポート
                </Button>
                <FormGroup>
                    <FormControlLabel
                        control={<Switch color="success" checked={autoSaveEnabled} onChange={handleAutoSaveChange} />}
                        label="自動保存"
                    />
                </FormGroup>
            </Box>
        </>
    );

    const collapsedMenu = (
        <>
            <SaveStatusLabel layout="inline" />
            <Tooltip title="メニューを展開">
                <IconButton onClick={handleToggleCollapse} size="small">
                    <KeyboardArrowUpIcon />
                </IconButton>
            </Tooltip>
        </>
    );

    const layoutSx = isCollapsed
        ? { display: "flex", alignItems: "center", justifyContent: "center", gap: "4px", p: 0.5 }
        : isNarrow
          ? {}
          : { display: "flex", flexWrap: "wrap", alignItems: "center", columnGap: 3, rowGap: 1, px: 3, py: 1.5 };

    return (
        <>
            <Paper
                ref={ref}
                elevation={0}
                sx={{
                    position: "fixed",
                    bottom: 0,
                    left: 0,
                    right: 0,
                    zIndex: 1200,
                    bgcolor: alpha(theme.palette.background.paper, 0.95),
                    backgroundImage: "none",
                    backdropFilter: "blur(12px)",
                    borderTop: `1px solid ${colors.line}`,
                    ...layoutSx,
                }}
            >
                {isCollapsed ? collapsedMenu : isNarrow ? mobileMenu : desktopMenu}
            </Paper>

            <Menu anchorEl={anchorEl} open={Boolean(anchorEl)} onClose={handleExportButtonClose}>
                {exportMenuItems.map((item, index) => (
                    <MenuItem
                        key={index}
                        onClick={item.action}
                        disabled={isExportDisabled}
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
        </>
    );
};
