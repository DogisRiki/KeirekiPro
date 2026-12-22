import { createStore, persist } from "@/lib/store";

interface ThemeState {
    mode: "light" | "dark";
    toggleMode: () => void;
}

export const useThemeStore = persist(
    "theme-storage",
    createStore<ThemeState>((set) => ({
        mode: "light",
        toggleMode: () => set((state) => ({ mode: state.mode === "light" ? "dark" : "light" })),
    })),
    (state) => ({ mode: state.mode }),
);
