import { useMutation } from "@tanstack/react-query";
import { act, renderHook } from "@testing-library/react";
import { vi } from "vitest";

import type { SaveEntry, SaveFailure } from "@/features/resume";
import {
    AUTO_SAVE_INTERVAL_MS,
    BASIC_INFO_ENTRY_ID,
    DELETE_ENTRY_MUTATION_KEY,
    OCCUPATION_ENTRY_ID,
    SUMMARY_ENTRY_ID,
    WORKING_CONDITIONS_ENTRY_ID,
    TEMP_ID_PREFIX,
    useAutoSave,
    useResumeStore,
} from "@/features/resume";
import { createQueryWrapper, resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../components/__tests__/resumeTestData";

const store = () => useResumeStore.getState();

const flushPromises = () => act(() => vi.advanceTimersByTimeAsync(0));

const advance = (ms: number) => act(() => vi.advanceTimersByTimeAsync(ms));

/**
 * 保存の代わりに、呼ばれた順にエントリーのIDを記録する。
 * complete を呼ぶと、進行中の保存を成功か失敗で終える
 */
const createSaver = () => {
    const calls: string[] = [];
    let finish: ((failure?: SaveFailure) => void) | undefined;

    const saveEntry = vi.fn<SaveEntry>((entryId) => {
        calls.push(entryId);
        store().startSaving(entryId);
        return new Promise((resolve) => {
            finish = (failure) => {
                if (failure) store().setSaveFailure(entryId, failure);
                else store().removeDirtyEntryId(entryId);
                store().finishSaving();
                resolve();
            };
        });
    });
    const complete = (failure?: SaveFailure) => act(async () => finish?.(failure));

    return { calls, saveEntry, complete };
};

const renderAutoSave = (saveEntry: SaveEntry, enabled = true) => {
    const wrapper = createQueryWrapper();
    return renderHook(
        (props: { enabled: boolean }) => {
            const retry = useAutoSave({ enabled: props.enabled, saveEntry });
            const deletion = useMutation({
                mutationKey: DELETE_ENTRY_MUTATION_KEY,
                mutationFn: (request: Promise<void>) => request,
            });
            return { retry, deletion };
        },
        { wrapper, initialProps: { enabled } },
    );
};

const editResumeName = (resumeName: string) => act(() => store().updateResume({ resumeName }));

const editCareer = (companyName: string) => act(() => store().updateEntry("careers", "career-1", { companyName }));

const editProject = (name: string) => act(() => store().updateEntry("projects", "project-1", { name }));

const open = (
    section: "basicInfo" | "summary" | "workingConditions" | "career" | "project",
    entryId: string | null = null,
) =>
    act(() => {
        store().setActiveSection(section);
        if (entryId) store().setActiveEntryId(entryId);
    });

describe("useAutoSave", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.useFakeTimers();
        store().initializeResume(cloneResume());
    });

    afterEach(() => {
        vi.useRealTimers();
    });

    describe("保存するきっかけ", () => {
        it("最後の入力から5秒経つまで保存せず、経ったら1回だけ保存すること", async () => {
            const { calls, saveEntry, complete } = createSaver();
            renderAutoSave(saveEntry);

            editResumeName("1回目");
            await advance(3000);
            editResumeName("2回目");
            // 待つ時間の設定を間違えたことに気づけるように、定数を使わずに書く
            await advance(4999);
            expect(calls).toEqual([]);

            await advance(1);
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);
            expect(saveEntry).toHaveBeenCalledWith(BASIC_INFO_ENTRY_ID);

            await complete();
            await advance(20_000);
            expect(calls).toHaveLength(1);
        });

        it("編集していないときは、保存しないこと", async () => {
            const { calls, saveEntry } = createSaver();
            renderAutoSave(saveEntry);

            open("career", "career-1");
            await advance(20_000);

            expect(calls).toEqual([]);
        });

        it("5秒以内に別のタブへ移ったら、移った時点で移動前のエントリーを保存すること", async () => {
            const { calls, saveEntry } = createSaver();
            renderAutoSave(saveEntry);
            editResumeName("変更後");
            await advance(1000);
            expect(calls).toEqual([]);

            open("career");
            await flushPromises();

            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);
        });

        it("職務要約から別のタブへ移ったら、移った時点で職務要約を保存し、未入力なら保存しないこと", async () => {
            const { calls, saveEntry, complete } = createSaver();
            renderAutoSave(saveEntry);
            open("summary");
            act(() => store().updateSummary("変更後"));

            open("basicInfo");
            await flushPromises();
            expect(calls).toEqual([SUMMARY_ENTRY_ID]);
            await complete();

            open("summary");
            act(() => store().updateSummary(""));
            open("career");
            await advance(20_000);
            expect(calls).toHaveLength(1);
        });

        it("稼働条件から別のタブへ移ったら、すべて空にした内容も、移った時点で保存すること", async () => {
            const { calls, saveEntry } = createSaver();
            renderAutoSave(saveEntry);
            open("workingConditions");
            act(() => store().updateWorkingConditions({ availableDays: "" }));

            open("career");
            await flushPromises();

            expect(calls).toEqual([WORKING_CONDITIONS_ENTRY_ID]);
        });

        it("「基本」から別のタブへ移ったら、選択した職種を、移った時点で保存すること", async () => {
            const { calls, saveEntry } = createSaver();
            renderAutoSave(saveEntry);
            open("basicInfo");
            act(() => store().updateOccupation("qa"));

            open("career");
            await flushPromises();

            expect(calls).toEqual([OCCUPATION_ENTRY_ID]);
        });

        it("5秒以内に同じタブの別のエントリーへ移ったら、移った時点で移動前のエントリーを保存すること", async () => {
            const [career] = cloneResume().careers;
            store().initializeResume(cloneResume({ careers: [career, { ...career, id: "career-2" }] }));
            const { calls, saveEntry } = createSaver();
            open("career", "career-1");
            renderAutoSave(saveEntry);
            editCareer("変更後");

            open("career", "career-2");
            await flushPromises();

            expect(calls).toEqual(["career-1"]);
        });

        it("enabled が false のときは、時間が経っても移動しても保存せず、true になると5秒後に保存すること", async () => {
            const { calls, saveEntry } = createSaver();
            const { rerender } = renderAutoSave(saveEntry, false);
            editResumeName("変更後");
            await advance(20_000);
            open("career");
            await flushPromises();
            expect(calls).toEqual([]);

            rerender({ enabled: true });
            await advance(AUTO_SAVE_INTERVAL_MS);

            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);
        });

        it("待っている間に enabled が false になったら、保存しないこと", async () => {
            const { calls, saveEntry } = createSaver();
            const { rerender } = renderAutoSave(saveEntry);
            editResumeName("変更後");
            await advance(4000);

            rerender({ enabled: false });
            await advance(20_000);

            expect(calls).toEqual([]);
        });

        it("待っている間に画面を閉じたら、保存しないこと", async () => {
            const { calls, saveEntry } = createSaver();
            const { unmount } = renderAutoSave(saveEntry);
            editResumeName("変更後");
            await advance(4000);

            unmount();
            await advance(20_000);

            expect(calls).toEqual([]);
        });
    });

    describe("保存するエントリー", () => {
        it("未保存のエントリーが複数あるときは、前の保存が終わってから次を保存すること", async () => {
            const { calls, saveEntry, complete } = createSaver();
            renderAutoSave(saveEntry);
            editResumeName("変更後");
            editCareer("変更後");
            editProject("変更後");

            await advance(AUTO_SAVE_INTERVAL_MS);
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);
            await complete();
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, "career-1"]);
            await complete();
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, "career-1", "project-1"]);
        });

        it("必須項目が未入力のエントリーは保存せず、入力がそろったら保存すること", async () => {
            const tempId = `${TEMP_ID_PREFIX}1`;
            const { calls, saveEntry } = createSaver();
            renderAutoSave(saveEntry);
            act(() =>
                store().updateSection("careers", [
                    {
                        id: tempId,
                        companyName: "新しい職歴",
                        startDate: "",
                        endDate: null,
                        active: true,
                        contractType: "employee",
                    },
                ]),
            );
            await advance(20_000);
            expect(calls).toEqual([]);

            act(() => store().updateEntry("careers", tempId, { startDate: "2024-01" }));
            await advance(AUTO_SAVE_INTERVAL_MS);

            expect(calls).toEqual([tempId]);
        });

        it("保存中に画面を閉じたら、次のエントリーを保存しないこと", async () => {
            const { calls, saveEntry, complete } = createSaver();
            const { unmount } = renderAutoSave(saveEntry);
            editResumeName("変更後");
            editCareer("変更後");
            await advance(AUTO_SAVE_INTERVAL_MS);

            unmount();
            await complete();

            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);
        });
    });

    describe("失敗したとき", () => {
        it("受け付けられなかった内容は、編集するまで送り直さず、残りのエントリーは保存すること", async () => {
            const { calls, saveEntry, complete } = createSaver();
            renderAutoSave(saveEntry);
            editResumeName("変更後");
            editCareer("変更後");
            await advance(AUTO_SAVE_INTERVAL_MS);
            await complete("rejected");
            await complete();
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, "career-1"]);

            editProject("変更後");
            await advance(AUTO_SAVE_INTERVAL_MS);
            await complete();
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, "career-1", "project-1"]);

            editResumeName("修正後");
            await advance(AUTO_SAVE_INTERVAL_MS);
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, "career-1", "project-1", BASIC_INFO_ENTRY_ID]);
        });

        it("つながらなかったときは残りを送らず、次の入力のあとにまとめて送り直すこと", async () => {
            const { calls, saveEntry, complete } = createSaver();
            renderAutoSave(saveEntry);
            editResumeName("変更後");
            editCareer("変更後");
            await advance(AUTO_SAVE_INTERVAL_MS);
            await complete("connection");
            await advance(20_000);
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);

            editCareer("再変更");
            await advance(AUTO_SAVE_INTERVAL_MS);
            await complete();
            await complete();

            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, BASIC_INFO_ENTRY_ID, "career-1"]);
        });

        it("再試行すると、受け付けられなかったものも通信に失敗したものも、待たずにすべて送り直すこと", async () => {
            const { calls, saveEntry, complete } = createSaver();
            const { result } = renderAutoSave(saveEntry);
            editResumeName("変更後");
            editCareer("変更後");
            await advance(AUTO_SAVE_INTERVAL_MS);
            await complete("rejected");
            await complete("connection");
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, "career-1"]);

            act(() => result.current.retry());
            await complete();
            await complete();

            expect(calls).toEqual([BASIC_INFO_ENTRY_ID, "career-1", BASIC_INFO_ENTRY_ID, "career-1"]);
            expect(store().isDirty).toBe(false);
        });
    });

    describe("ほかの保存か削除が進行中のとき", () => {
        it("ほかの保存が進行中に移動したら、その保存が終わってから保存すること", async () => {
            const { calls, saveEntry } = createSaver();
            renderAutoSave(saveEntry);
            editResumeName("変更後");
            act(() => store().startSaving("career-1"));

            open("career");
            await flushPromises();
            expect(calls).toEqual([]);

            act(() => store().finishSaving());
            await flushPromises();
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);
        });

        it("自動保存の間に編集したエントリーは、もう一度保存すること", async () => {
            const { calls, saveEntry, complete } = createSaver();
            renderAutoSave(saveEntry);
            open("career", "career-1");
            editCareer("変更後");
            await advance(AUTO_SAVE_INTERVAL_MS);
            expect(calls).toEqual(["career-1"]);

            editResumeName("保存中の変更");
            open("project");
            await complete();
            expect(calls).toEqual(["career-1", BASIC_INFO_ENTRY_ID]);
            editCareer("保存後の変更");
            await complete();
            await advance(AUTO_SAVE_INTERVAL_MS);

            expect(calls).toEqual(["career-1", BASIC_INFO_ENTRY_ID, "career-1"]);
        });

        it("エントリーを削除している間は保存せず、削除が終わってから保存すること", async () => {
            const { calls, saveEntry } = createSaver();
            const { result } = renderAutoSave(saveEntry);
            let finishDelete!: () => void;
            const request = new Promise<void>((resolve) => {
                finishDelete = resolve;
            });
            editResumeName("変更後");
            act(() => result.current.deletion.mutate(request));

            await advance(AUTO_SAVE_INTERVAL_MS);
            expect(calls).toEqual([]);

            finishDelete();
            await advance(10);
            expect(calls).toEqual([BASIC_INFO_ENTRY_ID]);
        });
    });
});
