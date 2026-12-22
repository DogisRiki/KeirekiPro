export const getNestedValue = <T extends object, R>(obj: T, path: readonly string[]): R => {
    const value = path.reduce((acc: any, key) => acc?.[key], obj);
    return value;
};

export const setNestedValue = (obj: any, path: readonly string[], value: any) => {
    const lastKey = path[path.length - 1];
    const parentPath = path.slice(0, -1);
    const parent = parentPath.reduce((acc, key) => acc[key], obj);
    parent[lastKey] = value;
    return obj;
};

export const stringListToBulletList = (items?: readonly string[]): string => {
    if (!items || items.length === 0) {
        return "";
    }
    if (items.length === 1) {
        return items[0];
    }
    return items.map((item) => `・ ${item}`).join("\n");
};

/**
 * 文字列配列から、大文字小文字を無視して重複を取り除く
 * - 各要素は前後の空白をトリムして比較する
 * - 最初に出現した要素を優先して残す
 * - 空文字列は無視する
 */
export const dedupeIgnoreCase = (values: readonly string[]): string[] => {
    const seen = new Set<string>();
    const result: string[] = [];

    for (const raw of values) {
        const trimmed = raw.trim();
        if (!trimmed) {
            continue;
        }
        const key = trimmed.toLowerCase();
        if (seen.has(key)) {
            continue;
        }
        seen.add(key);
        result.push(trimmed);
    }

    return result;
};

export const normalizeForCaseInsensitiveCompare = (value: string): string => {
    return value.trim().toLowerCase();
};

export const normalizeToOfficialName = (input: string, options: readonly string[]): string => {
    const normalizedInput = normalizeForCaseInsensitiveCompare(input);
    const match = options.find((opt) => normalizeForCaseInsensitiveCompare(opt) === normalizedInput);
    return match ?? input;
};
