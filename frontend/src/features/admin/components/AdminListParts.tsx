import { Box, Chip, Divider, Typography, useMediaQuery, useTheme } from "@mui/material";
import type { ReactNode } from "react";

/** 表が収まらない幅では、1件ずつ縦に並べる */
export const useIsNarrow = () => useMediaQuery(useTheme().breakpoints.down("md"));

export const PasskeyChip = ({ registered }: { registered: boolean }) => (
    <Chip size="small" label={registered ? "登録済み" : "未登録"} color={registered ? "success" : "default"} />
);

/** 長い文を1行に収め、マウスを重ねると全文を出す */
export const ClippedText = ({ children }: { children: string }) => (
    <Typography variant="body2" noWrap title={children}>
        {children}
    </Typography>
);

export const LabeledItem = ({ label, children }: { label: string; children: ReactNode }) => (
    <Box sx={{ display: "flex", alignItems: "center", gap: 1, mt: 0.5 }}>
        <Typography variant="caption" color="text.secondary" sx={{ flexShrink: 0 }}>
            {label}
        </Typography>
        {typeof children === "string" ? <Typography variant="body2">{children}</Typography> : children}
    </Box>
);

interface NarrowListProps<T> {
    label: string;
    items: T[];
    renderItem: (item: T) => ReactNode;
}

export const NarrowList = <T extends { id: string }>({ label, items, renderItem }: NarrowListProps<T>) => (
    <Box component="ul" aria-label={label} sx={{ listStyle: "none", m: 0, p: 0 }}>
        {items.map((item, index) => (
            <li key={item.id}>
                {index > 0 && <Divider />}
                <Box sx={{ p: 2 }}>{renderItem(item)}</Box>
            </li>
        ))}
    </Box>
);
