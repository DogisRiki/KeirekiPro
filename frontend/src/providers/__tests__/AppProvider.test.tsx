import { useTheme } from "@mui/material";
import { useQueryClient } from "@tanstack/react-query";
import { act, render, renderHook, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import dayjs from "dayjs";
import { vi } from "vitest";

import { DatePicker, DateTimePicker } from "@/components/ui";
import { AppProvider } from "@/providers/AppProvider";
import { useErrorMessageStore, useThemeStore, useUserAuthStore } from "@/stores";
import { resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const Probe = () => {
    const theme = useTheme();
    const queryClient = useQueryClient();
    return (
        <div>
            テーマ:{theme.palette.mode} / データ取得:{queryClient ? "あり" : "なし"}
        </div>
    );
};

const Broken = () => {
    throw new Error("描画に失敗");
};

describe("AppProvider", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it.each(["light", "dark"] as const)(
        "ログインしていないときは、設定(%s)にかかわらずライトテーマを使うこと",
        (mode) => {
            useThemeStore.setState({ mode });
            useUserAuthStore.setState({ user: null, isAuthenticated: false });

            render(
                <AppProvider>
                    <Probe />
                </AppProvider>,
            );

            expect(screen.getByText("テーマ:light / データ取得:あり")).toBeInTheDocument();
        },
    );

    it.each(["light", "dark"] as const)("ログイン中は、設定のテーマ(%s)を使うこと", (mode) => {
        useThemeStore.setState({ mode });
        useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });

        render(
            <AppProvider>
                <Probe />
            </AppProvider>,
        );

        expect(screen.getByText(`テーマ:${mode} / データ取得:あり`)).toBeInTheDocument();
    });

    it("ログインが終わると、取得したデータを消し、外したあとは何もしないこと", () => {
        useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });
        const { result, unmount } = renderHook(() => useQueryClient(), { wrapper: AppProvider });
        const queryClient = result.current;
        queryClient.setQueryData(["getResumeList"], ["前の利用者の経歴書"]);

        act(() => useUserAuthStore.getState().updateUserInfo({ username: "new-name" }));
        expect(queryClient.getQueryData(["getResumeList"])).toEqual(["前の利用者の経歴書"]);

        act(() => useUserAuthStore.getState().setLogout());
        expect(queryClient.getQueryCache().getAll()).toHaveLength(0);

        unmount();
        useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });
        queryClient.setQueryData(["getResumeList"], []);
        useUserAuthStore.getState().setLogout();
        expect(queryClient.getQueryCache().getAll()).toHaveLength(1);
    });

    it("日付の表示を日本語にすること", () => {
        expect(dayjs.locale()).toBe("ja");
    });

    it("エラーのメッセージがあるときは、画面にエラーを出すこと", () => {
        useErrorMessageStore.getState().setErrors({ message: "入力内容に誤りがあります", errors: {} });

        render(
            <AppProvider>
                <div>中身</div>
            </AppProvider>,
        );

        expect(screen.getByText("入力内容に誤りがあります")).toBeInTheDocument();
        expect(screen.getByText("中身")).toBeInTheDocument();
    });

    it("中身の描画に失敗したときは、エラーの画面を出すこと", () => {
        vi.spyOn(console, "error").mockImplementation(() => {});

        render(
            <AppProvider>
                <Broken />
            </AppProvider>,
        );

        expect(screen.getByRole("alert")).toHaveTextContent("Ooops, something went wrong :(");
    });
});

describe("AppProvider の Google Analytics", () => {
    afterEach(() => {
        vi.doUnmock("@/lib/analytics");
        vi.doUnmock("@/config/env");
        vi.resetModules();
    });

    it("計測IDがあるときは、そのIDで計測を初期化すること", async () => {
        vi.resetModules();
        const initialize = vi.fn();
        vi.doMock("@/lib/analytics", () => ({ initAnalytics: initialize }));

        await import("@/providers/AppProvider");

        expect(initialize).toHaveBeenCalledTimes(1);
        expect(initialize).toHaveBeenCalledWith("G-dummyId");
    });

    it("計測IDが無いときは、計測を初期化しないこと", async () => {
        vi.resetModules();
        const initialize = vi.fn();
        vi.doMock("@/lib/analytics", () => ({ initAnalytics: initialize }));
        vi.doMock("@/config/env", async (importOriginal) => {
            const original = await importOriginal<{ env: Record<string, string | undefined> }>();
            return { env: { ...original.env, GA_MEASUREMENT_ID: "" } };
        });

        await import("@/providers/AppProvider");

        expect(initialize).not.toHaveBeenCalled();
    });
});

