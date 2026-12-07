import { createStore } from "@/lib/store";

import { clearErrorMessagesFromStoreCoordinator, registerNotificationStoreClear } from "./storeCoordinator";

interface NotificationState {
    message: string | null;
    type: "success" | "error" | undefined;
    isShow: boolean;
    setNotification: (message: string, type: "success" | "error") => void;
    clearNotification: () => void;
}

/**
 * 処理結果の通知を管理するストア
 */
export const useNotificationStore = createStore<NotificationState>((set) => ({
    message: null,
    type: undefined,
    isShow: false,
    setNotification: (message, type) => {
        // テスト環境以外でErrorMessageストアをクリア
        if (import.meta.env.MODE !== "test") {
            clearErrorMessagesFromStoreCoordinator();
        }
        set({ message, type, isShow: true });
    },
    clearNotification: () => set({ message: null, type: undefined, isShow: false }),
}));

registerNotificationStoreClear(() => {
    useNotificationStore.getState().clearNotification();
});
