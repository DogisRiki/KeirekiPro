import type { SectionName } from "@/features/resume";
import { addNewEntry, isTempId, useResumeStore } from "@/features/resume";
import { resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../components/__tests__/resumeTestData";

const store = () => useResumeStore.getState();

describe("addNewEntry", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it.each([
        { section: "career", key: "careers" },
        { section: "project", key: "projects" },
        { section: "certification", key: "certifications" },
        { section: "portfolio", key: "portfolios" },
        { section: "snsPlatform", key: "snsPlatforms" },
        { section: "selfPromotion", key: "selfPromotions" },
    ] as const)("$section のタブでは、一覧の先頭に追加して選択し、既存のエントリーを残すこと", ({ section, key }) => {
        store().initializeResume(cloneResume());
        const before = store().resume?.[key] ?? [];
        store().setActiveSection(section);

        addNewEntry();

        const [added, ...rest] = store().resume?.[key] ?? [];
        expect(isTempId(added.id)).toBe(true);
        expect(store().activeEntryId).toBe(added.id);
        expect(rest).toEqual(before);
    });

    it("基本のタブと、職務経歴書を読み込んでいないときは、何も追加しないこと", () => {
        const addIn = (section: SectionName) => {
            store().setActiveSection(section);
            const before = store().resume;
            addNewEntry();
            return store().resume === before && store().activeEntryId === null;
        };

        expect(addIn("career")).toBe(true);
        store().initializeResume(cloneResume());
        expect(addIn("basicInfo")).toBe(true);
    });
});