describe("AppProvider の日付と日時を選ぶ部品", () => {
    /** MUI X は、マウスで指せる端末かどうかで、パソコン向けとスマホ向けの表示を切り替える */
    const mockDevice = (device: "desktop" | "mobile") => {
        const original = window.matchMedia.bind(window);
        vi.spyOn(window, "matchMedia").mockImplementation((query) =>
            query.includes("pointer")
                ? ({
                      matches: device === "desktop",
                      media: query,
                      addEventListener: () => {},
                      removeEventListener: () => {},
                  } as unknown as MediaQueryList)
                : original(query),
        );
    };

    const openDateTimePicker = async () => {
        const user = userEvent.setup();
        render(
            <AppProvider>
                <DateTimePicker label="配信日時" value="2026-12-25T10:30:00+09:00" onChange={vi.fn()} />
            </AppProvider>,
        );
        await user.click(screen.getByRole("group", { name: "配信日時" }));
        return { user, dialog: within(await screen.findByRole("dialog")) };
    };

    const openDatePicker = async (views?: ("year" | "month" | "day")[]) => {
        const user = userEvent.setup();
        render(
            <AppProvider>
                <DatePicker label="年月日" value={dayjs("2026-12-25")} onChange={vi.fn()} views={views} />
            </AppProvider>,
        );
        await user.click(screen.getByRole("group", { name: "年月日" }));
        return within(await screen.findByRole("dialog"));
    };

    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    afterEach(() => {
        vi.restoreAllMocks();
    });

    it("パソコンの日時を選ぶ画面を、日本語の文言と年、月の順で出すこと", async () => {
        mockDevice("desktop");
        const { dialog } = await openDateTimePicker();

        expect(dialog.getByRole("button", { name: "キャンセル" })).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "確定" })).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "前の月" })).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "次の月" })).toBeInTheDocument();
        expect(dialog.getByRole("listbox", { name: "時間を選択" })).toBeInTheDocument();
        expect(dialog.getByRole("listbox", { name: "分を選択" })).toBeInTheDocument();
        expect(dialog.getByText("2026/12")).toBeInTheDocument();
    });

    it("スマホの日時を選ぶ画面を、日本語の文言と年、月、日の順で出し、次へを押すと確定に変わること", async () => {
        mockDevice("mobile");
        const { user, dialog } = await openDateTimePicker();

        expect(dialog.getByText("日時を選択")).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "12月25日" })).toBeInTheDocument();
        expect(dialog.getByText("2026/12")).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "キャンセル" })).toBeInTheDocument();
        expect(dialog.queryByRole("button", { name: "確定" })).not.toBeInTheDocument();

        await user.click(dialog.getByRole("button", { name: "次へ" }));

        expect(await dialog.findByRole("button", { name: "確定" })).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "キャンセル" })).toBeInTheDocument();
        expect(dialog.queryByRole("button", { name: "次へ" })).not.toBeInTheDocument();
    });

    it.each([
        { name: "年月日を選ぶ部品", views: undefined, heading: "12月25日" },
        { name: "年月を選ぶ部品", views: ["year", "month"] as ("year" | "month")[], heading: "2026年12月" },
    ])("$name: スマホで選ぶ画面を、日本語の文言と並び順で出すこと", async ({ views, heading }) => {
        mockDevice("mobile");
        const dialog = await openDatePicker(views);

        expect(dialog.getByText("日付を選択")).toBeInTheDocument();
        expect(dialog.getByRole("heading", { name: heading })).toBeInTheDocument();
        expect(dialog.getByText("2026/12")).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "キャンセル" })).toBeInTheDocument();
        expect(dialog.getByRole("button", { name: "確定" })).toBeInTheDocument();
    });
});
