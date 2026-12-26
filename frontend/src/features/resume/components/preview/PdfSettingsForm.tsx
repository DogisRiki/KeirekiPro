import ArrowDropDownIcon from "@mui/icons-material/ArrowDropDown";
import {
    Autocomplete,
    Box,
    Button,
    Checkbox,
    FormControl,
    FormControlLabel,
    IconButton,
    InputAdornment,
    InputLabel,
    MenuItem,
    Popover,
    Select,
    TextField,
} from "@mui/material";
import { useId, useRef, useState } from "react";

import { ColorPicker } from "@/components/ui";
import {
    DEFAULT_RESUME_PDF_SETTINGS,
    getTableHeaderHex,
    hexToRgb,
    PDF_FONT_SIZE_OPTIONS,
    rgbToHex,
} from "@/features/resume";
import type {
    FontSizes,
    PdfSettings,
    PdfSettingsFontFamily,
    PdfSettingsLayout,
} from "@/lib/api/generated/keirekiProAPI.schemas";

interface PdfSettingsFormProps {
    settings: PdfSettings;
    onChange: (settings: PdfSettings) => void;
}

const layoutLabels: Record<PdfSettingsLayout, string> = {
    standard: "標準（表形式）",
    simple: "シンプル（見出し形式）",
    compact: "コンパクト（省スペース）",
};

const fontFamilyLabels: Record<PdfSettingsFontFamily, string> = {
    NotoSansJP: "ゴシック系（Noto Sans JP）",
    NotoSerifJP: "明朝系（Noto Serif JP）",
};

const fontSizeFields: { key: keyof FontSizes; label: string }[] = [
    { key: "title", label: "タイトルの文字サイズ" },
    { key: "date", label: "日付の文字サイズ" },
    { key: "fullName", label: "氏名の文字サイズ" },
    { key: "sectionHeading", label: "見出しの文字サイズ" },
];

const HeaderColorField = ({ hex, onChange }: { hex: string; onChange: (hex: string) => void }) => {
    const fieldRef = useRef<HTMLDivElement>(null);
    const [isOpen, setIsOpen] = useState(false);
    const [input, setInput] = useState({ committedHex: hex, value: hex });
    const rgb = hexToRgb(hex);

    const updateHex = (value: string) => {
        const nextHex = value
            .replace(/[^0-9a-fA-F]/g, "")
            .slice(0, 6)
            .toLowerCase();
        const isComplete = nextHex.length === 6;
        setInput({ committedHex: isComplete ? nextHex : hex, value: nextHex });
        if (isComplete) onChange(nextHex);
    };

    const updateRgb = (key: keyof typeof rgb, value: string) => {
        const numeric = Number(value);
        if (!Number.isInteger(numeric) || numeric < 0 || numeric > 255) return;
        const next = { ...rgb, [key]: numeric };
        onChange(rgbToHex(next.r, next.g, next.b));
    };

    return (
        <>
            <TextField
                ref={fieldRef}
                label="表ヘッダー色"
                size="small"
                value={`#${hex}`}
                onClick={() => setIsOpen(true)}
                slotProps={{
                    htmlInput: { sx: { cursor: "pointer", px: 0.75 }, tabIndex: -1 },
                    input: {
                        readOnly: true,
                        sx: { cursor: "pointer", pl: 1.25, pr: 0.25 },
                        startAdornment: (
                            <Box
                                sx={{
                                    flex: "none",
                                    width: 16,
                                    height: 16,
                                    border: 1,
                                    borderColor: "divider",
                                    borderRadius: "3px",
                                    bgcolor: `#${hex}`,
                                }}
                            />
                        ),
                        endAdornment: (
                            <IconButton
                                size="small"
                                aria-label="表ヘッダー色を選択"
                                aria-haspopup="dialog"
                                sx={{ p: 0 }}
                            >
                                <ArrowDropDownIcon />
                            </IconButton>
                        ),
                    },
                }}
                sx={{ gridColumn: { xs: "1 / -1", sm: "auto" } }}
            />
            <Popover
                open={isOpen}
                anchorEl={() => fieldRef.current}
                onClose={() => setIsOpen(false)}
                anchorOrigin={{ vertical: "bottom", horizontal: "left" }}
                slotProps={{ paper: { role: "dialog", "aria-label": "表ヘッダー色", sx: { width: 300, p: 2 } } }}
            >
                <Box sx={{ px: 1.5, pt: 1, pb: 2.5 }}>
                    <ColorPicker color={`#${hex}`} onChange={updateHex} />
                </Box>
                <TextField
                    label="カラーコード"
                    size="small"
                    fullWidth
                    value={input.committedHex === hex ? input.value : hex}
                    onChange={(event) => updateHex(event.target.value)}
                    slotProps={{
                        input: {
                            startAdornment: (
                                <InputAdornment position="start" sx={{ opacity: 0.5 }}>
                                    #
                                </InputAdornment>
                            ),
                        },
                    }}
                />
                <Box sx={{ display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: 1, mt: 1.5 }}>
                    {(["r", "g", "b"] as const).map((key) => (
                        <TextField
                            key={key}
                            label={key.toUpperCase()}
                            size="small"
                            type="number"
                            value={rgb[key]}
                            onChange={(event) => updateRgb(key, event.target.value)}
                            slotProps={{ htmlInput: { min: 0, max: 255 } }}
                        />
                    ))}
                </Box>
            </Popover>
        </>
    );
};

