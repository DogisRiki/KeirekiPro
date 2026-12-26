import DeleteIcon from "@mui/icons-material/Delete";
import FileDownloadIcon from "@mui/icons-material/FileDownload";
import KeyboardArrowDownIcon from "@mui/icons-material/KeyboardArrowDown";
import KeyboardArrowUpIcon from "@mui/icons-material/KeyboardArrowUp";
import VisibilityIcon from "@mui/icons-material/Visibility";
import {
    alpha,
    Box,
    ButtonBase,
    IconButton,
    Menu,
    MenuItem,
    Paper,
    Tooltip,
    useMediaQuery,
    useTheme,
} from "@mui/material";
import type { MouseEvent, Ref } from "react";
import { useCallback, useState } from "react";
import { useNavigate } from "react-router";

import { Button, Dialog } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    getEditScreenColors,
    getSaveStatus,
    SaveStatusLabel,
    useDeleteResume,
    useExportResume,
    useResumeStore,
} from "@/features/resume";
import type { ErrorResponse, PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";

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
    onSaveNow: () => void;
    /** 読み込みが終わるまでと、読み込めなかったときは無い */
    pdfSettings?: PdfSettings;
    /** 書類を横に表示しているときは渡さない */
    onPreviewOpen?: () => void;
    ref?: Ref<HTMLDivElement>;
}

export const BottomMenu = ({ onSaveNow, pdfSettings, onPreviewOpen, ref }: BottomMenuProps) => {
    const theme = useTheme();
    const colors = getEditScreenColors(theme);
    const isDark = theme.palette.mode === "dark";
    const isNarrow = useMediaQuery(theme.breakpoints.down("md"));
    const navigate = useNavigate();

    const resume = useResumeStore((state) => state.resume);
    const isSaving = useResumeStore((state) => getSaveStatus(state).kind === "saving");
    const deleteMutation = useDeleteResume();
    const handleExportResumeNotFound = useCallback(
        (errorResponse?: ErrorResponse) => navigate(paths.resume.list, { state: { errorResponse } }),
        [navigate],
    );
    const exportMutation = useExportResume({ onResumeNotFound: handleExportResumeNotFound });

    const [anchorEl, setAnchorEl] = useState<null | HTMLElement>(null);
    const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);
    const [isCollapsed, setIsCollapsed] = useState(false);

    const handleExportButtonClick = (event: MouseEvent<HTMLElement>) => {
        // エクスポートするのは保存済みの内容なので、保存を待っている入力があると、その入力がファイルに入らない
        onSaveNow();
        setAnchorEl(event.currentTarget);
    };

    const handleExportButtonClose = () => {
        setAnchorEl(null);
    };

    const handleExportPdf = () => {
        handleExportButtonClose();
        if (resume) {
            exportMutation.mutate({ resumeId: resume.id, format: "pdf", pdfSettings });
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

    const handleToggleCollapse = () => {
        setIsCollapsed(!isCollapsed);
    };

    const isExportDisabled = exportMutation.isPending;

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
                    px: "8px",
                    pt: "17px",
                    pb: "7px",
                    borderBottom: `1px solid ${colors.line}`,
                }}
            >
                <SaveStatusLabel layout="inline" onRetry={onSaveNow} />
            </Box>
            <Box sx={{ display: "grid", gridTemplateColumns: `repeat(${onPreviewOpen ? 3 : 2}, 1fr)`, py: "8px" }}>
                <ButtonBase
                    aria-label="職務経歴書を削除"
                    onClick={handleDeleteClick}
                    disabled={deleteMutation.isPending}
                    sx={{ ...mobileItemSx, color: colors.error }}
                >
                    <DeleteIcon />
                    削除
                </ButtonBase>
                {onPreviewOpen && (
                    <ButtonBase onClick={onPreviewOpen} sx={{ ...mobileItemSx, color: "primary.main" }}>
                        <VisibilityIcon />
                        プレビュー
                    </ButtonBase>
                )}
                <ButtonBase
                    onClick={handleExportButtonClick}
                    disabled={isExportDisabled}
                    sx={{ ...mobileItemSx, color: "primary.main" }}
                >
                    <FileDownloadIcon />
                    エクスポート
                </ButtonBase>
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
                    <SaveStatusLabel layout="stacked" onRetry={onSaveNow} />
                </Box>
                {onPreviewOpen && (
                    <Button
                        startIcon={<VisibilityIcon />}
                        size="medium"
                        onClick={onPreviewOpen}
                        sx={{
                            bgcolor: "background.paper",
                            color: "primary.main",
                            border: `1px solid ${alpha(theme.palette.primary.main, 0.5)}`,
                            boxShadow: "none",
                            px: "15px",
                            py: "5px",
                            "&:hover": { bgcolor: isDark ? "grey.800" : "grey.100", boxShadow: "none" },
                        }}
                    >
                        プレビュー
                    </Button>
                )}
                <Button
                    startIcon={<FileDownloadIcon />}
                    size="medium"
                    onClick={handleExportButtonClick}
                    disabled={isExportDisabled}
                    sx={{ boxShadow: "none" }}
                >
                    エクスポート
                </Button>
            </Box>
        </>
    );

    const collapsedMenu = (
        <>
            <SaveStatusLabel layout="inline" onRetry={onSaveNow} />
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
                        disabled={isExportDisabled || isSaving}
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
        </>
    );
};
