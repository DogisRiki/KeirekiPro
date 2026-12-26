import type { Theme } from "@mui/material";

/**
 * 編集画面の保存の状態とエクスポートに必要な項目の色。背景との明暗の差を確保するため、テーマの色と別に決めている
 */
export const getEditScreenColors = (theme: Theme) =>
    theme.palette.mode === "dark"
        ? {
              success: "#81c784",
              warning: "#ffb74d",
              error: "#ef9a9a",
              muted: "#A0A0A0",
              line: "rgba(255, 255, 255, 0.12)",
              track: "rgba(255, 255, 255, 0.14)",
          }
        : {
              success: "#2e7d32",
              warning: "#b45309",
              error: "#d32f2f",
              muted: "#66717c",
              line: "#e3e7eb",
              track: "#dfe4e9",
          };
