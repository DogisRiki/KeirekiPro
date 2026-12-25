import { createStore, persist } from "@/lib/store";

interface LocationBarState {
    isHidden: boolean;
    setHidden: (isHidden: boolean) => void;
}

export const useLocationBarStore = persist(
    "location-bar-storage",
    createStore<LocationBarState>((set) => ({
        isHidden: false,
        setHidden: (isHidden) => set({ isHidden }),
    })),
    (state) => ({ isHidden: state.isHidden }),
);
