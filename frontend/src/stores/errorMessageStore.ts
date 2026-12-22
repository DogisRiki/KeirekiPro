import type { ErrorResponse } from "@/lib/api/generated/keirekiProAPI.schemas";
import { createStore } from "@/lib/store";

import { clearNotificationFromStoreCoordinator, registerErrorMessageStoreClear } from "./storeCoordinator";

interface ErrorMessageState {
    message: string | null;
    errors: {
        [field: string]: string[];
    };
    errorId: string | null;
    setErrors: (errorResponse: ErrorResponse) => void;
    clearErrors: () => void;
}

const createErrorId = (): string => {
    if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
        return crypto.randomUUID();
    }

    return `${Date.now()}-${Math.random().toString(36).slice(2)}`;
};

export const useErrorMessageStore = createStore<ErrorMessageState>((set) => ({
    message: null,
    errors: {},
    errorId: null,
    setErrors: (errorResponse: ErrorResponse) => {
        if (import.meta.env.MODE !== "test") {
            clearNotificationFromStoreCoordinator();
        }
        set({
            message: errorResponse.message,
            errors: errorResponse.errors,
            errorId: createErrorId(),
        });
    },
    clearErrors: () => set({ message: null, errors: {}, errorId: null }),
}));

registerErrorMessageStoreClear(() => {
    useErrorMessageStore.getState().clearErrors();
});