export const PdfSettingsForm = ({ settings, onChange }: PdfSettingsFormProps) => {
    const id = useId();

    const update = (patch: Partial<PdfSettings>) => onChange({ ...settings, ...patch });

    const updateFontSize = (key: keyof FontSizes, value: string | number) => {
        const numeric = Number(value);
        if (value === "" || !Number.isFinite(numeric)) return;
        update({ fontSizes: { ...settings.fontSizes, [key]: numeric } });
    };

    return (
        <Box
            role="group"
            aria-label="PDFの設定"
            sx={{
                display: "grid",
                gridTemplateColumns: { xs: "repeat(2, 1fr)", sm: "repeat(4, 1fr)" },
                gap: "16px 12px",
                px: 2,
                pt: 2.25,
                pb: 1.5,
                // 横に4つ並べても、項目の名前と値が途中で切れないようにする
                "& .MuiInputBase-root, & .MuiInputLabel-root": { fontSize: 14 },
                "& .MuiInputLabel-shrink": { maxWidth: "calc(133% - 14px)" },
            }}
        >
            <FormControl size="small" sx={{ gridColumn: "span 2", minWidth: 0 }}>
                <InputLabel id={`${id}-layout`}>レイアウト</InputLabel>
                <Select
                    labelId={`${id}-layout`}
                    label="レイアウト"
                    value={settings.layout}
                    onChange={(event) => update({ layout: event.target.value })}
                >
                    {(Object.keys(layoutLabels) as PdfSettingsLayout[]).map((layout) => (
                        <MenuItem key={layout} value={layout}>
                            {layoutLabels[layout]}
                        </MenuItem>
                    ))}
                </Select>
            </FormControl>
            <FormControl size="small" sx={{ gridColumn: "span 2", minWidth: 0 }}>
                <InputLabel id={`${id}-font-family`}>フォント</InputLabel>
                <Select
                    labelId={`${id}-font-family`}
                    label="フォント"
                    value={settings.fontFamily}
                    onChange={(event) => update({ fontFamily: event.target.value })}
                >
                    {(Object.keys(fontFamilyLabels) as PdfSettingsFontFamily[]).map((fontFamily) => (
                        <MenuItem key={fontFamily} value={fontFamily}>
                            {fontFamilyLabels[fontFamily]}
                        </MenuItem>
                    ))}
                </Select>
            </FormControl>
            {fontSizeFields.map(({ key, label }) => (
                <Autocomplete
                    key={key}
                    disableClearable
                    freeSolo
                    clearOnBlur
                    forcePopupIcon
                    size="small"
                    options={PDF_FONT_SIZE_OPTIONS}
                    value={settings.fontSizes[key]}
                    getOptionLabel={String}
                    onChange={(_, value) => updateFontSize(key, value)}
                    renderInput={(params) => (
                        <TextField
                            {...params}
                            label={label}
                            onBlur={(event) => updateFontSize(key, event.target.value)}
                        />
                    )}
                />
            ))}
            <HeaderColorField
                hex={getTableHeaderHex(settings)}
                onChange={(hex) => update({ tableHeaderColor: { hex } })}
            />
            <FormControlLabel
                control={
                    <Checkbox
                        size="small"
                        checked={settings.companyPageBreak}
                        onChange={(event) => update({ companyPageBreak: event.target.checked })}
                    />
                }
                label="会社ごとに改ページする"
                slotProps={{ typography: { variant: "body2" } }}
                sx={{ gridColumn: { xs: "1 / -1", sm: "span 2" }, mr: 0 }}
            />
            <Button
                size="small"
                onClick={() => onChange(DEFAULT_RESUME_PDF_SETTINGS)}
                sx={{ gridColumn: { xs: "1 / -1", sm: "auto" }, justifySelf: "end", whiteSpace: "nowrap" }}
            >
                設定値リセット
            </Button>
        </Box>
    );
};
