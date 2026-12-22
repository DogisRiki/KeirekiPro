import type { UseQueryResult } from "@tanstack/react-query";
import { useQuery } from "@tanstack/react-query";

import { listCertificationNames } from "@/lib/api/generated";
import type { CertificationListResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

export const useCertificationList = (): UseQueryResult<CertificationListResponse, unknown> => {
    return useQuery({
        queryKey: ["getCertificationList"],
        queryFn: async () => (await listCertificationNames()).data,
        retry: false,
        staleTime: Infinity,
        gcTime: Infinity,
        refetchOnMount: false,
        refetchOnReconnect: false,
        refetchOnWindowFocus: false,
    });
};
