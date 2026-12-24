import dayjs from "dayjs";

export const formatDate = (date: string): string => {
    if (!date) return "";
    return dayjs(date).format("YYYY/MM");
};

export const formatDateJa = (date: string): string => {
    if (!date) return "";
    return dayjs(date).format("YYYY年M月D日");
};
