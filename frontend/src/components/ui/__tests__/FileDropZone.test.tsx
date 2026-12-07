import { createEvent, fireEvent, screen } from "@testing-library/react";
import { vi } from "vitest";

import { FileDropZone } from "@/components/ui/FileDropZone";
import { renderWithProviders } from "@/test";

const ACCEPT = { "application/json": [".json"] };

const createFile = (name: string, type = "application/json") => new File(["{}"], name, { type });

const dropZone = () => screen.getByRole("presentation");
const hiddenFileInput = () => screen.getByDisplayValue<HTMLInputElement>("");

/** ファイルを選ぶ画面は、隠した入力欄を押す処理で開く */
const spyOnOpenDialog = () => vi.spyOn(HTMLInputElement.prototype, "click");

/** ドラッグの間の状態を、欄の中に文で出す */
const renderDropZone = () => {
    const onFile = vi.fn<(file: File) => void>();
    const onReject = vi.fn<() => void>();
    const view = renderWithProviders(
        <FileDropZone
            accept={ACCEPT}
            onFile={onFile}
            onReject={onReject}
            sx={({ isDragReject }) => ({ color: isDragReject ? "rgb(255, 0, 0)" : "rgb(0, 0, 255)" })}
        >
            {({ isDragActive, isDragReject }) => (
                <>
                    <span data-testid="drag-state">{`active=${isDragActive} reject=${isDragReject}`}</span>
                    <button type="button" onClick={(event) => event.stopPropagation()}>
                        中のボタン
                    </button>
                </>
            )}
        </FileDropZone>,
    );
    return { ...view, onFile, onReject };
};

const dragState = () => screen.getByTestId("drag-state");

/** ファイルを落とす */
const dropFiles = (files: File[]) => {
    fireEvent.drop(dropZone(), { dataTransfer: { files, types: ["Files"] } });
};

/** ファイルを要素の上へドラッグする。ドラッグの間、ブラウザはファイルの種類だけを渡す */
const dragEnter = (target: Element, types: string[]) => {
    const items = types.map((type) => ({ kind: "file", type }));
    fireEvent.dragEnter(target, { dataTransfer: { items, types: ["Files"] } });
};

