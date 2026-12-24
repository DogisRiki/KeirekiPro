import { useMutation, useQueryClient } from "@tanstack/react-query";

import { passkeyMessage } from "@/config/messages";
import { ADMIN_LIST_QUERY_KEY } from "@/features/admin/hooks/useAdminList";
import { ADMIN_ROLE_CHANGE_LIST_QUERY_KEY } from "@/features/admin/hooks/useAdminRoleChangeList";
import { ADMIN_CANDIDATES_QUERY_KEY } from "@/features/admin/hooks/useSearchAdminCandidates";
import { grantAdmin, revokeAdmin, startAdminGrant, startAdminRevoke } from "@/lib/api/generated";
import type { AdminRoleChangeResult } from "@/lib/api/generated/keirekiProAPI.schemas";
import type { ApiError } from "@/lib/apiClient";
import { getPasskey, PasskeyCeremonyError } from "@/lib/webauthn";
import { useErrorMessageStore } from "@/stores";

/** 操作するたびに、操作している管理者のパスキーでの本人確認を求める */
const useChangeAdminRole = <T>(change: (input: T) => Promise<AdminRoleChangeResult>) => {
    const queryClient = useQueryClient();
    const { clearErrors, setErrors } = useErrorMessageStore();

    return useMutation<AdminRoleChangeResult, ApiError | PasskeyCeremonyError, T>({
        mutationFn: change,
        onMutate: () => {
            clearErrors();
        },
        onError: (error) => {
            if (error instanceof PasskeyCeremonyError) {
                setErrors({ message: passkeyMessage.reauthenticationFailed, errors: {} });
            }
        },
        // 断られたときも、ほかの人の操作で一覧が古くなっていることがある
        onSettled: () => {
            for (const queryKey of [
                ADMIN_LIST_QUERY_KEY,
                ADMIN_CANDIDATES_QUERY_KEY,
                ADMIN_ROLE_CHANGE_LIST_QUERY_KEY,
            ]) {
                void queryClient.invalidateQueries({ queryKey });
            }
        },
    });
};

export const useGrantAdmin = () =>
    useChangeAdminRole(async ({ userId, email }: { userId: string; email: string }) => {
        const { data: options } = await startAdminGrant(userId, { email });
        return (await grantAdmin(userId, await getPasskey(options))).data;
    });

export const useRevokeAdmin = () =>
    useChangeAdminRole(async (userId: string) => {
        const { data: options } = await startAdminRevoke(userId);
        return (await revokeAdmin(userId, await getPasskey(options))).data;
    });
