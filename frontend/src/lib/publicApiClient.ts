import axios from "axios";

import { baseApiClient, createErrorInterceptor } from "@/lib";

/**
 * 認証が不要なAPI通信に使用するクライアント
 */
export const publicApiClient = axios.create({
    ...baseApiClient.defaults,
    withCredentials: true,
});

publicApiClient.interceptors.response.use((response) => response, createErrorInterceptor());
