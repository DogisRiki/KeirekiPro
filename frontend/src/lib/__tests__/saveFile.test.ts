import { saveFile } from "@/lib/saveFile";

describe("saveFile", () => {
    const createObjectURL = vi.fn(() => "blob:http://localhost/file-1");
    const revokeObjectURL = vi.fn();
    const originalCreateObjectURL = URL.createObjectURL;
    const originalRevokeObjectURL = URL.revokeObjectURL;

    beforeEach(() => {
        vi.useFakeTimers();
        createObjectURL.mockClear();
        revokeObjectURL.mockClear();
        URL.createObjectURL = createObjectURL;
        URL.revokeObjectURL = revokeObjectURL;
    });

    afterEach(() => {
        vi.useRealTimers();
        vi.restoreAllMocks();
        // 直接置き換えた関数は restoreAllMocks では戻らないので、元に戻す
        URL.createObjectURL = originalCreateObjectURL;
        URL.revokeObjectURL = originalRevokeObjectURL;
    });

    it("渡した名前で保存させる", () => {
        const clickedLinks: HTMLAnchorElement[] = [];
        vi.spyOn(HTMLAnchorElement.prototype, "click").mockImplementation(function (this: HTMLAnchorElement) {
            clickedLinks.push(this);
        });
        const blob = new Blob(["中身"], { type: "application/json" });

        saveFile(blob, "職務経歴書_backup.json");

        expect(createObjectURL).toHaveBeenCalledExactlyOnceWith(blob);
        expect(clickedLinks).toHaveLength(1);
        expect(clickedLinks[0].href).toBe("blob:http://localhost/file-1");
        expect(clickedLinks[0].download).toBe("職務経歴書_backup.json");
        expect(clickedLinks[0].rel).toBe("noopener");
    });

    it("URL を40秒後に解放する", () => {
        vi.spyOn(HTMLAnchorElement.prototype, "click").mockImplementation(() => undefined);

        saveFile(new Blob(["中身"]), "resume.md");

        vi.advanceTimersByTime(39_999);
        expect(revokeObjectURL).not.toHaveBeenCalled();
        vi.advanceTimersByTime(1);
        expect(revokeObjectURL).toHaveBeenCalledExactlyOnceWith("blob:http://localhost/file-1");
    });
});
