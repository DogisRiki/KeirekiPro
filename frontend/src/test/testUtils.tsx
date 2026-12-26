import { ThemeProvider } from "@mui/material";
import { LocalizationProvider } from "@mui/x-date-pickers";
import { AdapterDayjs } from "@mui/x-date-pickers/AdapterDayjs";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { act, render, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ReactNode } from "react";
import type { RouteObject } from "react-router";
import { createMemoryRouter, MemoryRouter, RouterProvider } from "react-router";
import { vi } from "vitest";

import { lightTheme } from "@/config/theme";
import { useResumeStore } from "@/features/resume";
import type { ApiRequestInit, ApiResponse } from "@/lib/apiClient";
import { DEFAULT_ACCEPT } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import { useLocationBarStore } from "@/stores/locationBarStore";
import { usePageNameStore } from "@/stores/pageNameStore";
import { useThemeStore } from "@/stores/themeStore";
import { useUserAuthStore } from "@/stores/userAuthStore";

type MockItem = (() => void) | { mockReset: () => void };

type MutationHookResult<TPayload> = {
    current: {
        mutate: (payload: TPayload) => void;
    };
};

type AsyncHookResult<TStatus extends "isSuccess" | "isError"> = {
    current: Record<TStatus, boolean>;
};

/**
 * 差し替えた protectedFetch か publicFetch が返す、成功の答えを作る
 */
export const createApiResponse = <T,>(data: T, status = 200): ApiResponse<T> => ({
    data,
    status,
    headers: new Headers(),
});

/**
 * 差し替えた protectedFetch か publicFetch に渡った要求を読む。
 * Accept は、apiClient と同じく、指定の accept、ヘッダ Accept、既定の値の順に決めた値を返す
 * @param index 何回目の呼び出しか(0 から数える)
 * @returns 宛先、方法、本文(JSON の文字列は読んだ値)、Accept
 */
export const readRequest = (fetchMock: (url: string, options: ApiRequestInit) => unknown, index = 0) => {
    const call = vi.mocked(fetchMock).mock.calls[index];
    if (call === undefined) {
        throw new Error(`${index + 1}回目の要求がありません`);
    }
    const [url, options] = call;
    const { body } = options;
    return {
        url,
        method: options.method,
        body: typeof body === "string" ? (JSON.parse(body) as unknown) : body,
        accept: options.accept ?? new Headers(options.headers).get("Accept") ?? DEFAULT_ACCEPT,
    };
};

/**
 * 差し替えた protectedFetch か publicFetch に渡った要求のうち、指定の方法のものを、呼ばれた順にすべて読む
 * @returns 宛先、方法、本文(JSON の文字列は読んだ値)、Accept の一覧
 */
export const readRequests = (fetchMock: (url: string, options: ApiRequestInit) => unknown, method: string) =>
    vi
        .mocked(fetchMock)
        .mock.calls.map((_, index) => readRequest(fetchMock, index))
        .filter((request) => request.method === method);

/**
 * retryを無効化し、テスト中の自動リトライでタイムアウトしないようにする
 */
export const createQueryWrapper = () => {
    const queryClient = new QueryClient({
        defaultOptions: {
            queries: {
                retry: false,
            },
            mutations: {
                retry: false,
            },
        },
    });

    const Wrapper = ({ children }: { children: ReactNode }) => (
        <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
    );

    Wrapper.displayName = "TestQueryClientProviderWrapper";

    return Wrapper;
};

export const createTestQueryClient = () =>
    new QueryClient({
        defaultOptions: {
            queries: {
                retry: false,
            },
            mutations: {
                retry: false,
            },
        },
    });

const renderInProviders = (children: ReactNode) => {
    const queryClient = createTestQueryClient();
    const user = userEvent.setup();

    const utils = render(
        <QueryClientProvider client={queryClient}>
            <ThemeProvider theme={lightTheme}>
                <LocalizationProvider dateAdapter={AdapterDayjs}>{children}</LocalizationProvider>
            </ThemeProvider>
        </QueryClientProvider>,
    );

    return { user, queryClient, ...utils };
};

