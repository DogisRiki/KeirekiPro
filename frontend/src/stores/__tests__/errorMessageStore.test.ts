import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { useErrorMessageStore, useNotificationStore } from "@/stores";

describe("useErrorMessageStore", () => {
    beforeEach(() => {
        useErrorMessageStore.getState().clearErrors();
        useNotificationStore.getState().clearNotification();
    });

    it("初期状態でmessageがnull、errorsが空オブジェクト、errorIdがnullであること", () => {
        const { message, errors, errorId } = useErrorMessageStore.getState();
        expect(message).toBeNull();
        expect(errors).toEqual({});
        expect(errorId).toBeNull();
    });

    it("setErrorsでエラーレスポンスを設定できること", () => {
        const errorResponse: ErrorResponse = {
            message: "バリデーションエラーが発生しました",
            errors: {
                email: ["メールアドレスは必須です", "メールアドレスの形式が正しくありません"],
                password: ["パスワードは8文字以上である必要があります"],
            },
        };

        useErrorMessageStore.getState().setErrors(errorResponse);

        const { message, errors, errorId } = useErrorMessageStore.getState();
        expect(message).toBe(errorResponse.message);
        expect(errors).toEqual(errorResponse.errors);
        expect(errorId).not.toBeNull();
    });

    it("clearErrorsでmessageとerrorsとerrorIdがリセットされること", () => {
        const errorResponse: ErrorResponse = {
            message: "エラーメッセージ",
            errors: {
                field1: ["エラー1"],
                field2: ["エラー2", "エラー3"],
            },
        };

        useErrorMessageStore.getState().setErrors(errorResponse);
        expect(useErrorMessageStore.getState().message).toBe(errorResponse.message);
        expect(useErrorMessageStore.getState().errors).toEqual(errorResponse.errors);
        expect(useErrorMessageStore.getState().errorId).not.toBeNull();

        useErrorMessageStore.getState().clearErrors();

        const { message, errors, errorId } = useErrorMessageStore.getState();
        expect(message).toBeNull();
        expect(errors).toEqual({});
        expect(errorId).toBeNull();
    });

    it("複数回setErrorsを呼び出しても最後の値が保持されること", () => {
        const firstErrorResponse: ErrorResponse = {
            message: "最初のエラー",
            errors: { field1: ["エラー1"] },
        };
        const secondErrorResponse: ErrorResponse = {
            message: "2番目のエラー",
            errors: { field2: ["エラー2"] },
        };

        useErrorMessageStore.getState().setErrors(firstErrorResponse);
        expect(useErrorMessageStore.getState().message).toBe(firstErrorResponse.message);
        expect(useErrorMessageStore.getState().errors).toEqual(firstErrorResponse.errors);

        useErrorMessageStore.getState().setErrors(secondErrorResponse);
        expect(useErrorMessageStore.getState().message).toBe(secondErrorResponse.message);
        expect(useErrorMessageStore.getState().errors).toEqual(secondErrorResponse.errors);
    });

    it("messageが空文字でerrorsが空のErrorResponseでも正しく設定されること", () => {
        const errorResponse: ErrorResponse = {
            message: "",
            errors: {},
        };

        useErrorMessageStore.getState().setErrors({
            message: "既存のエラー",
            errors: { field: ["エラー"] },
        });

        useErrorMessageStore.getState().setErrors(errorResponse);

        const { message, errors } = useErrorMessageStore.getState();
        expect(message).toBe("");
        expect(errors).toEqual({});
    });

    it("同じエラーメッセージでもsetErrorsを呼び出すたびにerrorIdが変わること", () => {
        const errorResponse: ErrorResponse = {
            message: "同じエラーメッセージ",
            errors: { field: ["エラー"] },
        };

        useErrorMessageStore.getState().setErrors(errorResponse);
        const firstErrorId = useErrorMessageStore.getState().errorId;

        useErrorMessageStore.getState().setErrors(errorResponse);
        const secondErrorId = useErrorMessageStore.getState().errorId;

        expect(firstErrorId).not.toBeNull();
        expect(secondErrorId).not.toBeNull();
        expect(firstErrorId).not.toBe(secondErrorId);
    });

    it("randomUUIDが利用できない環境でもエラーを設定できること", () => {
        vi.stubGlobal("crypto", {});

        try {
            useErrorMessageStore.getState().setErrors({
                message: "HTTP環境でのエラー",
                errors: {},
            });

            expect(useErrorMessageStore.getState().message).toBe("HTTP環境でのエラー");
            expect(useErrorMessageStore.getState().errorId).not.toBeNull();
        } finally {
            vi.unstubAllGlobals();
        }
    });
});
