import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { searchAdminCandidates } from "@/lib/api/generated";
import type { AdminCandidate } from "@/lib/api/generated/keirekiProAPI.schemas";

export const ADMIN_CANDIDATES_QUERY_KEY = ["searchAdminCandidates"] as const;

/** backend が1回の検索で返す人数の上限と同じ */
export const ADMIN_CANDIDATE_LIMIT = 50;

/**
 * @param query 前後の空白を除いた文字。backend は空の文字を断るので、空のあいだは探さない
 */
export const useSearchAdminCandidates = (query: string) =>
    useQuery<AdminCandidate[]>({
        queryKey: [...ADMIN_CANDIDATES_QUERY_KEY, query],
        queryFn: async () => (await searchAdminCandidates({ query })).data.items,
        enabled: query !== "",
        // パスキーの登録とメールアドレスの確認は本人がいつでも行うので、探すたびに取り直す
        staleTime: 0,
        placeholderData: keepPreviousData,
    });
