import type { AxiosError } from "axios";

import { isResumeNotFoundError, isSectionNotFoundError, RESUME_NOT_FOUND_MESSAGE } from "@/features/resume";
import { ApiError } from "@/lib/apiClient";
import type { ErrorResponse } from "@/types";

const apiError = (status: number, data: unknown) => new ApiError(status, data, new Headers());

const errorBody = (message: string): ErrorResponse => ({
    message,
    errors: {},
});

// 書き出しとバックアップと戻しのフックは、タスク5.7で作った関数に替えるまで axios で要求を送る
const axiosError = (status: number, message: string): AxiosError<ErrorResponse> =>
    ({
        isAxiosError: true,
        response: {
            status,
            data: errorBody(message),
        },
    }) as AxiosError<ErrorResponse>;

describe("notFoundError", () => {
    it("職務経歴書本体不存在404を判定できること", () => {
        const error = apiError(404, errorBody(RESUME_NOT_FOUND_MESSAGE));

        expect(isResumeNotFoundError(error)).toBe(true);
        expect(isSectionNotFoundError(error)).toBe(false);
    });

    it("セクション不存在404を判定できること", () => {
        const error = apiError(404, errorBody("対象のプロジェクトが存在しません。"));

        expect(isResumeNotFoundError(error)).toBe(false);
        expect(isSectionNotFoundError(error)).toBe(true);
    });

    it("本文の無い404はセクション不存在として扱うこと", () => {
        const error = apiError(404, undefined);

        expect(isResumeNotFoundError(error)).toBe(false);
        expect(isSectionNotFoundError(error)).toBe(true);
    });

    it("404以外はリソース不存在として扱わないこと", () => {
        const error = apiError(400, errorBody(RESUME_NOT_FOUND_MESSAGE));

        expect(isResumeNotFoundError(error)).toBe(false);
        expect(isSectionNotFoundError(error)).toBe(false);
    });

    it("要求の失敗でないものはリソース不存在として扱わないこと", () => {
        const error = new Error(RESUME_NOT_FOUND_MESSAGE);

        expect(isResumeNotFoundError(error)).toBe(false);
        expect(isSectionNotFoundError(error)).toBe(false);
    });

    it("axios の404と404以外を判定できること", () => {
        expect(isResumeNotFoundError(axiosError(404, RESUME_NOT_FOUND_MESSAGE))).toBe(true);
        expect(isSectionNotFoundError(axiosError(404, "対象のプロジェクトが存在しません。"))).toBe(true);
        expect(isResumeNotFoundError(axiosError(400, RESUME_NOT_FOUND_MESSAGE))).toBe(false);
        expect(isSectionNotFoundError(axiosError(400, RESUME_NOT_FOUND_MESSAGE))).toBe(false);
    });
});
