import { useLocationBarStore } from "@/stores";

/** ブラウザで画面を開き直したときと同じく、状態の置き場を読み込み直す */
const reopenStore = async () => {
    vi.resetModules();
    return (await import("@/stores")).useLocationBarStore;
};

describe("useLocationBarStore", () => {
    beforeEach(() => {
        localStorage.clear();
    });

    it("保存した値が無いときは、いまの場所の行を出す", async () => {
        expect((await reopenStore()).getState().isHidden).toBe(false);
    });

    it("隠したことも、戻したことも、画面を開き直したあとに残る", async () => {
        useLocationBarStore.getState().setHidden(true);
        const reopened = await reopenStore();
        expect(reopened.getState().isHidden).toBe(true);

        reopened.getState().setHidden(false);
        expect((await reopenStore()).getState().isHidden).toBe(false);
    });
});
