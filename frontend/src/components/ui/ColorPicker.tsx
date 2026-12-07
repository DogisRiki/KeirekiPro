import { Box } from "@mui/material";
import { type KeyboardEvent, type PointerEvent as ReactPointerEvent, useEffect, useRef, useState } from "react";

/** 色合い(0〜360)、濃さ(0〜100)、明るさ(0〜100) */
interface Hsv {
    h: number;
    s: number;
    v: number;
}

/** 欄の中の位置。左の端と上の端を 0、右の端と下の端を 1 とする */
interface Position {
    left: number;
    top: number;
}

/** 矢印のキーで、帯が動く色合いの幅 */
const HUE_STEP = 18;

/** 矢印のキーで、四角が動く濃さと明るさの幅 */
const SATURATION_STEP = 5;

/** 矢印のキーごとの動く向き。矢印のほかのキーは受け付けない */
const ARROW_KEYS = new Map<string, Position>([
    ["ArrowLeft", { left: -1, top: 0 }],
    ["ArrowRight", { left: 1, top: 0 }],
    ["ArrowUp", { left: 0, top: -1 }],
    ["ArrowDown", { left: 0, top: 1 }],
]);

const clamp = (value: number, min = 0, max = 1) => (value > max ? max : value < min ? min : value);

/** `#rgb` と `#rrggbb` を、`#` の無い小文字の6桁にそろえる */
const normalizeHex = (hex: string) => {
    const digits = hex.replace(/^#/, "").toLowerCase();
    return digits.length < 6 ? [...digits.slice(0, 3)].map((digit) => digit + digit).join("") : digits.slice(0, 6);
};

const sameHex = (first: string, second: string) => normalizeHex(first) === normalizeHex(second);

/** 色の値を、色合いと濃さと明るさに直す。丸めずに持ち、色の値に戻したときにずれないようにする */
const hexToHsv = (hex: string): Hsv => {
    const digits = normalizeHex(hex);
    const r = parseInt(digits.slice(0, 2), 16);
    const g = parseInt(digits.slice(2, 4), 16);
    const b = parseInt(digits.slice(4, 6), 16);
    const max = Math.max(r, g, b);
    const delta = max - Math.min(r, g, b);
    const sector =
        delta === 0 ? 0 : max === r ? (g - b) / delta : max === g ? 2 + (b - r) / delta : 4 + (r - g) / delta;
    return {
        h: 60 * (sector < 0 ? sector + 6 : sector),
        s: max ? (delta / max) * 100 : 0,
        v: (max / 255) * 100,
    };
};

/** 色合いと濃さと明るさを、`#` で始まる小文字の6桁の色の値に直す */
const hsvToHex = ({ h, s, v }: Hsv) => {
    const sector = (h / 360) * 6;
    const saturation = s / 100;
    const value = v / 100;
    const base = Math.floor(sector);
    const low = value * (1 - saturation);
    const falling = value * (1 - (sector - base) * saturation);
    const rising = value * (1 - (1 - sector + base) * saturation);
    const channels = [
        [value, rising, low],
        [falling, value, low],
        [low, value, rising],
        [low, falling, value],
        [rising, low, value],
        [value, low, falling],
    ][base % 6];
    return `#${channels
        .map((channel) =>
            Math.round(channel * 255)
                .toString(16)
                .padStart(2, "0"),
        )
        .join("")}`;
};

/** 色合いと濃さと明るさを、CSS の hsl() の文字列に直す */
const hsvToHslString = ({ h, s, v }: Hsv) => {
    const lightness = ((200 - s) * v) / 100;
    const saturation =
        lightness > 0 && lightness < 200 ? ((s * v) / 100 / (lightness <= 100 ? lightness : 200 - lightness)) * 100 : 0;
    return `hsl(${Math.round(h)}, ${Math.round(saturation)}%, ${Math.round(lightness / 2)}%)`;
};

interface ColorAreaProps {
    /** 読み上げの名前と値 */
    "aria-label": string;
    "aria-valuenow": number;
    "aria-valuetext"?: string;
    "aria-valuemin"?: number;
    "aria-valuemax"?: number;
    /** つまみの位置と色 */
    knob: Position & { color: string; zIndex: number };
    /** 押した位置となぞった位置を受け取る関数 */
    onMove: (position: Position) => void;
    /** 矢印のキーの向きを受け取る関数 */
    onKey: (direction: Position) => void;
}

/** 欄の中の、押した位置となぞった位置を求める。欄の外の位置は端に収める */
const positionIn = (element: HTMLElement, event: { clientX: number; clientY: number }): Position => {
    const rect = element.getBoundingClientRect();
    return {
        left: clamp((event.clientX - rect.left) / rect.width),
        top: clamp((event.clientY - rect.top) / rect.height),
    };
};

/**
 * 押した位置となぞった位置と、矢印のキーを受け取る欄。四角と帯で使う。
 * マウスと指とペンの操作を Pointer Events で受け、主のボタンだけを受け付ける。
 * なぞっている間は、欄の外の要素に届いた動きも追う
 */
const ColorArea = ({ knob, onMove, onKey, "aria-valuenow": valueNow, ...aria }: ColorAreaProps) => {
    const [focused, setFocused] = useState(false);
    // なぞるのをやめる関数。なぞっていないときは null
    const stopTracking = useRef<(() => void) | null>(null);

    useEffect(() => () => stopTracking.current?.(), []);

    const handlePointerDown = (event: ReactPointerEvent<HTMLDivElement>) => {
        if (event.button !== 0) return;
        // 文字を選ぶ動きを止める
        event.preventDefault();
        stopTracking.current?.();

        const element = event.currentTarget;
        const view = element.ownerDocument.defaultView ?? window;
        const { pointerId } = event;
        const handleMove = (moveEvent: PointerEvent) => {
            if (moveEvent.pointerId !== pointerId) return;
            // 窓の外で離して戻ったときは、ボタンが押されていないので追うのをやめる
            if (moveEvent.buttons > 0) {
                onMove(positionIn(element, moveEvent));
            } else {
                stop();
            }
        };
        const handleEnd = (endEvent: PointerEvent) => {
            if (endEvent.pointerId === pointerId) stop();
        };
        const stop = () => {
            view.removeEventListener("pointermove", handleMove);
            view.removeEventListener("pointerup", handleEnd);
            view.removeEventListener("pointercancel", handleEnd);
            stopTracking.current = null;
        };
        view.addEventListener("pointermove", handleMove);
        view.addEventListener("pointerup", handleEnd);
        view.addEventListener("pointercancel", handleEnd);
        stopTracking.current = stop;

        element.focus();
        onMove(positionIn(element, event));
    };

    const handleKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
        const direction = ARROW_KEYS.get(event.key);
        if (!direction) return;
        // 矢印のキーで画面が動かないようにする
        event.preventDefault();
        onKey(direction);
    };

    return (
        <Box
            role="slider"
            tabIndex={0}
            aria-valuenow={valueNow}
            {...aria}
            onPointerDown={handlePointerDown}
            onKeyDown={handleKeyDown}
            onFocus={() => setFocused(true)}
            onBlur={() => setFocused(false)}
            sx={{
                position: "absolute",
                inset: 0,
                borderRadius: "inherit",
                outline: "none",
                touchAction: "none",
            }}
        >
            <Box
                sx={{
                    position: "absolute",
                    zIndex: knob.zIndex,
                    boxSizing: "border-box",
                    width: 28,
                    height: 28,
                    backgroundColor: "#fff",
                    border: "2px solid #fff",
                    borderRadius: "50%",
                    boxShadow: "0 2px 4px rgba(0, 0, 0, 0.2)",
                }}
                // 位置と色は動かすたびに変わるので、見た目の決まりを作り直さずに直接書く
                style={{
                    top: `${knob.top * 100}%`,
                    left: `${knob.left * 100}%`,
                    // 欄に移ったときは、つまみを少し大きくする
                    transform: focused ? "translate(-50%, -50%) scale(1.1)" : "translate(-50%, -50%)",
                }}
            >
                <Box
                    sx={{ position: "absolute", inset: 0, pointerEvents: "none", borderRadius: "inherit" }}
                    style={{ backgroundColor: knob.color }}
                />
            </Box>
        </Box>
    );
};

