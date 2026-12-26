import ContentCopyIcon from "@mui/icons-material/ContentCopy";
import DeleteIcon from "@mui/icons-material/Delete";
import EditIcon from "@mui/icons-material/Edit";
import FileDownloadIcon from "@mui/icons-material/FileDownload";
import MoreHorizIcon from "@mui/icons-material/MoreHoriz";
import {
    alpha,
    Box,
    ButtonBase,
    Divider,
    IconButton,
    ListItemIcon,
    Menu,
    MenuItem,
    Paper,
    useMediaQuery,
    useTheme,
} from "@mui/material";
import { Fragment, useState } from "react";
import { useNavigate } from "react-router";

import { Dialog } from "@/components/ui";
import { paths } from "@/config/paths";
import {
    DuplicateResumeDialog,
    ResumePdfPreviewModal,
    useDeleteResume,
    useExportResume,
    useResumePdfPreview,
} from "@/features/resume";

interface ResumeCardMenuProps {
    resumeId: string;
    resumeName: string;
}

export const ResumeCardMenu = ({ resumeId, resumeName }: ResumeCardMenuProps) => {
    const navigate = useNavigate();
    const theme = useTheme();

    // 暗いテーマの error.main は、浮いた面の上では背景との明るさの比が 4.5:1 に届かない
    const destructiveColor = theme.palette.mode === "dark" ? "#FFB4AB" : "error.main";

    // スマートフォンの幅では、操作の列が画面の端からはみ出す
    const showsActionBar = useMediaQuery(`(hover: hover) and (min-width: ${theme.breakpoints.values.sm}px)`, {
        noSsr: true,
    });

    const deleteMutation = useDeleteResume();

    const exportMutation = useExportResume();
    const pdfPreview = useResumePdfPreview();

    const [menuAnchorEl, setMenuAnchorEl] = useState<HTMLElement | null>(null);
    const [deleteDialogOpen, setDeleteDialogOpen] = useState(false);
    const [duplicateDialogOpen, setDuplicateDialogOpen] = useState(false);

    const handleDeleteDialogClose = (confirmed: boolean) => {
        setDeleteDialogOpen(false);
        if (confirmed) {
            deleteMutation.mutate(resumeId);
        }
    };

    const isExporting = exportMutation.isPending || pdfPreview.isPending;

    const actions = [
        {
            label: "編集",
            shortLabel: "編集",
            Icon: EditIcon,
            onSelect: () => navigate(paths.resume.edit.replace(":id", resumeId)),
        },
        {
            label: "複製",
            shortLabel: "複製",
            Icon: ContentCopyIcon,
            onSelect: () => setDuplicateDialogOpen(true),
        },
        {
            label: "PDFでエクスポート",
            shortLabel: "PDF",
            Icon: FileDownloadIcon,
            disabled: isExporting,
            onSelect: () => pdfPreview.openPreview(resumeId),
        },
        {
            label: "Markdownでエクスポート",
            shortLabel: "Markdown",
            Icon: FileDownloadIcon,
            disabled: isExporting,
            onSelect: () => exportMutation.mutate({ resumeId, format: "markdown" }),
        },
        {
            label: "削除",
            shortLabel: "削除",
            Icon: DeleteIcon,
            destructive: true,
            onSelect: () => setDeleteDialogOpen(true),
        },
    ];

    return (
        // カードを押したときの画面の移動を、メニューとダイアログの操作では起こさない
        <Box component="span" onClick={(event) => event.stopPropagation()}>
            {showsActionBar ? (
                <>
                    <Box
                        sx={{
                            display: "flex",
                            p: 0.75,
                            color: "text.secondary",
                            ".resume-card:is(:hover, :has(:focus-visible)) &": { visibility: "hidden" },
                        }}
                    >
                        <MoreHorizIcon />
                    </Box>
                    <Paper
                        role="group"
                        aria-label={`「${resumeName}」の操作`}
                        elevation={8}
                        sx={{
                            position: "absolute",
                            left: "50%",
                            bottom: -26,
                            // 1200px の幅で、端のカードの列が画面の外に出ない大きさにする
                            width: 256,
                            ml: "-128px",
                            display: "flex",
                            p: 0.5,
                            borderRadius: 2,
                            // キーボードで移れるように、visibility と display では隠さない
                            opacity: 0,
                            pointerEvents: "none",
                            transform: "translateY(14px)",
                            transition: "transform 0.2s ease-out, opacity 0.2s ease-out",
                            ".resume-card:is(:hover, :has(:focus-visible)) &": {
                                opacity: 1,
                                pointerEvents: "auto",
                                transform: "none",
                            },
                        }}
                    >
                        {actions.map(({ label, shortLabel, Icon, disabled, destructive, onSelect }) => (
                            <Fragment key={label}>
                                {destructive && <Divider orientation="vertical" flexItem sx={{ mx: "3px", my: 0.5 }} />}
                                <ButtonBase
                                    aria-label={label}
                                    disabled={disabled}
                                    onClick={onSelect}
                                    sx={{
                                        // 等しい幅にすると、「Markdown」の文字が列に収まらない
                                        flex: "1 1 auto",
                                        minWidth: 0,
                                        height: 52,
                                        flexDirection: "column",
                                        gap: "5px",
                                        borderRadius: 1.5,
                                        fontFamily: theme.typography.fontFamily,
                                        fontSize: 11,
                                        lineHeight: 1,
                                        color: destructive ? destructiveColor : "text.primary",
                                        "& svg": { fontSize: 20, color: destructive ? "inherit" : "text.secondary" },
                                        "&:hover, &:focus-visible": {
                                            bgcolor: alpha(theme.palette.primary.main, 0.12),
                                        },
                                        "&.Mui-disabled": { opacity: theme.palette.action.disabledOpacity },
                                    }}
                                >
                                    <Icon />
                                    {shortLabel}
                                </ButtonBase>
                            </Fragment>
                        ))}
                    </Paper>
                </>
            ) : (
                <>
                    <IconButton
                        aria-label="職務経歴書メニューを開く"
                        onClick={(event) => setMenuAnchorEl(event.currentTarget)}
                        sx={{ p: 0.75 }}
                    >
                        <MoreHorizIcon />
                    </IconButton>
                    <Menu
                        anchorEl={menuAnchorEl}
                        open={Boolean(menuAnchorEl)}
                        onClose={() => setMenuAnchorEl(null)}
                        anchorOrigin={{ vertical: "bottom", horizontal: "right" }}
                        transformOrigin={{ vertical: "top", horizontal: "right" }}
                        slotProps={{ paper: { sx: { minWidth: 236 } } }}
                    >
                        {actions.flatMap(({ label, Icon, disabled, destructive, onSelect }) => [
                            destructive && <Divider key="divider" />,
                            <MenuItem
                                key={label}
                                disabled={disabled}
                                onClick={() => {
                                    setMenuAnchorEl(null);
                                    onSelect();
                                }}
                                sx={{ minHeight: 48, color: destructive ? destructiveColor : "text.primary" }}
                            >
                                <ListItemIcon sx={{ color: destructive ? "inherit" : "text.secondary" }}>
                                    <Icon fontSize="small" />
                                </ListItemIcon>
                                {label}
                            </MenuItem>,
                        ])}
                    </Menu>
                </>
            )}
            <Dialog
                open={deleteDialogOpen}
                variant="confirm"
                title="削除確認"
                description={`「${resumeName}」を削除しますか？この操作は取り消せません。`}
                onClose={handleDeleteDialogClose}
            />
            {duplicateDialogOpen && (
                <DuplicateResumeDialog
                    resumeId={resumeId}
                    resumeName={resumeName}
                    onClose={() => setDuplicateDialogOpen(false)}
                />
            )}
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
