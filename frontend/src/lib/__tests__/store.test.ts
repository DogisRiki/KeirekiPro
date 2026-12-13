import { act, renderHook } from "@testing-library/react";

import type { SavedElsewhereHandler } from "@/lib/store";
import { createStore, persist } from "@/lib/store";

interface CounterState {
    count: number;
    label: string;
    increment: () => void;
}

/** 数を持つ状態の置き場を作る。increment は set と get の両方を使う */
const createCounterStore = () =>
    createStore<CounterState>((set, get) => ({
        count: 0,
        label: "start",
        increment: () => set({ count: get().count + 1 }),
    }));

/** 数の置き場を、count と label だけを保存する形で作る */
const createPersistedCounterStore = () =>
    persist("counter-storage", createCounterStore(), (state) => ({ count: state.count, label: state.label }));

describe("createStore", () => {
    it("React の外から getState と setState で読み書きでき、フックを使う画面が描き直される", () => {
        const useCounterStore = createCounterStore();
        const renderedCounts: number[] = [];
        const { result } = renderHook(() => {
            const count = useCounterStore((state) => state.count);
            renderedCounts.push(count);
            return { count, whole: useCounterStore() };
        });
        expect(result.current.count).toBe(0);
        expect(result.current.whole.label).toBe("start");

        // React の外から値で書き換える
        act(() => {
            useCounterStore.setState({ count: 5 });
        });
        expect(useCounterStore.getState().count).toBe(5);
        expect(result.current.count).toBe(5);
        // 渡さなかった欄は残る
        expect(useCounterStore.getState().label).toBe("start");

        // React の外から関数で書き換える
        act(() => {
            useCounterStore.setState((state) => ({ count: state.count * 2 }));
        });
        expect(result.current.count).toBe(10);

        // 状態の置き場の中の関数から書き換える
        act(() => {
            useCounterStore.getState().increment();
        });
        expect(result.current.count).toBe(11);
        expect(renderedCounts).toEqual([0, 5, 10, 11]);

        // replace を true にすると、渡した値だけの状態に置き換える
        act(() => {
            useCounterStore.setState({ count: 1, label: "replaced", increment: () => undefined }, true);
        });
        expect(result.current.whole).toEqual({ count: 1, label: "replaced", increment: expect.any(Function) });
    });

    it("subscribe で変わった値と前の値を受け取り、やめたあとは受け取らない", () => {
        const useCounterStore = createCounterStore();
        const listener = vi.fn();
        const unsubscribe = useCounterStore.subscribe(listener);

        useCounterStore.setState({ count: 3 });
        expect(listener).toHaveBeenCalledTimes(1);
        expect(listener.mock.calls[0][0].count).toBe(3);
        expect(listener.mock.calls[0][1].count).toBe(0);

        unsubscribe();
        useCounterStore.setState({ count: 4 });
        expect(listener).toHaveBeenCalledTimes(1);
    });
});

