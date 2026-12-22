import { passkeyMessage } from "@/config/messages";
import { ApiError } from "@/lib/apiClient";
import { PasskeyCeremonyError } from "@/lib/webauthn";
import { isReauthenticationRequired } from "@/utils";

const createError = (status: number, message: string) => new ApiError(status, { message, errors: {} }, new Headers());

describe("isReauthenticationRequired", () => {
    it("本人確認を求める 403 だけを true にする", () => {
        expect(isReauthenticationRequired(createError(403, passkeyMessage.reauthenticationRequired))).toBe(true);
        expect(isReauthenticationRequired(createError(403, "アクセス権限がありません。"))).toBe(false);
        expect(isReauthenticationRequired(createError(400, passkeyMessage.reauthenticationRequired))).toBe(false);
    });

    it("本文の無い誤りと、パスキーの操作の取り消しは false にする", () => {
        expect(isReauthenticationRequired(new ApiError(403, null, new Headers()))).toBe(false);
        expect(isReauthenticationRequired(new PasskeyCeremonyError(null))).toBe(false);
    });
});
