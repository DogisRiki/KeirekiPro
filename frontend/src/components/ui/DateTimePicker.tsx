import { DateTimePicker as MUIDateTimePicker } from "@mui/x-date-pickers";
import dayjs, { type Dayjs } from "dayjs";
import timezone from "dayjs/plugin/timezone";
import utc from "dayjs/plugin/utc";
import { useState, type KeyboardEvent } from "react";

dayjs.extend(utc);
dayjs.extend(timezone);

/** 日時を選ぶ時間帯。利用者の端末の時間帯によらず、日本時間で選ばせる */
const TIME_ZONE = "Asia/Tokyo";

type DateTimePickerProps = {
    /** 欄の名前 */
    label: string;
    /** 選んでいる日時(ISO 8601)。選んでいないときは null */
    value: string | null;
    /** 選んだ日時を、日本時間の時差を付けた ISO 8601 の文字列で渡す */
    onChange: (value: string | null) => void;
    /** 欄を誤りの見た目にする */
    error?: boolean;
    /** 欄の下に出す文 */
    helperText?: string;
    disabled?: boolean;
};

/**
 * 日本時間の日付と時刻を分の単位で選ぶ部品
 * - 時刻は1分おきに選ばせる。秒は選ばせず、0 秒にそろえる
 * - 欄の文字を直接書き換えさせず、欄のどこを押しても選ぶ画面を開く
 */
export const DateTimePicker = ({ label, value, onChange, error, helperText, disabled }: DateTimePickerProps) => {
    const [open, setOpen] = useState(false);
    // 端末の時間帯によらず、timezone の指定で日本時間に直して出す
    const selected = value ? dayjs(value) : null;

    const handleChange = (next: Dayjs | null) => {
        if (!next || !next.isValid()) {
            onChange(null);
            return;
        }
        onChange(next.tz(TIME_ZONE).second(0).millisecond(0).format());
    };

    const handleOpen = () => {
        if (!disabled) setOpen(true);
    };

    return (
        <MUIDateTimePicker
            label={label}
            value={selected}
            onChange={handleChange}
            timezone={TIME_ZONE}
            views={["year", "month", "day", "hours", "minutes"]}
            ampm={false}
            timeSteps={{ hours: 1, minutes: 1 }}
            format="YYYY/MM/DD HH:mm"
            disabled={disabled}
            open={open}
            onOpen={handleOpen}
            onClose={() => setOpen(false)}
            slotProps={{
                // 欄の文字を直接書き換えさせない。日時は選ぶ画面で選ばせる
                field: { readOnly: true },
                textField: {
                    error,
                    helperText,
                    onClick: handleOpen,
                    // キーボードでは、Enter と Space で選ぶ画面を開く
                    onKeyDown: (e: KeyboardEvent<HTMLDivElement>) => {
                        if (e.key !== "Enter" && e.key !== " ") return;
                        e.preventDefault();
                        handleOpen();
                    },
                },
            }}
        />
    );
};
