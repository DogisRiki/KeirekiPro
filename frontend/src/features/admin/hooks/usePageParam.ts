import { useEffect } from "react";
import { useSearchParams } from "react-router";

/**
 * URL の page(1から数える)を、0から数えたページの番号にする。数でないときと1より小さいときは最初のページにする
 */
const toPageIndex = (page: string | null): number => {
    const value = Number(page);
    return Number.isInteger(value) && value >= 1 ? value - 1 : 0;
};

export const usePageParam = () => {
    const [searchParams, setSearchParams] = useSearchParams();
    return {
        pageIndex: toPageIndex(searchParams.get("page")),
        setPageIndex: (next: number) => setSearchParams({ page: String(next + 1) }),
    };
};

/**
 * 開いていたページが無くなったときは、最後のページに移る
 * @param total 全体の件数。まだ分からないあいだは undefined
 * @returns 開いていたページが無くなり、これから移るとき true
 */
export const useStayWithinPages = (pageIndex: number, total: number | undefined, pageSize: number): boolean => {
    const [, setSearchParams] = useSearchParams();
    const pageCount = total === undefined ? 0 : Math.ceil(total / pageSize);
    const isPastLastPage = pageCount > 0 && pageIndex >= pageCount;

    useEffect(() => {
        if (isPastLastPage) {
            setSearchParams({ page: String(pageCount) }, { replace: true });
        }
    }, [isPastLastPage, pageCount, setSearchParams]);

    return isPastLastPage;
};
