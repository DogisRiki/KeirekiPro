import type * as ReactRouter from "react-router";
import { vi } from "vitest";

// モックをセット
vi.mock("@/lib/analytics", () => ({ trackPageView: vi.fn() }));

const mockLocation = vi.hoisted(() => ({ pathname: "/foo", search: "?bar=1", hash: "#baz" }));

vi.mock("react-router", async (importOriginal) => ({
    ...(await importOriginal<typeof ReactRouter>()),
    useLocation: () => mockLocation,
}));

import { render, renderHook } from "@testing-library/react";

import { env } from "@/config/env";
import { GoogleAnalytics, useGoogleAnalytics } from "@/hooks/useGoogleAnalytics";
import { trackPageView } from "@/lib/analytics";

describe("useGoogleAnalytics", () => {
    beforeEach(() => {
        // モック関数をクリアし、デフォルトのenvを復元
        vi.clearAllMocks();
        // 毎回計測IDを設定しておく
        env.GA_MEASUREMENT_ID = "G-TESTID";
        mockLocation.pathname = "/foo";
    });

    it("GA_MEASUREMENT_IDが設定されている場合、クエリ文字列とハッシュを除いたパスで画面の表示を送ること", () => {
        renderHook(() => useGoogleAnalytics());
        expect(trackPageView).toHaveBeenCalledTimes(1);
        expect(trackPageView).toHaveBeenCalledWith("/foo");
    });

    it("パスが変わったときに、変わったパスで画面の表示を送ること", () => {
        const { rerender } = renderHook(() => useGoogleAnalytics());
        mockLocation.pathname = "/password/reset/secret-token";
        rerender();
        expect(trackPageView).toHaveBeenCalledTimes(2);
        expect(trackPageView).toHaveBeenLastCalledWith("/password/reset/secret-token");
    });

    it("GA_MEASUREMENT_IDが空文字の場合、画面の表示を送らないこと", () => {
        env.GA_MEASUREMENT_ID = "";
        renderHook(() => useGoogleAnalytics());
        expect(trackPageView).not.toHaveBeenCalled();
    });
});

describe("GoogleAnalytics", () => {
    beforeEach(() => {
        // モック関数をクリアし、デフォルトのenvを復元
        vi.clearAllMocks();
        // 毎回計測IDを設定しておく
        env.GA_MEASUREMENT_ID = "G-TESTID";
        mockLocation.pathname = "/foo";
    });

    it("マウント時に画面の表示を送ること", () => {
        render(<GoogleAnalytics />);
        expect(trackPageView).toHaveBeenCalledWith("/foo");
    });

    it("GA_MEASUREMENT_IDが空文字の場合、renderしても画面の表示を送らないこと", () => {
        env.GA_MEASUREMENT_ID = "";
        render(<GoogleAnalytics />);
        expect(trackPageView).not.toHaveBeenCalled();
    });
});
