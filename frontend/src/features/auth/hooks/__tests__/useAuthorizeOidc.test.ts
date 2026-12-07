import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { renderHook, waitFor } from "@testing-library/react";

import { useAuthorizeOidc } from "@/features/auth";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore } from "@/stores";
import { createApiResponse, createQueryWrapper, mutateHook, readRequest, resetStoresAndMocks } from "@/test";
import type { AuthProvider } from "@/types";

describe("useAuthorizeOidc", () => {
    const wrapper = createQueryWrapper();
    const mockUrl = "https://example.com/auth";

    beforeEach(() => {
        // Zustandストアをクリア
        resetStoresAndMocks([]);
        // publicFetchのモックをリセット
        vi.mocked(publicFetch).mockReset();
        // clearErrorsをスパイ
        vi.spyOn(useErrorMessageStore.getState(), "clearErrors");
        // window.location.hrefを再定義
        // @ts-expect-error book-keeping for test
        delete window.location;
        // @ts-expect-error book-keeping for test
        window.location = { href: "" };
    });

    it("成功時はエラーストアをクリアし、window.location.href が設定されること", async () => {
        // publicFetchの成功レスポンスをセット
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(mockUrl));

        // フックをレンダリング
        const { result } = renderHook(() => useAuthorizeOidc(), { wrapper });

        // ミューテート実行
        mutateHook(result, "github" as AuthProvider);

        // 成功状態になるまで待機
        await waitFor(() => expect(result.current.isSuccess).toBe(true));

        // clearErrorsがonMutateとonSuccessで計2回呼び出されること
        expect(useErrorMessageStore.getState().clearErrors).toHaveBeenCalledTimes(2);

        // window.location.hrefが正しく設定されること
        expect(window.location.href).toBe(mockUrl);

        // 認可の URL を、プロバイダーを付けて GET で取りに行くこと
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/oidc/authorize?provider=github",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
    });
});
