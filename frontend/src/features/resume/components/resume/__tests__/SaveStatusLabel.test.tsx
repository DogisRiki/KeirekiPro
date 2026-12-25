import { act, screen } from "@testing-library/react";
import dayjs from "dayjs";

import { SaveStatusLabel, useResumeStore } from "@/features/resume";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../__tests__/resumeTestData";

const store = () => useResumeStore.getState();

describe("SaveStatusLabel", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        store().initializeResume(cloneResume());
    });

    it("保存の状態が変わるたびに、対応する文を表示すること", () => {
        renderWithProviders(<SaveStatusLabel layout="stacked" />);
        const status = screen.getByRole("status");
        expect(status).toHaveTextContent("保存済み");

        act(() => store().updateEntry("careers", "career-1", { companyName: "" }));
        expect(status).toHaveTextContent("必須項目が未入力のため未保存");

        act(() => store().updateEntry("careers", "career-1", { companyName: "変更後" }));
        expect(status).toHaveTextContent("未保存の変更があります");

        act(() => store().startSaving("career-1"));
        expect(status).toHaveTextContent("保存中...");

        act(() => {
            store().setSaveFailure("career-1", "connection");
            store().finishSaving();
        });
        expect(status).toHaveTextContent("保存できませんでした");

        act(() => store().removeDirtyEntryId("career-1"));
        expect(status).toHaveTextContent("保存済み");
    });

    it.each(["stacked", "inline"] as const)(
        "%s の並べ方で、最後に保存した時刻を、今日なら時刻だけ、別の日なら日付も付けて表示すること",
        (layout) => {
            const today = dayjs().startOf("day").add(9, "hour").add(5, "minute");
            const past = dayjs("2024-02-03T14:32:00");
            renderWithProviders(<SaveStatusLabel layout={layout} />);

            act(() => store().updateResumeFromServer({ updatedAt: today.toISOString() }));
            expect(screen.getByText("最終保存 09:05")).toBeInTheDocument();

            act(() => store().updateResumeFromServer({ updatedAt: past.toISOString() }));
            expect(screen.getByText("最終保存 2/3 14:32")).toBeInTheDocument();
        },
    );

    it("保存した時刻が不正なときは、時刻だけを表示しないこと", () => {
        store().updateResumeFromServer({ updatedAt: "" });

        renderWithProviders(<SaveStatusLabel layout="stacked" />);

        expect(screen.getByRole("status")).toHaveTextContent(/^保存済み$/);
    });

    it("職務経歴書を読み込んでいないときは、何も表示しないこと", () => {
        store().clearResume();

        renderWithProviders(<SaveStatusLabel layout="stacked" />);

        expect(screen.queryByRole("status")).not.toBeInTheDocument();
    });
});
