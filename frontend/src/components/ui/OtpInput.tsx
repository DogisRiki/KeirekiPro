import { Box, TextField } from "@mui/material";
import { type ChangeEvent, type KeyboardEvent, useRef, useState } from "react";

/** 入力欄の読み上げの名前 */
const INPUT_LABEL = "verification input";

/** 枠を並べる行の幅。枠の幅は、行の幅から間隔を除いた幅を桁数で等しく分けた値になる */
const ROW_WIDTH = 300;

/** 枠の間隔。幅が 600px(MUI の sm)より狭いときと、600px 以上のときで変える */
const GAP = { xs: 8, sm: 16 };

/** 文字の間を動かすキー。押しても動かさず、文字を足す位置をいつも最後にする */
const CARET_KEYS = new Set(["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End"]);

export interface OtpInputProps {
    /** 入力した番号 */
    value: string;
    /** 番号が変わったときに、空白を除いた番号を受け取る関数 */
    onChange: (value: string) => void;
    /** 番号の桁数 */
    length?: number;
}

/**
 * 2段階認証の番号の入力欄。番号を1つの入力欄で受け、桁ごとの枠に1文字ずつ出す。
 * 枠は飾りで、入力欄のすぐあとに同じ親の下に並べ、押すと入力欄に移る。
 * 入力から空白を除き、桁数までの数字だけからなる入力のほかは丸ごと受け付けない
 */
export const OtpInput = ({ value, onChange, length = 6 }: OtpInputProps) => {
    const inputRef = useRef<HTMLInputElement>(null);
    const [focused, setFocused] = useState(false);
    const acceptable = new RegExp(`^[0-9]{0,${length}}$`);

    const handleChange = (event: ChangeEvent<HTMLInputElement>) => {
        const next = event.target.value.replace(/\s/g, "");
        if (!acceptable.test(next)) return;
        onChange(next);
    };

    const handleKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
        if (CARET_KEYS.has(event.key)) {
            event.preventDefault();
        }
    };

    // 押したときや選んだときも、文字を足す位置を最後に戻す
    const moveCaretToEnd = () => {
        const input = inputRef.current;
        if (!input) return;
        const end = input.value.length;
        if (input.selectionStart !== end || input.selectionEnd !== end) {
            input.setSelectionRange(end, end);
        }
    };

    // 入力の位置の枠。すべて埋まったときは最後の枠
    const currentIndex = Math.min(value.length, length - 1);

    const frames = Array.from({ length }, (_, index) => {
        const character = value.charAt(index);
        const selected = focused && index === currentIndex;
        return (
            <Box
                // 枠は桁の位置で決まり、並び替わらない
                key={index}
                aria-hidden="true"
                sx={(theme) => ({
                    // 枠線の太さが変わっても幅が変わらないよう、幅を決めて縮めない
                    flexShrink: 0,
                    width: {
                        xs: `calc((${ROW_WIDTH}px - ${GAP.xs * (length - 1)}px) / ${length})`,
                        sm: `calc((${ROW_WIDTH}px - ${GAP.sm * (length - 1)}px) / ${length})`,
                    },
                    height: "100%",
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "center",
                    boxSizing: "border-box",
                    border: selected ? 2 : 1,
                    borderColor: selected ? "primary.main" : "divider",
                    borderRadius: 1,
                    fontSize: { xs: "1.25rem", sm: "1.5rem" },
                    color: "text.primary",
                    // 入力が済んだ枠と入力の位置の枠は塗り、まだ入力していない枠は塗らない
                    backgroundColor: character || selected ? theme.palette.background.paper : "transparent",
                })}
            >
                {character}
            </Box>
        );
    });

    return (
        <TextField
            inputRef={inputRef}
            value={value}
            onChange={handleChange}
            onFocus={() => setFocused(true)}
            onBlur={() => setFocused(false)}
            onClick={() => inputRef.current?.focus()}
            variant="standard"
            slotProps={{
                // 枠は、入力欄のすぐあとに同じ親の下に並べる
                input: { disableUnderline: true, endAdornment: frames },
                htmlInput: {
                    "aria-label": INPUT_LABEL,
                    inputMode: "numeric",
                    autoComplete: "one-time-code",
                    spellCheck: false,
                    // iPhone の Safari は、文字の大きさが 16px より小さい入力欄に触れると画面を拡大する
                    style: { fontSize: "16px" },
                    onKeyDown: handleKeyDown,
                    onSelect: moveCaretToEnd,
                },
            }}
            sx={{
                "& .MuiInputBase-root": {
                    position: "relative",
                    display: "flex",
                    gap: { xs: `${GAP.xs}px`, sm: `${GAP.sm}px` },
                    width: ROW_WIDTH,
                    height: { xs: 48, sm: 56 },
                },
                // 本物の入力欄は枠の上に重ね、文字と入力の位置の線を透明にする
                "& input": {
                    position: "absolute",
                    inset: 0,
                    width: "100%",
                    height: "100%",
                    boxSizing: "border-box",
                    padding: 0,
                    color: "transparent",
                    caretColor: "transparent",
                    backgroundColor: "transparent",
                },
                "& input::selection": { backgroundColor: "transparent" },
            }}
        />
    );
};
