import dayjs from "dayjs";

export const formatDate = (date: string): string => {
    if (!date) return "";
    return dayjs(date).format("YYYY/MM");
};

export const formatDateWithDay = (date: string): string => {
    if (!date) return "";
    return dayjs(date).format("YYYY/MM/DD");
};

export const formatDateTimeJa = (date: string): string => {
    if (!date) return "";

    // 小数秒がミリ秒(3桁)を超える場合は切り捨て
    const normalized = date.replace(/(\.\d{3})\d+/, "$1");

    const d = dayjs(normalized);
    if (!d.isValid()) return "";

    // 半角スペースを入れ、時はゼロ埋めしない、分秒はゼロ埋め
    return d.format("YYYY年M月D日 H:mm:ss");
};
