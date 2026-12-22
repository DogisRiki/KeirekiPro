import dayjs from "dayjs";
import timezone from "dayjs/plugin/timezone";
import utc from "dayjs/plugin/utc";

dayjs.extend(utc);
dayjs.extend(timezone);

/** お知らせの日付を出す時間帯。利用者の端末の時間帯によらず、日本時間の日付で出す */
const TIME_ZONE = "Asia/Tokyo";

/**
 * @param sentAt 送り始めた日時(ISO 8601)
 */
export const formatNoticeDate = (sentAt: string): string => dayjs(sentAt).tz(TIME_ZONE).format("YYYY/MM/DD");
