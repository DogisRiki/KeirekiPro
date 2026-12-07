import type { AxiosResponse } from "axios";

import { publicApiClient } from "@/lib";

/**
 * 二段階認証コード検証リクエスト
 */
export interface VerifyTwoFactorPayload {
    code: string;
}

/**
 * 二段階認証コード検証API
 * @param payload 二段階認証コード検証リクエスト
 * @returns Axiosレスポンス
 */
export const verifyTwoFactor = (payload: VerifyTwoFactorPayload): Promise<AxiosResponse<void>> =>
    publicApiClient.post("/auth/2fa/verify", payload);
