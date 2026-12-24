import type { DefaultOptions } from "@tanstack/react-query";

export const queryConfig = {
    queries: {
        refetchOnWindowFocus: false,
        retry: false,
        staleTime: 1000 * 60, // 1分間キャッシュする
    },
} satisfies DefaultOptions;

/**
 * 時刻が来ると出さなくなるデータの問い合わせに使う。使い回すと、画面を移って戻ったときに、出し終えたデータがまた出る
 */
export const alwaysFreshQueryOptions = { staleTime: 0, gcTime: 0 } as const;
