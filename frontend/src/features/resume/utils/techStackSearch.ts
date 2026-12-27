import type { Occupation, TechStack } from "@/features/resume";
import { PRIMARY_TECH_CATEGORIES, techStackInfo } from "@/features/resume";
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

/** モバイルアプリの開発で使う人が多いので、職種から決まらないときは、バックエンドの候補より先に表示する */
const MOBILE_FIRST_LANGUAGES = ["Swift", "Kotlin", "Objective-C", "Dart"];

const isPrimary = ({ path }: TechStackSearchOption, occupation: Occupation | null): boolean =>
    !!occupation && path[0] === PRIMARY_TECH_CATEGORIES[occupation];

const isMobileFirst = ({ name, path }: TechStackSearchOption): boolean =>
    path[0] === "mobile" && MOBILE_FIRST_LANGUAGES.includes(name);

/** 同じ順位の中は、同じ名前の候補が隣り合うように名前の順にする */
export const filterTechStackSearchOptions = (
    options: readonly TechStackSearchOption[],
    input: string,
    occupation: Occupation | null = null,
): TechStackSearchOption[] => {
    const keyword = normalizeForCaseInsensitiveCompare(input);
    if (!keyword) return [];

    return options
        .map((option) => ({ option, rank: getMatchRank(option.name, keyword) }))
        .filter(({ rank }) => rank >= 0)
        .sort(
            (a, b) =>
                a.rank - b.rank ||
                a.option.name.localeCompare(b.option.name) ||
                Number(isPrimary(b.option, occupation)) - Number(isPrimary(a.option, occupation)) ||
                Number(isMobileFirst(b.option)) - Number(isMobileFirst(a.option)),
        )
        .map(({ option }) => option);
};
