import { renderHook } from "@testing-library/react";

import { useThemeStore } from "@/stores";

/** localStorage の代わりに値を覚えておく場所 */
const saved = new Map<string, string>();

// localStorageのモック(書いた値を覚え、読むときに返す)
const readSaved = (key: string) => saved.get(key) ?? null;
const localStorageMock = {
    getItem: vi.fn(readSaved),
    setItem: vi.fn((key: string, value: string) => {
        saved.set(key, value);
    }),
    removeItem: vi.fn((key: string) => {
        saved.delete(key);
    }),
    clear: vi.fn(() => {
        saved.clear();
    }),
};

/** localStorage を読もうとしたときに投げる例外。null のときは使える */
let localStorageError: Error | null = null;

Object.defineProperty(window, "localStorage", {
    configurable: true,
    get: () => {
        if (localStorageError) throw localStorageError;
        return localStorageMock;
    },
});

/** ブラウザで画面を開き直したときと同じく、状態の置き場を読み込み直す */
const reopenThemeStore = async () => {
    vi.resetModules();
    return (await import("@/stores")).useThemeStore;
};

describe("useThemeStore", () => {
    beforeEach(() => {
        // テスト前にストアをリセット（lightモードに戻す）
        const currentMode = useThemeStore.getState().mode;
        if (currentMode === "dark") {
            useThemeStore.getState().toggleMode();
        }
        // localStorageのモックをリセット
        saved.clear();
        localStorageError = null;
        localStorageMock.getItem.mockImplementation(readSaved);
        vi.clearAllMocks();
    });

    it("初期状態でmodeがlightであること", () => {
        const { mode } = useThemeStore.getState();
        expect(mode).toBe("light");
    });

    it("toggleModeでlightからdarkに切り替わること", () => {
        // 初期状態を確認
        expect(useThemeStore.getState().mode).toBe("light");

        // toggleModeを実行
        useThemeStore.getState().toggleMode();

        // darkに切り替わっていること
        expect(useThemeStore.getState().mode).toBe("dark");
    });

    it("toggleModeでdarkからlightに切り替わること", () => {
        // darkモードにする
        useThemeStore.getState().toggleMode();
        expect(useThemeStore.getState().mode).toBe("dark");

        // toggleModeを実行
        useThemeStore.getState().toggleMode();

        // lightに切り替わっていること
        expect(useThemeStore.getState().mode).toBe("light");
    });

    it("toggleModeを複数回呼び出すと交互に切り替わること", () => {
        expect(useThemeStore.getState().mode).toBe("light");

        useThemeStore.getState().toggleMode();
        expect(useThemeStore.getState().mode).toBe("dark");

        useThemeStore.getState().toggleMode();
        expect(useThemeStore.getState().mode).toBe("light");

        useThemeStore.getState().toggleMode();
        expect(useThemeStore.getState().mode).toBe("dark");

        useThemeStore.getState().toggleMode();
        expect(useThemeStore.getState().mode).toBe("light");
    });

    describe("ブラウザへの保存", () => {
        afterEach(() => {
            vi.restoreAllMocks();
        });

        it("保存の名前と形が今と同じ", async () => {
            const useReopenedStore = await reopenThemeStore();
            useReopenedStore.getState().toggleMode();
            expect([...saved.keys()]).toEqual(["theme-storage"]);
            expect(JSON.parse(saved.get("theme-storage") ?? "")).toEqual({ state: { mode: "dark" }, version: 0 });

            // 外から状態を書き換えたときも書く
            useReopenedStore.setState({ mode: "light" });
            expect(JSON.parse(saved.get("theme-storage") ?? "")).toEqual({ state: { mode: "light" }, version: 0 });
        });

        it("保存した値を戻す", async () => {
            saved.set("theme-storage", JSON.stringify({ state: { mode: "dark" }, version: 0 }));

            const useReopenedStore = await reopenThemeStore();

            // 読み込んだときに戻っているので、最初の描画から保存した値を使う
            expect(useReopenedStore.getState().mode).toBe("dark");
            const renderedModes: string[] = [];
            renderHook(() => {
                renderedModes.push(useReopenedStore((state) => state.mode));
            });
            expect(renderedModes[0]).toBe("dark");
        });

        it.each([
            ["JSON として読めない値", "{"],
            ["version が違う値", JSON.stringify({ state: { mode: "dark" }, version: 1 })],
        ])("読めない値を無視する(%s)", async (_, value) => {
            vi.spyOn(console, "error").mockImplementation(() => undefined);
            saved.set("theme-storage", value);

            const useReopenedStore = await reopenThemeStore();

            expect(useReopenedStore.getState().mode).toBe("light");
        });

        it("localStorage が使えなくても動く", async () => {
            vi.spyOn(console, "warn").mockImplementation(() => undefined);
            localStorageError = new DOMException("The operation is insecure.", "SecurityError");

            const useReopenedStore = await reopenThemeStore();

            expect(useReopenedStore.getState().mode).toBe("light");
            expect(() => useReopenedStore.getState().toggleMode()).not.toThrow();
            expect(useReopenedStore.getState().mode).toBe("dark");
            expect(saved.size).toBe(0);
        });

        it("localStorage から読めなくても初めの値で動く", async () => {
            saved.set("theme-storage", JSON.stringify({ state: { mode: "dark" }, version: 0 }));
            localStorageMock.getItem.mockImplementation(() => {
                throw new DOMException("The operation is insecure.", "SecurityError");
            });

            const useReopenedStore = await reopenThemeStore();
            localStorageMock.getItem.mockImplementation(readSaved);

            expect(useReopenedStore.getState().mode).toBe("light");
            useReopenedStore.getState().toggleMode();
            expect(useReopenedStore.getState().mode).toBe("dark");
            // 書くことはできるので、変えた値を保存する(前から入っている dark と区別するため、light に戻して確かめる)
            useReopenedStore.getState().toggleMode();
            expect(JSON.parse(saved.get("theme-storage") ?? "")).toEqual({ state: { mode: "light" }, version: 0 });
        });
    });
});
