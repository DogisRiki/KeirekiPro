import { act, renderHook } from "@testing-library/react";
import { vi } from "vitest";

import { useReauthenticationGate } from "@/features/user";

const MINUTE_MS = 60 * 1000;

describe("useReauthenticationGate", () => {
    beforeEach(() => {
        vi.useFakeTimers();
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    it("確認が済むまで操作を待たせ、済んだら動かすこと", () => {
        const action = vi.fn();
        const { result } = renderHook(() => useReauthenticationGate(false));

        act(() => result.current.run(action));
        expect(result.current.isAsking).toBe(true);
        expect(action).not.toHaveBeenCalled();

        act(() => result.current.complete());
        expect(result.current.isAsking).toBe(false);
        expect(action).toHaveBeenCalledTimes(1);
    });

    it("確認をやめたら、操作を動かさないこと", () => {
        const action = vi.fn();
        const { result } = renderHook(() => useReauthenticationGate(false));

        act(() => result.current.run(action));
        act(() => result.current.cancel());

        expect(result.current.isAsking).toBe(false);
        expect(action).not.toHaveBeenCalled();
    });

    it("確認が済んでいれば9分のあいだは確認し直さず、9分経ったら確認し直すこと", () => {
        const action = vi.fn();
        const { result } = renderHook(() => useReauthenticationGate(true));

        vi.advanceTimersByTime(9 * MINUTE_MS - 1);
        act(() => result.current.run(action));
        expect(action).toHaveBeenCalledTimes(1);
        expect(result.current.isAsking).toBe(false);

        vi.advanceTimersByTime(1);
        act(() => result.current.run(action));
        expect(action).toHaveBeenCalledTimes(1);
        expect(result.current.isAsking).toBe(true);
    });

    it("確認を使い切ったあとの操作では、確認し直すこと", () => {
        const action = vi.fn();
        const { result } = renderHook(() => useReauthenticationGate(true));

        act(() => result.current.reset());
        act(() => result.current.run(action));

        expect(result.current.isAsking).toBe(true);
        expect(action).not.toHaveBeenCalled();
    });
});
