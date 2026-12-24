import { useMediaQuery, useTheme } from "@mui/material";

/** 表が収まらない幅では、1件ずつ縦に並べる */
export const useIsNarrow = () => useMediaQuery(useTheme().breakpoints.down("md"));
