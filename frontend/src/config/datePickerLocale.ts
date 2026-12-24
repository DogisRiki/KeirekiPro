import type { PickersLocaleText } from "@mui/x-date-pickers";
import { jaJP } from "@mui/x-date-pickers/locales";

const TIME_VIEW_LABELS: Record<Parameters<PickersLocaleText["selectViewText"]>[0], string> = {
    hours: "時間",
    minutes: "分",
    seconds: "秒",
    meridiem: "午前・午後",
};

/**
 * 日付と日時を選ぶ部品の文言。
 * MUI X に付属する日本語のうち、意味の合わない訳だけを書き換える。
 * 付属の訳では、次へ進むボタンが「来」、前後の月へ動く矢印が「先月」「来月」、時の列の名前が「を選択 時間」になる
 */
export const datePickerLocaleText: Partial<PickersLocaleText> = {
    ...jaJP.components.MuiLocalizationProvider.defaultProps.localeText,
    nextStepButtonLabel: "次へ",
    previousMonth: "前の月",
    nextMonth: "次の月",
    selectViewText: (view) => `${TIME_VIEW_LABELS[view]}を選択`,
};
