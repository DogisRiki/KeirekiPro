import { renderHook } from "@testing-library/react";
import { vi } from "vitest";

import { useIsNarrow } from "@/hooks";
import { resetStoresAndMocks } from "@/test";

const setWidth = (width: number) => {
    vi.spyOn(window, "matchMedia").mockImplementation((query) => {
        const maxWidth = /max-width:\s*([\d.]+)px/.exec(query)?.[1];
        return {
            matches: maxWidth !== undefined && width <= Number(maxWidth),
            media: query,
            addEventListener: vi.fn(),
            removeEventListener: vi.fn(),
        } as Partial<MediaQueryList> as MediaQueryList;
    });
};

describe("useIsNarrow", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
    });

    it.each([
        [899, true],
        [900, false],
    ])("幅 %i の画面を狭い画面とみなすかは %s である", (width, expected) => {
        setWidth(width);

        expect(renderHook(() => useIsNarrow()).result.current).toBe(expected);
    });
});
