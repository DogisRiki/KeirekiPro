import type { TechStack } from "@/features/resume";
import { techStackInfo } from "@/features/resume";
import { getNestedValue, normalizeForCaseInsensitiveCompare } from "@/utils";

export interface TechStackSearchOption {
    name: string;
    path: readonly string[];
    categoryLabel: string;
}

export const createTechStackSearchOptions = (master: TechStack): TechStackSearchOption[] =>
    techStackInfo.flatMap((category) =>
        category.fields.flatMap(({ label, path }) =>
            (getNestedValue<TechStack, string[]>(master, path) ?? []).map((name) => ({
                name,
                path,
                categoryLabel: `${category.title} / ${label}`,
            })),
        ),
    );

const getMatchRank = (name: string, keyword: string): number => {
    const target = normalizeForCaseInsensitiveCompare(name);
    if (target === keyword) return 0;
    if (target.startsWith(keyword)) return 1;
    return target.includes(keyword) ? 2 : -1;
};

/** 完全一致、前方一致、部分一致の順に並べる。同じ順位の中は、同じ名前の候補が隣り合うように名前の順にする */
export const filterTechStackSearchOptions = (
    options: readonly TechStackSearchOption[],
    input: string,
): TechStackSearchOption[] => {
    const keyword = normalizeForCaseInsensitiveCompare(input);
    if (!keyword) return [];

    return options
        .map((option) => ({ option, rank: getMatchRank(option.name, keyword) }))
        .filter(({ rank }) => rank >= 0)
        .sort((a, b) => a.rank - b.rank || a.option.name.localeCompare(b.option.name))
        .map(({ option }) => option);
};