describe("FileDropZone", () => {
    afterEach(() => {
        vi.restoreAllMocks();
    });

    it("欄を押すと選ぶ画面が開く", async () => {
        const { user } = renderDropZone();
        const openDialog = spyOnOpenDialog();

        await user.click(dropZone());

        expect(openDialog).toHaveBeenCalledTimes(1);
        expect(openDialog.mock.contexts[0]).toBe(hiddenFileInput());
        expect(hiddenFileInput()).toHaveAttribute("type", "file");
        expect(hiddenFileInput()).toHaveAttribute("accept", "application/json,.json");
        expect(hiddenFileInput()).not.toHaveAttribute("multiple");
        expect(hiddenFileInput()).toHaveAttribute("tabindex", "-1");
        expect(hiddenFileInput()).toHaveStyle({ position: "absolute", width: "1px", height: "1px" });

        // 欄の中のボタンを押しても開かない
        await user.click(screen.getByRole("button", { name: "中のボタン" }));

        expect(openDialog).toHaveBeenCalledTimes(1);
    });

    it("Enter とスペースで開く", async () => {
        const { user } = renderDropZone();
        const openDialog = spyOnOpenDialog();

        await user.tab();
        expect(dropZone()).toHaveFocus();

        // 画面が動かないよう、キーの既定の動きを止める
        expect(fireEvent.keyDown(dropZone(), { key: "Enter" })).toBe(false);
        expect(fireEvent.keyDown(dropZone(), { key: " " })).toBe(false);
        expect(openDialog).toHaveBeenCalledTimes(2);

        // ほかのキーと、欄の中のボタンで押したキーでは開かない
        expect(fireEvent.keyDown(dropZone(), { key: "a" })).toBe(true);
        expect(fireEvent.keyDown(screen.getByRole("button", { name: "中のボタン" }), { key: "Enter" })).toBe(true);
        expect(openDialog).toHaveBeenCalledTimes(2);
    });

    it("開くたびに、前に選んだファイルを外す", async () => {
        const { user, onFile } = renderDropZone();
        const file = createFile("backup.json");
        const input = hiddenFileInput();
        await user.upload(input, file);
        expect(onFile).toHaveBeenCalledWith(file);
        const setValue = vi.spyOn(input, "value", "set");
        const openDialog = spyOnOpenDialog();

        await user.click(dropZone());

        // 同じファイルを選び直しても受け取れるよう、選ぶ画面を開く前に、隠した入力欄の値を空にする
        expect(setValue).toHaveBeenCalledTimes(1);
        expect(setValue).toHaveBeenCalledWith("");
        expect(setValue.mock.contexts[0]).toBe(input);
        expect(setValue.mock.invocationCallOrder[0]).toBeLessThan(openDialog.mock.invocationCallOrder[0]);
    });

    it("落としたファイルと選んだファイルを、種類か拡張子が合えば受け取る", async () => {
        const { user, onFile, onReject } = renderDropZone();
        const files = [
            createFile("backup.json"),
            createFile("backup", "application/json"),
            createFile("BACKUP.JSON", ""),
        ];

        for (const file of files) {
            dropFiles([file]);
        }
        await user.upload(hiddenFileInput(), createFile("selected.json", ""));

        expect(onFile.mock.calls.map(([file]) => file.name)).toEqual([
            "backup.json",
            "backup",
            "BACKUP.JSON",
            "selected.json",
        ]);
        expect(onReject).not.toHaveBeenCalled();
    });

    it("種類も拡張子も合わないファイルと、2つ以上のファイルを受け付けない", () => {
        const { onFile, onReject } = renderDropZone();

        dropFiles([createFile("memo.txt", "text/plain")]);
        // 拡張子は名前の最後で比べる
        dropFiles([createFile("backup.json.txt", "")]);
        dropFiles([createFile("first.json"), createFile("second.json")]);

        expect(onReject).toHaveBeenCalledTimes(3);
        expect(onFile).not.toHaveBeenCalled();
    });

    it(".DS_Store と Thumbs.db は数に入れない", () => {
        const { onFile, onReject } = renderDropZone();

        dropFiles([createFile(".DS_Store", ""), createFile("backup.json"), createFile("Thumbs.db", "")]);
        // 数に入れないファイルだけを落としたときは、何も受け取らない
        dropFiles([createFile("Thumbs.db", "")]);

        expect(onFile).toHaveBeenCalledTimes(1);
        expect(onFile.mock.calls[0][0].name).toBe("backup.json");
        expect(onReject).not.toHaveBeenCalled();
    });

    it("ドラッグの間は種類だけを見て、受け付けるかを出す", () => {
        const { onFile } = renderDropZone();
        expect(dragState()).toHaveTextContent("active=false reject=false");

        // ドラッグが欄に入ったことを取り消すと、ブラウザが欄を落とす先として扱う
        expect(
            fireEvent.dragEnter(dropZone(), {
                dataTransfer: { items: [{ kind: "file", type: "application/json" }], types: ["Files"] },
            }),
        ).toBe(false);
        expect(dragState()).toHaveTextContent("active=true reject=false");
        expect(dropZone()).toHaveStyle({ color: "rgb(0, 0, 255)" });

        dragEnter(dropZone(), ["text/plain"]);
        expect(dragState()).toHaveTextContent("active=true reject=true");
        expect(dropZone()).toHaveStyle({ color: "rgb(255, 0, 0)" });

        // 種類は大文字と小文字を区別せずに比べる
        dragEnter(dropZone(), ["APPLICATION/JSON"]);
        expect(dragState()).toHaveTextContent("active=true reject=false");

        dragEnter(dropZone(), ["text/plain"]);
        // ブラウザが種類を渡さないファイルは、落とすまで分からないので受け付ける
        dragEnter(dropZone(), [""]);
        expect(dragState()).toHaveTextContent("active=true reject=false");

        // 2つ以上のファイルは受け付けない
        dragEnter(dropZone(), ["application/json", "application/json"]);
        expect(dragState()).toHaveTextContent("active=true reject=true");

        // ファイルでないもののドラッグとドロップでは、状態を変えず、ファイルも受け取らない
        fireEvent.drop(dropZone(), { dataTransfer: { files: [createFile("backup.json")], types: ["text/plain"] } });
        expect(onFile).not.toHaveBeenCalled();
        fireEvent.dragEnter(dropZone(), { dataTransfer: { items: [], types: ["text/plain"] } });
        expect(dragState()).toHaveTextContent("active=false reject=false");
    });

    it("欄の中の要素をすべて出たときと、落としたときに、ドラッグの状態を戻す", () => {
        renderDropZone();
        const button = screen.getByRole("button", { name: "中のボタン" });

        dragEnter(dropZone(), ["text/plain"]);
        dragEnter(button, ["text/plain"]);
        // 欄から中のボタンへ移ったときは、欄を出たことになるが、まだ中のボタンの上にいる
        fireEvent.dragLeave(dropZone());
        expect(dragState()).toHaveTextContent("active=true reject=true");
        fireEvent.dragLeave(button);
        expect(dragState()).toHaveTextContent("active=false reject=false");

        dragEnter(dropZone(), ["text/plain"]);
        dropFiles([createFile("memo.txt", "text/plain")]);
        expect(dragState()).toHaveTextContent("active=false reject=false");

        // 落としたあとは、入った要素を数え直す
        dragEnter(dropZone(), ["application/json"]);
        fireEvent.dragLeave(dropZone());
        expect(dragState()).toHaveTextContent("active=false reject=false");
    });

    it("ドラッグの間に外された要素は数えない", () => {
        renderWithProviders(
            <FileDropZone accept={ACCEPT} onFile={vi.fn()} onReject={vi.fn()}>
                {({ isDragActive }) =>
                    isDragActive ? <span key="dragging">ドラッグ中</span> : <span key="idle">待っている</span>
                }
            </FileDropZone>,
        );

        // 入った要素が、ドラッグの状態が変わったことで外される
        const idle = screen.getByText("待っている");
        dragEnter(idle, ["application/json"]);
        const dragging = screen.getByText("ドラッグ中");
        dragEnter(dragging, ["application/json"]);

        // 外された要素はもう出られないので、残っている要素から出たときに、ドラッグが終わったとみなす
        fireEvent.dragLeave(dragging);

        expect(screen.getByText("待っている")).toBeInTheDocument();
    });

    it("ファイルのドラッグのときだけ、写すドラッグとして扱う", () => {
        renderDropZone();
        const dragOver = (types: string[]) => {
            const event = createEvent.dragOver(dropZone(), { dataTransfer: { types } });
            fireEvent(dropZone(), event);
            return (event as DragEvent).dataTransfer?.dropEffect;
        };

        expect(dragOver(["Files"])).toBe("copy");
        expect(dragOver(["text/plain"])).toBe("none");
    });

    it("欄の外に落としたファイルを開かず、部品を外したあとは止めない", () => {
        const { onFile, unmount } = renderDropZone();
        const dataTransfer = { files: [createFile("backup.json")], types: ["Files"] };

        // ブラウザは、取り消されなかったドラッグとドロップで、落としたファイルを開く。fireEvent は取り消されたときに false を返す
        expect(fireEvent.dragOver(document.body, { dataTransfer })).toBe(false);
        expect(fireEvent.drop(document.body, { dataTransfer })).toBe(false);
        expect(onFile).not.toHaveBeenCalled();

        unmount();

        expect(fireEvent.dragOver(document.body, { dataTransfer })).toBe(true);
        expect(fireEvent.drop(document.body, { dataTransfer })).toBe(true);
    });
});
