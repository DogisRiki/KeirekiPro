import type { AxiosResponse } from "axios";

import { protectedApiClient } from "@/lib";

/**
 * ユーザー退会API
 * @returns Axiosレスポンス
 */
export const deleteUser = (): Promise<AxiosResponse<void>> => protectedApiClient.delete("/users/me");
