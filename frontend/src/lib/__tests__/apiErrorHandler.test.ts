import { vi } from "vitest";

import { toastMessage } from "@/config/messages";
import { paths } from "@/config/paths";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError } from "@/lib/apiClient";
import { handleApiError } from "@/lib/apiErrorHandler";
import { useErrorMessageStore, useNotificationStore, useUserAuthStore } from "@/stores";
import { resetStoresAndMocks } from "@/test";
import type { User } from "@/types";

const errorResponse: ErrorResponse = {
    message: "入力内容に誤りがあります",
    errors: { email: ["メールアドレスの形式が無効です"] },
};

const apiError = (status: number, data: unknown, contentType = "application/json") =>
    new ApiError(status, data, new Headers({ "Content-Type": contentType }));

describe("handleApiError", () => {
    let assign: ReturnType<typeof vi.spyOn>;
    let replace: ReturnType<typeof vi.spyOn>;

    beforeEach(() => {
        resetStoresAndMocks([]);
        useErrorMessageStore.setState({ message: null, errors: {}, errorId: null });
        useUserAuthStore.setState({ user: { id: "user-1" } as User, isAuthenticated: true });
        assign = vi.spyOn(window.location, "assign").mockImplementation(() => {});
        replace = vi.spyOn(window.location, "replace").mockImplementation(() => {});
    });

    it("取り消しのときは、画面を移さず、状態を変えない", async () => {
        await handleApiError(new DOMException("The operation was aborted.", "AbortError"));

        expect(assign).not.toHaveBeenCalled();
        expect(replace).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().isShow).toBe(false);
        expect(useErrorMessageStore.getState().message).toBeNull();
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
    });

    it("答えが返らないときは、サーバーのエラーの画面に移る", async () => {
        await handleApiError(new ApiError(0, undefined, new Headers()));

        expect(assign).toHaveBeenCalledWith(paths.serverError);
        expect(replace).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().isShow).toBe(false);
    });

    it.each([400, 404])(
        "%i で本文があるときは、本文の message と errors をエラーの文の状態に入れる",
        async (status) => {
            await handleApiError(apiError(status, errorResponse));

            const state = useErrorMessageStore.getState();
            expect(state.message).toBe(errorResponse.message);
            expect(state.errors).toEqual(errorResponse.errors);
            expect(assign).not.toHaveBeenCalled();
            expect(replace).not.toHaveBeenCalled();
            expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
        },
    );

    it("400 で本文が空のときは、エラーの文の状態を変えない", async () => {
        await handleApiError(apiError(400, ""));

        expect(useErrorMessageStore.getState().message).toBeNull();
        expect(useErrorMessageStore.getState().errorId).toBeNull();
    });

    it("本文が JSON の Blob の 400 でエラーの文を入れる", async () => {
        const blob = new Blob([JSON.stringify(errorResponse)], { type: "application/json" });
        const error = apiError(400, blob, "application/json;charset=UTF-8");

        await handleApiError(error);

        expect(useErrorMessageStore.getState().message).toBe(errorResponse.message);
        expect(useErrorMessageStore.getState().errors).toEqual(errorResponse.errors);
        expect(error.data).toEqual(errorResponse);
    });

    it("JSON として読めない Blob は、エラーの文の状態に入れず、本文もそのままにする", async () => {
        const blob = new Blob(["not json"], { type: "application/json" });
        const error = apiError(404, blob);

        await handleApiError(error);

        expect(useErrorMessageStore.getState().message).toBeNull();
        expect(useErrorMessageStore.getState().errorId).toBeNull();
        expect(error.data).toBe(blob);
    });

    it("403 のときは、ログインしたまま今の画面に残り、受け付けられなかったことを知らせる通知を出す", async () => {
        await handleApiError(apiError(403, errorResponse));

        const state = useNotificationStore.getState();
        expect(state.isShow).toBe(true);
        expect(state.message).toBe(toastMessage.forbidden);
        expect(state.type).toBe("error");
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
        expect(useUserAuthStore.getState().user).toEqual({ id: "user-1" });
        expect(replace).not.toHaveBeenCalled();
        expect(assign).not.toHaveBeenCalled();
    });

    it("500 のときは、サーバーのエラーを知らせる通知を出す", async () => {
        await handleApiError(apiError(500, errorResponse));

        const state = useNotificationStore.getState();
        expect(state.isShow).toBe(true);
        expect(state.message).toBe(toastMessage.serverError);
        expect(state.type).toBe("error");
        expect(assign).not.toHaveBeenCalled();
        expect(replace).not.toHaveBeenCalled();
    });

    it.each([502, 503, 504])("%i のときは、メンテナンスの画面に移る", async (status) => {
        await handleApiError(apiError(status, ""));

        expect(assign).toHaveBeenCalledWith(paths.maintenance);
        expect(replace).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().isShow).toBe(false);
    });

    it("そのほかの状態の番号と ApiError でない誤りでは、何もしない", async () => {
        await handleApiError(apiError(409, { kind: "conflict" }));
        await handleApiError(apiError(401, ""));
        await handleApiError(new Error("other"));

        expect(assign).not.toHaveBeenCalled();
        expect(replace).not.toHaveBeenCalled();
        expect(useNotificationStore.getState().isShow).toBe(false);
        expect(useErrorMessageStore.getState().message).toBeNull();
        expect(useUserAuthStore.getState().isAuthenticated).toBe(true);
    });
});
