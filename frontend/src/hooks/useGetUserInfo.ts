import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getUserInfo as requestUserInfo } from "@/lib/api/generated";
import { useErrorMessageStore } from "@/stores";
import type { User } from "@/types";
import { toUser } from "@/utils";

/**
 * ユーザー情報取得API
 */
export const getUserInfo = async (): Promise<User> => {
    const response = await requestUserInfo();
    return toUser(response.data);
};

/**
 * ユーザー情報取得フック
 */
export const useGetUserInfo = (): UseQueryResult<User, unknown> => {
    const { clearErrors } = useErrorMessageStore();

    return useQuery({
        queryKey: ["getUserInfo"],
        queryFn: async () => {
            clearErrors();
            return await getUserInfo();
        },
        retry: false,
        staleTime: 0,
        refetchOnMount: "always",
    });
};
