import { fireEvent, screen, waitFor, within } from "@testing-library/react";
import { useState } from "react";
import { vi } from "vitest";

import { DateTimePicker } from "@/components/ui";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

const Wrapper = ({ initial, onChange }: { initial: string | null; onChange: (value: string | null) => void }) => {
    const [value, setValue] = useState<string | null>(initial);
    return (
        <DateTimePicker
            label="配信日時"
            value={value}
            onChange={(next) => {
                onChange(next);
                setValue(next);
            }}
        />
    );
};

describe("DateTimePicker", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it("受け取った日時を日本時間の日付と時刻で分の単位まで出す", () => {
        // 2026-12-18 01:30 UTC は、日本時間の 2026-12-18 10:30 である
        renderWithProviders(<Wrapper initial="2026-12-18T01:30:00Z" onChange={vi.fn()} />);

        expect(screen.getByRole("group", { name: "配信日時" })).toHaveTextContent("2026/12/18 10:30");
    });

    it("日本時間の日付と時刻を分の単位で選び、ISO 8601 で返す", async () => {
        const onChange = vi.fn<(value: string | null) => void>();
        // 秒のある日時から選び直しても、秒は 0 にそろえる
        const { user } = renderWithProviders(<Wrapper initial="2026-12-18T01:30:27.500Z" onChange={onChange} />);

        await user.click(screen.getByRole("group", { name: "配信日時" }));
        await user.click(await screen.findByRole("gridcell", { name: "20" }));
        fireEvent.click(await screen.findByRole("option", { name: "15 hours" }));
        // 5分おきでなく、1分おきに選べる
        expect(screen.getAllByRole("option", { name: /minutes?$/ })).toHaveLength(60);
        fireEvent.click(await screen.findByRole("option", { name: "47 minutes" }));

        await waitFor(() => expect(onChange).toHaveBeenLastCalledWith("2026-12-20T15:47:00+09:00"));
        expect(screen.getByRole("group", { name: "配信日時" })).toHaveTextContent("2026/12/20 15:47");
    });

    it("選んでいない状態から選ぶときも、日本時間の日付と時刻で返す", async () => {
        // 日付の画面は今日の月から始まるので、今日を決める。タイマーは止めない
        vi.useFakeTimers({ toFake: ["Date"] });
        vi.setSystemTime(new Date("2026-12-17T03:00:00Z"));
        try {
            const onChange = vi.fn<(value: string | null) => void>();
            const { user } = renderWithProviders(<Wrapper initial={null} onChange={onChange} />);

            await user.click(screen.getByRole("group", { name: "配信日時" }));
            await user.click(await screen.findByRole("gridcell", { name: "20" }));
            fireEvent.click(await screen.findByRole("option", { name: "15 hours" }));
            fireEvent.click(await screen.findByRole("option", { name: "47 minutes" }));

            await waitFor(() => expect(onChange).toHaveBeenLastCalledWith("2026-12-20T15:47:00+09:00"));
        } finally {
            vi.useRealTimers();
        }
    });

    it("入力欄に文字を打っても貼り付けても値を変えない", async () => {
        const onChange = vi.fn<(value: string | null) => void>();
        const { user } = renderWithProviders(<Wrapper initial="2026-12-18T01:30:00Z" onChange={onChange} />);

        const field = screen.getByRole("group", { name: "配信日時" });
        const hours = within(field).getByRole("spinbutton", { name: "Hours" });
        hours.focus();
        await user.keyboard("{ArrowUp}15");
        fireEvent.paste(hours, { clipboardData: { getData: () => "2026/12/20 15:45" } });

        expect(onChange).not.toHaveBeenCalled();
        expect(field).toHaveTextContent("2026/12/18 10:30");
    });

    it("Enter で選ぶ画面を開く", async () => {
        const { user } = renderWithProviders(<Wrapper initial="2026-12-18T01:30:00Z" onChange={vi.fn()} />);

        within(screen.getByRole("group", { name: "配信日時" }))
            .getByRole("spinbutton", { name: "Year" })
            .focus();
        expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
        await user.keyboard("{Enter}");

        expect(await screen.findByRole("dialog")).toBeInTheDocument();
    });

    it("欄の名前が、欄を押す操作をさえぎらない", () => {
        // 値があるとラベルは上に動いた見た目になり、MUI の既定ではポインターを受け取る
        renderWithProviders(<Wrapper initial="2026-12-18T01:30:00Z" onChange={vi.fn()} />);

        expect(screen.getByText("配信日時", { selector: "label" })).toHaveStyle({ pointerEvents: "none" });
    });

    it("必須の印を欄の名前に付ける", () => {
        renderWithProviders(<DateTimePicker label="掲載終了日時" value={null} onChange={vi.fn()} required />);

        expect(screen.getByText("掲載終了日時", { selector: "label" })).toHaveTextContent("掲載終了日時 *");
    });

    it("使えないときは押しても開かず、誤りの見た目と欄の下の文を出す", async () => {
        const { user } = renderWithProviders(
            <DateTimePicker
                label="配信日時"
                value={null}
                onChange={vi.fn()}
                disabled
                error
                helperText="今より後の日時を選んでください"
            />,
        );

        await user.click(screen.getByRole("group", { name: "配信日時" }));

        expect(screen.queryByRole("dialog")).not.toBeInTheDocument();
        expect(screen.getByText("今より後の日時を選んでください")).toHaveClass("Mui-error");
    });
});
