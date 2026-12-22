import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { getUserInfo as requestUserInfo } from "@/lib/api/generated";
import type { User } from "@/types";
import { toUser } from "@/utils";

export const getUserInfo = async (): Promise<User> => {
    const response = await requestUserInfo();
    return toUser(response.data);
};

export const useGetUserInfo = (): UseQueryResult<User, unknown> => {
    return useQuery({
        queryKey: ["getUserInfo"],
        queryFn: getUserInfo,
        retry: false,
        staleTime: 0,
        refetchOnMount: "always",
    });
};
