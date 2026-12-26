import { Box } from "@mui/material";

import { stringListToBulletList } from "@/utils";

interface InputGuideProps {
    errors?: readonly string[];
    example?: string;
    count?: { value: string; max: number };
}

/** 入力項目の helperText に渡す。helperText は p 要素の中に描画されるので、span だけで組み立てる */
export const InputGuide = ({ errors, example, count }: InputGuideProps) => {
    const isOver = !!count && count.value.length > count.max;

    return (
        <Box component="span" sx={{ display: "flex", justifyContent: "space-between", gap: 2 }}>
            <Box component="span" sx={{ minWidth: 0, whiteSpace: "pre-line", overflowWrap: "anywhere" }}>
                {!!errors?.length && (
                    <Box component="span" sx={{ display: "block" }}>
                        {stringListToBulletList(errors)}
                    </Box>
                )}
                {example && (
                    <Box component="span" sx={{ display: "block", color: "text.secondary" }}>
                        {`（例）${example.includes("\n") ? "\n" : ""}${example}`}
                    </Box>
                )}
            </Box>
            {count && (
                <Box
                    component="span"
                    sx={{
                        flexShrink: 0,
                        fontVariantNumeric: "tabular-nums",
                        color: isOver ? "error.main" : "text.secondary",
                        fontWeight: isOver ? 700 : 400,
                    }}
                >
                    {`${count.value.length} / ${count.max}`}
                </Box>
            )}
        </Box>
    );
};
