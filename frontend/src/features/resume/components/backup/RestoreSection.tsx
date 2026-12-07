import CancelIcon from "@mui/icons-material/Cancel";
import CloudUploadIcon from "@mui/icons-material/CloudUpload";
import InsertDriveFileIcon from "@mui/icons-material/InsertDriveFile";
import RestoreIcon from "@mui/icons-material/Restore";
import { Box, IconButton, Tooltip, Typography } from "@mui/material";
import { useState } from "react";

import { Button } from "@/components/ui";
import { type FileDragState, FileDropZone } from "@/components/ui/FileDropZone";
import { useRestoreResume } from "@/features/resume";

/**
 * リストアセクション
 */
export const RestoreSection = () => {
    const [selectedFile, setSelectedFile] = useState<File | null>(null);
    const [fileError, setFileError] = useState<string | null>(null);
    const restoreMutation = useRestoreResume();

    /**
     * JSON のファイルを1つ受け付けたときのハンドラー
     */
    const handleFile = (file: File) => {
        setFileError(null);
        setSelectedFile(file);
    };

    /**
     * ファイルを受け付けなかったときのハンドラー
     */
    const handleReject = () => {
        setFileError("JSONファイルのみ選択可能です。");
        setSelectedFile(null);
    };

    /**
     * ファイル選択解除
     */
    const handleClearFile = (e: React.MouseEvent) => {
        e.stopPropagation();
        setSelectedFile(null);
        setFileError(null);
    };

    /**
     * リストアボタン押下時のハンドラー
     */
    const handleRestore = () => {
        if (selectedFile) {
            restoreMutation.mutate(selectedFile);
        }
    };

    /**
     * ドロップゾーンの枠線色を決定
     */
    const getBorderColor = ({ isDragActive, isDragReject }: FileDragState) => {
        if (isDragReject || fileError) return "error.main";
        if (isDragActive) return "primary.main";
        if (selectedFile) return "success.main";
        return "grey.400";
    };

    /**
     * ドロップゾーンの背景色を決定
     */
    const getBgColor = ({ isDragActive, isDragReject }: FileDragState) => {
        if (isDragReject || fileError) return "error.lighter";
        if (isDragActive) return "action.hover";
        if (selectedFile) return "success.lighter";
        return "background.paper";
    };

    return (
        <Box>
            <Typography variant="h6" gutterBottom sx={{ mb: 2 }}>
                リストア
            </Typography>
            <Box sx={{ display: "flex", flexDirection: "column", gap: 2 }}>
                <FileDropZone
                    accept={{ "application/json": [".json"] }}
                    onFile={handleFile}
                    onReject={handleReject}
                    sx={(dragState) => ({
                        border: "2px dashed",
                        borderColor: getBorderColor(dragState),
                        borderRadius: 2,
                        p: 3,
                        textAlign: "center",
                        cursor: "pointer",
                        bgcolor: getBgColor(dragState),
                        transition: "all 0.2s ease",
                        "&:hover": {
                            borderColor: selectedFile ? "success.main" : "primary.main",
                            bgcolor: selectedFile ? "success.lighter" : "action.hover",
                        },
                        minHeight: 120,
                        display: "flex",
                        flexDirection: "column",
                        justifyContent: "center",
                        alignItems: "center",
                    })}
                >
                    {({ isDragActive, isDragReject }) =>
                        selectedFile ? (
                            <Box sx={{ display: "flex", alignItems: "center", gap: 1, maxWidth: "100%" }}>
                                <InsertDriveFileIcon sx={{ fontSize: 32, color: "success.main", flexShrink: 0 }} />
                                <Tooltip title={selectedFile.name} placement="top">
                                    <Typography
                                        variant="body1"
                                        sx={{
                                            color: "text.primary",
                                            fontWeight: 500,
                                            overflow: "hidden",
                                            textOverflow: "ellipsis",
                                            whiteSpace: "nowrap",
                                            maxWidth: 300,
                                        }}
                                    >
                                        {selectedFile.name}
                                    </Typography>
                                </Tooltip>
                                <Tooltip title="選択解除" placement="top">
                                    <IconButton size="small" onClick={handleClearFile} sx={{ flexShrink: 0 }}>
                                        <CancelIcon sx={{ color: "text.secondary" }} />
                                    </IconButton>
                                </Tooltip>
                            </Box>
                        ) : (
                            <>
                                <CloudUploadIcon
                                    sx={{
                                        fontSize: 40,
                                        color: isDragReject ? "error.main" : "text.secondary",
                                        mb: 1,
                                    }}
                                />
                                <Typography variant="body2" color={isDragReject ? "error.main" : "text.secondary"}>
                                    {isDragReject
                                        ? "JSONファイルのみ選択可能です"
                                        : isDragActive
                                          ? "ファイルをドロップしてください"
                                          : "ファイルをドラッグ＆ドロップ または クリックして選択"}
                                </Typography>
                            </>
                        )
                    }
                </FileDropZone>
                {/* 選べなかった理由 */}
                {fileError && (
                    <Typography role="alert" variant="body2" color="error">
                        {fileError}
                    </Typography>
                )}
                <Button
                    startIcon={<RestoreIcon />}
                    onClick={handleRestore}
                    disabled={!selectedFile || restoreMutation.isPending}
                    sx={{ alignSelf: "flex-start" }}
                >
                    リストア
                </Button>
            </Box>
        </Box>
    );
};
