import { createStore, persist } from "@/lib/store";

interface LocationBarState {
    isHidden: boolean;
    setHidden: (isHidden: boolean) => void;
}

/**
 * 帯の下の「いまの場所」の行を、利用者が隠したかどうか
 */
export const useLocationBarStore = persist(
    "location-bar-storage",
    createStore<LocationBarState>((set) => ({
        isHidden: false,
        setHidden: (isHidden) => set({ isHidden }),
    })),
    (state) => ({ isHidden: state.isHidden }),
);