export interface ColorPickerProps {
    /** 選んでいる色。`#rrggbb` の形 */
    color: string;
    /** 色が変わったときに、`#` で始まる小文字の6桁の色を受け取る関数 */
    onChange: (color: string) => void;
}

interface PickerState {
    /** 最後に受け取った color */
    prop: string;
    /** 最後に知らせたか、外から受け取った色 */
    color: string;
    /** 選んでいる色合いと濃さと明るさ */
    hsv: Hsv;
    /** 外から別の色を受け取った回数 */
    received: number;
}

/**
 * 色を選ぶ欄。色の濃さと明るさを選ぶ四角と、色合いを選ぶ帯で、色を選ばせる。
 * 選んだ色が変わったときだけ onChange を呼ぶ。知らせた色が color で戻ってきても、選んでいる色合いを保つ
 */
export const ColorPicker = ({ color, onChange }: ColorPickerProps) => {
    const [state, setState] = useState<PickerState>(() => ({ prop: color, color, hsv: hexToHsv(color), received: 0 }));

    let current = state;
    if (color !== state.prop) {
        // 外から別の色を受け取ったときは、その色を表し直す。知らせた色が戻ってきたときは、今の色合いを保つ
        current = sameHex(color, state.color)
            ? { ...state, prop: color }
            : { prop: color, color, hsv: hexToHsv(color), received: state.received + 1 };
        setState(current);
    }

    // 続けて届く動きを、画面を描き直す前に積み重ねるため、最新の値を持つ
    const latest = useRef({ color: current.color, hsv: current.hsv, received: current.received });
    const onChangeRef = useRef(onChange);
    useEffect(() => {
        onChangeRef.current = onChange;
        if (latest.current.received !== current.received) {
            latest.current = { color: current.color, hsv: current.hsv, received: current.received };
        }
    });

    const update = (params: Partial<Hsv>) => {
        const base = latest.current;
        const hsv = { ...base.hsv, ...params };
        const hex = hsvToHex(hsv);
        const changed = !sameHex(hex, base.color);
        const nextColor = changed ? hex : base.color;
        latest.current = { ...base, hsv, color: nextColor };
        setState((previous) => ({ ...previous, hsv, color: nextColor }));
        if (changed) onChangeRef.current(hex);
    };

    const { hsv } = current;

    return (
        <Box
            sx={{
                position: "relative",
                display: "flex",
                flexDirection: "column",
                width: "100%",
                height: 155,
                userSelect: "none",
                cursor: "default",
            }}
        >
            <Box
                // 色合いは動かすたびに変わるので、見た目の決まりを作り直さずに直接書く
                style={{ backgroundColor: hsvToHslString({ h: hsv.h, s: 100, v: 100 }) }}
                sx={{
                    position: "relative",
                    flexGrow: 1,
                    borderColor: "transparent",
                    borderBottom: "12px solid #000",
                    borderRadius: "8px 8px 0 0",
                    backgroundImage:
                        "linear-gradient(0deg, #000, transparent), linear-gradient(90deg, #fff, hsla(0, 0%, 100%, 0))",
                    boxShadow: "inset 0 0 0 1px rgba(0, 0, 0, 0.05)",
                }}
            >
                <ColorArea
                    aria-label="Color"
                    aria-valuetext={`Saturation ${Math.round(hsv.s)}%, Brightness ${Math.round(hsv.v)}%`}
                    aria-valuenow={Math.round(hsv.s)}
                    knob={{ left: hsv.s / 100, top: 1 - hsv.v / 100, color: hsvToHslString(hsv), zIndex: 3 }}
                    onMove={({ left, top }) => update({ s: left * 100, v: 100 - top * 100 })}
                    onKey={({ left, top }) =>
                        update({
                            s: clamp(latest.current.hsv.s + left * SATURATION_STEP, 0, 100),
                            v: clamp(latest.current.hsv.v - top * SATURATION_STEP, 0, 100),
                        })
                    }
                />
            </Box>
            <Box
                sx={{
                    position: "relative",
                    height: 24,
                    borderRadius: "0 0 8px 8px",
                    background: "linear-gradient(90deg, red 0, #ff0 17%, #0f0 33%, #0ff 50%, #00f 67%, #f0f 83%, red)",
                }}
            >
                <ColorArea
                    aria-label="Hue"
                    aria-valuenow={Math.round(hsv.h)}
                    aria-valuemin={0}
                    aria-valuemax={360}
                    knob={{
                        left: hsv.h / 360,
                        top: 0.5,
                        color: hsvToHslString({ h: hsv.h, s: 100, v: 100 }),
                        zIndex: 2,
                    }}
                    onMove={({ left }) => update({ h: 360 * left })}
                    onKey={({ left }) => update({ h: clamp(latest.current.hsv.h + left * HUE_STEP, 0, 360) })}
                />
            </Box>
        </Box>
    );
};