export const renderWithProviders = (
    ui: ReactNode,
    { route = "/" }: { route?: string | { pathname: string; state: unknown } } = {},
) => renderInProviders(<MemoryRouter initialEntries={[route]}>{ui}</MemoryRouter>);

/**
 * 画面を離れるのを止める useBlocker を使う画面を描く。useBlocker は renderWithProviders の MemoryRouter では動かない
 */
export const renderWithDataRouter = (routes: RouteObject[], { route = "/" }: { route?: string } = {}) => {
    const router = createMemoryRouter(routes, { initialEntries: [route] });
    return { router, ...renderInProviders(<RouterProvider router={router} />) };
};

export function mutateHook<TPayload>(result: MutationHookResult<TPayload>, payload: TPayload) {
    act(() => {
        result.current.mutate(payload);
    });
}

export async function waitForHookSuccess(result: AsyncHookResult<"isSuccess">) {
    await waitFor(() => expect(result.current.isSuccess).toBe(true));
}

export async function waitForHookError(result: AsyncHookResult<"isError">) {
    await waitFor(() => expect(result.current.isError).toBe(true));
}

/**
 * beforeEachで呼び出し、テスト前にストアをクリアし、引数に渡したモック関数（または spyOn の戻り値）をリセットする
 * @param mocks リセット対象の配列。
 * - () => vi.mocked(fn).mockReset()を直接渡す
 * - spyOnの戻り値（.mockReset()を持つオブジェクト）
 */
export const resetStoresAndMocks = (mocks: MockItem[]) => {
    vi.clearAllMocks();

    vi.restoreAllMocks();

    useErrorMessageStore.setState({ message: null, errors: {} });
    useNotificationStore.setState({ message: null, type: undefined, isShow: false });
    useUserAuthStore.setState({ user: null, isAuthenticated: false });
    useThemeStore.setState({ mode: "light" });
    useLocationBarStore.setState({ isHidden: false });
    usePageNameStore.setState({ pageName: null });
    useResumeStore.getState().clearResume();

    mocks.forEach((m: MockItem) => {
        if (typeof m === "function" && !(m as { mockReset?: () => void }).mockReset) {
            m();
        } else if ((m as { mockReset?: () => void }).mockReset) {
            (m as { mockReset: () => void }).mockReset();
        }
    });
};

/** 画面幅の判定を固定する。幅の下限を指定した判定(min-width)は、狭い幅でも広い幅でも成り立たない */
export const setNarrow = (narrow: boolean) => {
    vi.spyOn(window, "matchMedia").mockImplementation(
        (query) =>
            ({
                matches: narrow && !query.includes("min-width"),
                media: query,
                addEventListener: vi.fn(),
                removeEventListener: vi.fn(),
            }) as Partial<MediaQueryList> as MediaQueryList,
    );
};

/**
 * GitHub と Google の記号の要素を、出てくる順に取る
 * 記号は飾りで、役割も名前も持たないので、Testing Library の役割や文字の探し方では取れない。
 * そのため、要素を順にたどり、svg で描いた記号も img で出した記号も取る
 */
export const getBrandIcons = (root: Element) => {
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT, {
        acceptNode: (node) =>
            ["svg", "img"].includes(node.nodeName.toLowerCase()) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP,
    });
    const icons: (HTMLElement | SVGElement)[] = [];
    while (walker.nextNode()) {
        icons.push(walker.currentNode as HTMLElement | SVGElement);
    }
    return icons;
};

/**
 * 記号の幅と高さを、要素に直接書いた見た目の値か属性から読む。数だけの値には px を付ける
 */
export const getIconSize = (icon: HTMLElement | SVGElement) => {
    const read = (name: "width" | "height") => {
        const value = icon.style[name] || icon.getAttribute(name) || "";
        return /^\d+(\.\d+)?$/.test(value) ? `${value}px` : value;
    };
    return { width: read("width"), height: read("height") };
};
