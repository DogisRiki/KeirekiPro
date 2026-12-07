import { act, renderHook } from "@testing-library/react";

import { useDebouncedCallback, useDebouncedValue } from "@/hooks";

describe("useDebouncedCallback", () => {
    beforeEach(() => {
        vi.useFakeTimers();
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    it("止まってから最新の中身で1回動く", () => {
        const first = vi.fn();
        const latest = vi.fn();
        const { result, rerender } = renderHook(({ callback }) => useDebouncedCallback(callback, 500), {
            initialProps: { callback: first },
        });
        const debounced = result.current;

        act(() => {
            result.current("1回目");
        });
        // 待つ間に描き直して、渡す関数を替える
        rerender({ callback: latest });
        // 描き直しても同じ関数を返す
        expect(result.current).toBe(debounced);
        act(() => {
            result.current("2回目");
        });

        act(() => {
            vi.advanceTimersByTime(499);
        });
        expect(latest).not.toHaveBeenCalled();
        act(() => {
            vi.advanceTimersByTime(1);
        });
        expect(first).not.toHaveBeenCalled();
        expect(latest).toHaveBeenCalledExactlyOnceWith("2回目");
    });

    it("待つ間に呼ばれると待ち直す", () => {
        const callback = vi.fn();
        const { result } = renderHook(() => useDebouncedCallback(callback, 500));

        act(() => {
            result.current();
            vi.advanceTimersByTime(400);
            result.current();
            vi.advanceTimersByTime(400);
        });
        // 最初の呼び出しから500ミリ秒を過ぎても、2回目の呼び出しから待ち直しているので動かない
        expect(callback).not.toHaveBeenCalled();

        act(() => {
            vi.advanceTimersByTime(100);
        });
        expect(callback).toHaveBeenCalledTimes(1);
    });

    it("画面が消えると動かない", () => {
        const callback = vi.fn();
        const { result, unmount } = renderHook(() => useDebouncedCallback(callback, 500));

        act(() => {
            result.current();
        });
        unmount();
        vi.advanceTimersByTime(500);

        expect(callback).not.toHaveBeenCalled();
    });

    it("取り消すと動かない", () => {
        const callback = vi.fn();
        const { result } = renderHook(() => useDebouncedCallback(callback, 500));

        act(() => {
            result.current();
            result.current.cancel();
            vi.advanceTimersByTime(500);
        });
        expect(callback).not.toHaveBeenCalled();

        // 取り消したあとに呼べば、また動く
        act(() => {
            result.current();
            vi.advanceTimersByTime(500);
        });
        expect(callback).toHaveBeenCalledTimes(1);
    });
});

describe("useDebouncedValue", () => {
    beforeEach(() => {
        vi.useFakeTimers();
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    it("値が止まってから待った時間が経つと、最新の値を返す", () => {
        const { result, rerender } = renderHook(({ value }) => useDebouncedValue(value, 500), {
            initialProps: { value: "" },
        });
        expect(result.current).toBe("");

        rerender({ value: "経" });
        act(() => {
            vi.advanceTimersByTime(300);
        });
        rerender({ value: "経歴" });
        act(() => {
            vi.advanceTimersByTime(499);
        });
        expect(result.current).toBe("");

        act(() => {
            vi.advanceTimersByTime(1);
        });
        expect(result.current).toBe("経歴");
    });
});
