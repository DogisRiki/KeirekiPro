import { createStore } from "@/lib/store";

interface PageNameState {
    /** 開いているデータの名前。まだ分からないときは null */
    pageName: string | null;
    setPageName: (pageName: string | null) => void;
}

/**
 * 開いているデータの名前(職務経歴書の名前)を、機能の画面から共通のレイアウトに渡す。
 * レイアウトは features/ を参照できないため、ここを通す
 */
export const usePageNameStore = createStore<PageNameState>((set) => ({
    pageName: null,
    setPageName: (pageName) => set({ pageName }),
}));
