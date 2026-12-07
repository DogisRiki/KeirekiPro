import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

import { fireEvent, screen, waitFor } from "@testing-library/react";

import { RestoreSection } from "@/features/resume";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";

const backupJson = { resume: { name: "バックアップした職務経歴書" } };

const createJsonFile = (name = "backup.json") =>
    new File([JSON.stringify(backupJson)], name, { type: "application/json" });

const createTextFile = () => new File(["not json"], "memo.txt", { type: "text/plain" });

/**
 * ドロップ領域にファイルを落とす(ファイル選択と同じ判定を通る)
 */
const selectFiles = (files: File[]) => {
    const items = files.map((file) => ({ kind: "file", type: file.type, getAsFile: () => file }));
    fireEvent.drop(screen.getByRole("presentation"), { dataTransfer: { files, items, types: ["Files"] } });
};

const restoreButton = () => screen.getByRole("button", { name: "リストア" });

describe("RestoreSection", () => {
    beforeEach(() => {
        resetStoresAndMocks([() => vi.mocked(protectedFetch).mockReset()]);
    });

    it("ファイルを選ぶまでは、リストアボタンを押せないこと", () => {
        renderWithProviders(<RestoreSection />);

        expect(screen.getByText("ファイルをドラッグ＆ドロップ または クリックして選択")).toBeInTheDocument();
        expect(restoreButton()).toBeDisabled();
    });

    it("JSONのファイルを選んだときは、そのファイルを選択中にし、リストアボタンを押せるようにすること", async () => {
        renderWithProviders(<RestoreSection />);

        selectFiles([createJsonFile()]);

        expect(await screen.findByText("backup.json")).toBeInTheDocument();
        expect(restoreButton()).toBeEnabled();
    });

    it("JSON以外のファイルを選んだときは、選択中のファイルを取り消すこと", async () => {
        renderWithProviders(<RestoreSection />);
        selectFiles([createJsonFile()]);
        await screen.findByText("backup.json");

        selectFiles([createTextFile()]);

        await waitFor(() => expect(screen.queryByText("backup.json")).not.toBeInTheDocument());
        expect(screen.queryByText("memo.txt")).not.toBeInTheDocument();
        expect(restoreButton()).toBeDisabled();
    });

    it("複数のファイルを選んだときは、どれも選択中にしないこと", async () => {
        renderWithProviders(<RestoreSection />);
        selectFiles([createJsonFile()]);
        await screen.findByText("backup.json");

        selectFiles([createJsonFile("first.json"), createJsonFile("second.json")]);

        await waitFor(() => expect(screen.queryByText("backup.json")).not.toBeInTheDocument());
        expect(screen.queryByText("first.json")).not.toBeInTheDocument();
        expect(screen.queryByText("second.json")).not.toBeInTheDocument();
        expect(restoreButton()).toBeDisabled();
    });

    it("ファイルを選ぶ前とJSONのファイルを選んだときは、選べなかった理由を出さないこと", async () => {
        renderWithProviders(<RestoreSection />);
        expect(screen.queryByRole("alert")).not.toBeInTheDocument();

        selectFiles([createJsonFile()]);

        await screen.findByText("backup.json");
        expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    });

    it.each([
        ["JSON以外のファイル", () => [createTextFile()]],
        ["複数のファイル", () => [createJsonFile("first.json"), createJsonFile("second.json")]],
    ])("%sを選んだときは、JSONファイルしか選べないことを出すこと", async (_, files) => {
        renderWithProviders(<RestoreSection />);

        selectFiles(files());

        expect(await screen.findByRole("alert")).toHaveTextContent("JSONファイルのみ選択可能です。");
    });

    it("選べなかった後にJSONのファイルを選び直すと、理由の表示を消すこと", async () => {
        renderWithProviders(<RestoreSection />);
        selectFiles([createTextFile()]);
        await screen.findByRole("alert");

        selectFiles([createJsonFile()]);

        await screen.findByText("backup.json");
        expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    });

    it("選択解除を押すと、選択を取り消し、ファイル選択の画面は開かないこと", async () => {
        const { user } = renderWithProviders(<RestoreSection />);
        selectFiles([createJsonFile()]);
        await screen.findByText("backup.json");
        const openDialog = vi.spyOn(HTMLInputElement.prototype, "click");

        await user.click(screen.getByRole("button", { name: "選択解除" }));

        expect(screen.queryByText("backup.json")).not.toBeInTheDocument();
        expect(screen.getByText("ファイルをドラッグ＆ドロップ または クリックして選択")).toBeInTheDocument();
        expect(restoreButton()).toBeDisabled();
        expect(openDialog).not.toHaveBeenCalled();
    });

    it("リストアボタンを押すと、選んだファイルの内容で復元を依頼すること", async () => {
        vi.mocked(protectedFetch).mockResolvedValue(createApiResponse({ id: "resume-1" }, 201));
        const { user } = renderWithProviders(<RestoreSection />);
        selectFiles([createJsonFile()]);
        await screen.findByText("backup.json");

        await user.click(restoreButton());

        await waitFor(() => expect(protectedFetch).toHaveBeenCalledTimes(1));
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/restore",
            method: "POST",
            body: backupJson,
            accept: DEFAULT_ACCEPT,
        });
    });

    it("復元の処理中は、リストアボタンを押せないこと", async () => {
        vi.mocked(protectedFetch).mockReturnValue(new Promise(() => {}));
        const { user } = renderWithProviders(<RestoreSection />);
        selectFiles([createJsonFile()]);
        await screen.findByText("backup.json");

        await user.click(restoreButton());

        await waitFor(() => expect(restoreButton()).toBeDisabled());
        expect(screen.getByText("backup.json")).toBeInTheDocument();
    });

    describe("ファイルのドロップの欄", () => {
        // ファイルを選ぶ画面は、隠した入力欄を押す処理で開く。その処理が、どの入力欄で何回呼ばれたかで確かめる
        const spyOnOpenDialog = () => vi.spyOn(HTMLInputElement.prototype, "click");
        const dropZone = () => screen.getByRole("presentation");
        const hiddenFileInput = () => screen.getByDisplayValue("");

        /**
         * ファイルを欄の上へドラッグする。ドラッグの間、ブラウザはファイルの種類だけを渡し、名前を渡さない
         */
        const dragOverDropZone = (types: string[]) => {
            const items = types.map((type) => ({ kind: "file", type }));
            fireEvent.dragEnter(dropZone(), { dataTransfer: { items, types: ["Files"] } });
        };

        it("欄を押すと選ぶ画面が開く", async () => {
            const { user } = renderWithProviders(<RestoreSection />);
            const openDialog = spyOnOpenDialog();

            await user.click(dropZone());

            expect(openDialog).toHaveBeenCalledTimes(1);
            expect(openDialog.mock.contexts[0]).toBe(hiddenFileInput());
            // 選ぶ画面には、JSON のファイルを出す
            expect(hiddenFileInput()).toHaveAttribute("accept", "application/json,.json");
        });

        it("消すボタンでは選ぶ画面が開かない", async () => {
            const { user } = renderWithProviders(<RestoreSection />);
            const openDialog = spyOnOpenDialog();

            // マウスで押したときは「選択解除を押すと、選択を取り消し、ファイル選択の画面は開かないこと」で確かめている。ここではキーボードで押す
            for (const key of ["{Enter}", " "]) {
                selectFiles([createJsonFile()]);
                await screen.findByText("backup.json");
                await user.tab();
                await user.tab();
                expect(screen.getByRole("button", { name: "選択解除" })).toHaveFocus();

                await user.keyboard(key);

                expect(screen.queryByText("backup.json")).not.toBeInTheDocument();
            }
            expect(openDialog).not.toHaveBeenCalled();
        });

        it("Tab で移って Enter で開く", async () => {
            const { user } = renderWithProviders(<RestoreSection />);
            const openDialog = spyOnOpenDialog();

            await user.tab();

            expect(dropZone()).toHaveFocus();

            await user.keyboard("{Enter}");

            expect(openDialog).toHaveBeenCalledTimes(1);

            // スペースでも開く
            await user.keyboard(" ");

            expect(openDialog).toHaveBeenCalledTimes(2);
            expect(openDialog.mock.contexts).toEqual([hiddenFileInput(), hiddenFileInput()]);
        });

        it("受け付けない種類のドラッグで文を出す", async () => {
            renderWithProviders(<RestoreSection />);

            dragOverDropZone(["text/plain"]);

            expect(await screen.findByText("JSONファイルのみ選択可能です")).toBeInTheDocument();
            // 選べなかった理由は、落としたあとにだけ出す
            expect(screen.queryByRole("alert")).not.toBeInTheDocument();
        });

        it("受け付ける種類のドラッグで文を出す", async () => {
            renderWithProviders(<RestoreSection />);

            dragOverDropZone(["application/json"]);

            expect(await screen.findByText("ファイルをドロップしてください")).toBeInTheDocument();
        });

        it("2つ以上のファイルを受け付けない", async () => {
            renderWithProviders(<RestoreSection />);

            // 選ぶ画面では、ファイルを1つしか選べない
            expect(hiddenFileInput()).not.toHaveAttribute("multiple");

            // 2つのファイルを落としたときは「複数のファイルを選んだときは、どれも選択中にしないこと」で確かめている。ここでは3つ落とす
            selectFiles([createJsonFile("first.json"), createJsonFile("second.json"), createJsonFile("third.json")]);

            expect(await screen.findByRole("alert")).toHaveTextContent("JSONファイルのみ選択可能です。");
            expect(screen.queryByText("first.json")).not.toBeInTheDocument();
            expect(restoreButton()).toBeDisabled();
        });

        it.each([".DS_Store", "Thumbs.db"])("%s を無視する", async (ignoredName) => {
            renderWithProviders(<RestoreSection />);

            // macOS と Windows がフォルダに作るファイルは、一緒に落としても数に入れない
            selectFiles([createJsonFile(), new File(["cache"], ignoredName)]);

            expect(await screen.findByText("backup.json")).toBeInTheDocument();
            expect(screen.queryByRole("alert")).not.toBeInTheDocument();
            expect(restoreButton()).toBeEnabled();
        });

        it.each([
            ["拡張子だけが JSON", "backup.json", ""],
            ["種類だけが JSON", "backup", "application/json"],
            ["拡張子が大文字", "BACKUP.JSON", ""],
        ])("%sのファイルを受け付ける", async (_, name, type) => {
            renderWithProviders(<RestoreSection />);

            selectFiles([new File([JSON.stringify(backupJson)], name, { type })]);

            expect(await screen.findByText(name)).toBeInTheDocument();
            expect(screen.queryByRole("alert")).not.toBeInTheDocument();
            expect(restoreButton()).toBeEnabled();
        });

        it("欄の外に落としたファイルを開かない", () => {
            renderWithProviders(<RestoreSection />);
            const outside = screen.getByRole("heading", { name: "リストア" });
            const dataTransfer = { files: [createJsonFile()], types: ["Files"] };

            // ブラウザは、取り消されなかったドラッグとドロップで、落としたファイルを開く。fireEvent は取り消されたときに false を返す
            expect(fireEvent.dragOver(outside, { dataTransfer })).toBe(false);
            expect(fireEvent.drop(outside, { dataTransfer })).toBe(false);
            expect(screen.queryByText("backup.json")).not.toBeInTheDocument();
        });

        it("欄の役割は presentation で、隠した入力欄には Tab で移れない", async () => {
            const { user } = renderWithProviders(<RestoreSection />);

            expect(dropZone()).toHaveTextContent("ファイルをドラッグ＆ドロップ または クリックして選択");

            await user.tab();

            expect(dropZone()).toHaveFocus();

            // 次の Tab で、隠した入力欄でなく欄の外へ移る。リストアボタンはまだ押せないので移り先にならない
            await user.tab();

            expect(hiddenFileInput()).not.toHaveFocus();
            expect(dropZone()).not.toHaveFocus();
        });
    });
});
