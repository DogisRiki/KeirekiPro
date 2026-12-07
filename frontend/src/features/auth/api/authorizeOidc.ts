import type { AxiosResponse } from "axios";

import { publicApiClient } from "@/lib";
import type { AuthProvider } from "@/types";

/**
 * OIDC認可URL取得API
 * @param provider 使用するOIDCプロバイダー
 * @returns 認可URLを含むAxiosレスポンス
 */
export const authorizeOidc = (provider: AuthProvider): Promise<AxiosResponse<string>> =>
    publicApiClient.get("/auth/oidc/authorize", {
        params: { provider },
    });
