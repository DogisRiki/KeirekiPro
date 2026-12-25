import { generatePath } from "react-router";

import { getLocationTrail } from "@/components/layouts/locationTrail";
import { paths } from "@/config/paths";
import { routes } from "@/routes/AppRouter";

/** ヘッダーのあるログイン後の画面のパスを、画面のルートの定義から集める */
const protectedPaths = () => {
    const children = routes.find((route) => route.children?.some(({ path }) => path === paths.resume.list))?.children;
    return (children ?? [])
        .flatMap((route) => (route.children ? route.children.map(({ path }) => path ?? route.path) : [route.path]))
        .filter((path): path is string => path !== undefined);
};

describe("getLocationTrail と画面の経路", () => {
    it("行き先の2つの画面のほかの、ログイン後のすべての画面に、行き先から始まる並びがある", () => {
        const all = protectedPaths();
        expect(all).toHaveLength(21);

        const withoutTrail = all.filter(
            (path) => getLocationTrail(generatePath(path, { id: "1" }), true, null) === null,
        );
        expect(withoutTrail).toEqual([paths.resume.list, paths.admin.root]);

        for (const path of all.filter((path) => !withoutTrail.includes(path))) {
            const trail = getLocationTrail(generatePath(path, { id: "1" }), true, null);
            expect(trail?.[0].path).toBe(path.startsWith(paths.admin.root) ? paths.admin.root : paths.resume.list);
            expect(trail?.[trail.length - 1].path).toBe(path);
        }
    });
});
