import { isResumeNotFoundError, isSectionNotFoundError, RESUME_NOT_FOUND_MESSAGE } from "@/features/resume";
import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { ApiError } from "@/lib/apiClient";

const apiError = (status: number, data: unknown) => new ApiError(status, data, new Headers());

const errorBody = (message: string): ErrorResponse => ({
    message,
    errors: {},
});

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
});
