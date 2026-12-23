import { vi } from "vitest";

const mockProceed = vi.fn();
const mockReset = vi.fn();
let mockBlockerState = "unblocked";
type ShouldBlock = (args: { currentLocation: { pathname: string }; nextLocation: { pathname: string } }) => boolean;
let capturedShouldBlock: ShouldBlock | undefined;
vi.mock("react-router", () => ({
    useBlocker: (shouldBlock: ShouldBlock) => {
        capturedShouldBlock = shouldBlock;
        return {
            state: mockBlockerState,
            proceed: mockProceed,
            reset: mockReset,
        };
    },
}));

import { act, renderHook } from "@testing-library/react";

import { useNavigationBlocker } from "@/hooks";
import { useLeaveGuardStore, useUserAuthStore } from "@/stores";

describe("useNavigationBlocker", () => {
    beforeEach(() => {
        mockBlockerState = "unblocked";
        mockProceed.mockReset();
        mockReset.mockReset();
        useLeaveGuardStore.setState({ confirmLeave: null });
        useUserAuthStore.setState({ isAuthenticated: true });
    });

    it("初期状態でdialogProps.openがfalseであること", () => {
        const { result } = renderHook(() => useNavigationBlocker(false));

        expect(result.current.dialogProps.open).toBe(false);
    });

    it("blockerがblocked状態になるとdialogProps.openがtrueになること", () => {
        mockBlockerState = "blocked";

        const { result } = renderHook(() => useNavigationBlocker(false));

        expect(result.current.dialogProps.open).toBe(true);
    });

    it("onCloseでtrueを渡すとproceedが呼ばれること", () => {
        mockBlockerState = "blocked";

        const { result } = renderHook(() => useNavigationBlocker(false));

        act(() => {
            result.current.dialogProps.onClose(true);
        });

        expect(mockProceed).toHaveBeenCalled();
    });

    it("onCloseでfalseを渡すとresetが呼ばれること", () => {
        mockBlockerState = "blocked";

        const { result } = renderHook(() => useNavigationBlocker(false));

        act(() => {
            result.current.dialogProps.onClose(false);
        });

        expect(mockReset).toHaveBeenCalled();
    });

    it("保存していない変更があるときは、ほかの画面への移動を止め、ログアウトしたあとの移動は止めないこと", () => {
        renderHook(() => useNavigationBlocker(true));
        const move = { currentLocation: { pathname: "/resume/1" }, nextLocation: { pathname: "/login" } };

        expect(capturedShouldBlock?.(move)).toBe(true);

        useUserAuthStore.setState({ isAuthenticated: false });
        expect(capturedShouldBlock?.(move)).toBe(false);
    });

    it("保存していない変更があっても、パスが同じままの移動は止めないこと", () => {
        renderHook(() => useNavigationBlocker(true));

        expect(
            capturedShouldBlock?.({ currentLocation: { pathname: "/user" }, nextLocation: { pathname: "/user" } }),
        ).toBe(false);
    });

    it("保存していない変更が無いときは、ほかの画面への移動を止めないこと", () => {
        renderHook(() => useNavigationBlocker(false));

        expect(
            capturedShouldBlock?.({ currentLocation: { pathname: "/user" }, nextLocation: { pathname: "/login" } }),
        ).toBe(false);
    });

    it("保存していない変更があるときだけ、タブを閉じるのを止め、ログアウトの状態にした直後は止めないこと", () => {
        const isLeaveBlocked = () => !window.dispatchEvent(new Event("beforeunload", { cancelable: true }));
        const { rerender, unmount } = renderHook(({ isDirty }) => useNavigationBlocker(isDirty), {
            initialProps: { isDirty: false },
        });
        expect(isLeaveBlocked()).toBe(false);

        rerender({ isDirty: true });
        expect(isLeaveBlocked()).toBe(true);

        act(() => {
            useUserAuthStore.getState().setLogout();
            // 画面を描き直す前に、ログインの画面への移動が始まる
            expect(isLeaveBlocked()).toBe(false);
        });

        act(() => useUserAuthStore.setState({ isAuthenticated: true }));
        expect(isLeaveBlocked()).toBe(true);
        unmount();
        expect(isLeaveBlocked()).toBe(false);
    });

    it("保存していない変更が無いときは、ログアウトの前の確かめを出さないこと", () => {
        renderHook(() => useNavigationBlocker(false));

        expect(useLeaveGuardStore.getState().confirmLeave).toBeNull();
    });

    it("ログアウトの前の確かめで離れないほうを選ぶと、falseを返して確かめを閉じること", async () => {
        const { result, unmount } = renderHook(() => useNavigationBlocker(true));

        let answer: Promise<boolean> | undefined;
        act(() => {
            answer = useLeaveGuardStore.getState().confirmLeave?.();
        });
        expect(result.current.dialogProps.open).toBe(true);

        act(() => {
            result.current.dialogProps.onClose(false);
        });

        await expect(answer).resolves.toBe(false);
        expect(result.current.dialogProps.open).toBe(false);
        expect(mockReset).not.toHaveBeenCalled();

        unmount();
        expect(useLeaveGuardStore.getState().confirmLeave).toBeNull();
    });

    it("ログアウトの前の確かめで離れるほうを選ぶと、trueを返すこと", async () => {
        const { result } = renderHook(() => useNavigationBlocker(true));

        let answer: Promise<boolean> | undefined;
        act(() => {
            answer = useLeaveGuardStore.getState().confirmLeave?.();
        });
        act(() => {
            result.current.dialogProps.onClose(true);
        });

        await expect(answer).resolves.toBe(true);
        expect(mockProceed).not.toHaveBeenCalled();
    });
});
