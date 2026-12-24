import { Box, Divider, Typography } from "@mui/material";
import type { ReactNode } from "react";

export const LabeledItem = ({ label, children }: { label: string; children: ReactNode }) => (
    <Box sx={{ display: "flex", alignItems: "center", gap: 1, mt: 0.5 }}>
        <Typography variant="caption" color="text.secondary" sx={{ flexShrink: 0 }}>
            {label}
        </Typography>
        {typeof children === "string" ? (
            <Typography variant="body2" sx={{ minWidth: 0, overflowWrap: "anywhere" }}>
                {children}
            </Typography>
        ) : (
            children
        )}
    </Box>
);

interface NarrowListProps<T> {
    label: string;
    items: T[];
    renderItem: (item: T) => ReactNode;
    onItemClick?: (item: T) => void;
}

export const NarrowList = <T extends { id: string }>({ label, items, renderItem, onItemClick }: NarrowListProps<T>) => (
    <Box component="ul" aria-label={label} sx={{ listStyle: "none", m: 0, p: 0 }}>
        {items.map((item, index) => (
            <li key={item.id}>
                {index > 0 && <Divider />}
                <Box
                    onClick={onItemClick && (() => onItemClick(item))}
                    sx={[
                        { p: 2 },
                        onItemClick !== undefined && { cursor: "pointer", "&:hover": { bgcolor: "action.hover" } },
                    ]}
                >
                    {renderItem(item)}
                </Box>
            </li>
        ))}
    </Box>
);