describe("persist", () => {
    beforeEach(() => {
        window.localStorage.clear();
    });

    afterEach(() => {
        vi.restoreAllMocks();
    });

    it("保存の名前と形", () => {
        const useCounterStore = createPersistedCounterStore();

        useCounterStore.getState().increment();

        expect(window.localStorage.length).toBe(1);
        expect(window.localStorage.key(0)).toBe("counter-storage");
        // pick で選んだ値だけを書き、関数は書かない
        expect(JSON.parse(window.localStorage.getItem("counter-storage") ?? "")).toEqual({
            state: { count: 1, label: "start" },
            version: 0,
        });

        // 外から状態を書き換えたときも書く
        useCounterStore.setState({ label: "changed" });
        expect(JSON.parse(window.localStorage.getItem("counter-storage") ?? "")).toEqual({
            state: { count: 1, label: "changed" },
            version: 0,
        });
    });

    it("保存した値を同期で読んで戻す", () => {
        window.localStorage.setItem("counter-storage", JSON.stringify({ state: { count: 7 }, version: 0 }));

        const useCounterStore = createPersistedCounterStore();

        // 作った直後に戻っているので、最初の描画から保存した値を使う
        expect(useCounterStore.getState().count).toBe(7);
        // 保存した値に無い欄は初めの値のまま
        expect(useCounterStore.getState().label).toBe("start");
        const renderedCounts: number[] = [];
        renderHook(() => {
            renderedCounts.push(useCounterStore((state) => state.count));
        });
        expect(renderedCounts[0]).toBe(7);
        // 戻したあとも状態の置き場の中の関数が動く
        act(() => {
            useCounterStore.getState().increment();
        });
        expect(useCounterStore.getState().count).toBe(8);
    });

    it.each([
        ["JSON として読めない値", "{"],
        ["version が違う値", JSON.stringify({ state: { count: 7 }, version: 1 })],
    ])("読めない値と version が違う値を無視する(%s)", (_, value) => {
        window.localStorage.setItem("counter-storage", value);

        const useCounterStore = createPersistedCounterStore();

        expect(useCounterStore.getState().count).toBe(0);
        expect(useCounterStore.getState().label).toBe("start");
    });

    it("ほかのタブが保存したときに、保存した値と今の状態を渡し、このタブの変更を保存せずに当てられる", () => {
        const onSavedElsewhere = vi.fn<SavedElsewhereHandler<CounterState>>((saved, _state, applyWithoutSaving) => {
            applyWithoutSaving({ count: saved ? 100 : -1 });
        });
        const useCounterStore = persist(
            "counter-storage",
            createCounterStore(),
            (state) => ({ count: state.count }),
            onSavedElsewhere,
        );
        const fromOtherTab = JSON.stringify({ state: { count: 9 }, version: 0 });
        window.localStorage.setItem("counter-storage", fromOtherTab);

        window.dispatchEvent(new StorageEvent("storage", { key: "another-storage" }));
        expect(onSavedElsewhere).not.toHaveBeenCalled();

        window.dispatchEvent(new StorageEvent("storage", { key: "counter-storage" }));
        expect(onSavedElsewhere).toHaveBeenCalledTimes(1);
        expect(onSavedElsewhere.mock.calls[0][0]).toEqual({ count: 9 });
        expect(onSavedElsewhere.mock.calls[0][1].count).toBe(0);
        expect(useCounterStore.getState().count).toBe(100);
        expect(window.localStorage.getItem("counter-storage")).toBe(fromOtherTab);

        // 保存した値がすべて消えたときは key が null で届く
        window.localStorage.clear();
        window.dispatchEvent(new StorageEvent("storage", { key: null }));
        expect(useCounterStore.getState().count).toBe(-1);
        expect(window.localStorage.getItem("counter-storage")).toBeNull();

        // そのあとのこのタブの変更は、これまでどおり保存する
        useCounterStore.getState().increment();
        expect(JSON.parse(window.localStorage.getItem("counter-storage") ?? "").state).toEqual({ count: 0 });
    });

    it("localStorage が使えなくても動く", () => {
        // localStorage を読もうとすると例外になるとき
        vi.spyOn(window, "localStorage", "get").mockImplementation(() => {
            throw new DOMException("The operation is insecure.", "SecurityError");
        });
        const useCounterStore = createPersistedCounterStore();
        expect(useCounterStore.getState().count).toBe(0);
        expect(() => useCounterStore.getState().increment()).not.toThrow();
        expect(useCounterStore.getState().count).toBe(1);
        vi.restoreAllMocks();
        expect(window.localStorage.getItem("counter-storage")).toBeNull();

        // 書くときに例外になるとき(容量を超えたときなど)も、状態は変わって動き続ける
        const setItem = vi.spyOn(window.localStorage, "setItem").mockImplementation(() => {
            throw new DOMException("The quota has been exceeded.", "QuotaExceededError");
        });
        expect(() => useCounterStore.getState().increment()).not.toThrow();
        expect(setItem).toHaveBeenCalled();
        expect(useCounterStore.getState().count).toBe(2);
    });
});
