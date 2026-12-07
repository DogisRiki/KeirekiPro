// 確認の文を1つも持たないテストの見本。
import { it } from "vitest";

it("確認の文を持たない", () => {
    const sum = 1 + 1;
    void sum;
});
