import { Box, type SxProps, type Theme } from "@mui/material";
import {
    type ChangeEvent,
    type DragEvent,
    type KeyboardEvent,
    type MouseEvent,
    type ReactNode,
    useEffect,
    useRef,
    useState,
} from "react";

/** ドラッグの間の欄の状態 */
export interface FileDragState {
    /** ファイルを欄の上へドラッグしている */
    isDragActive: boolean;
    /** ドラッグしているファイルを受け付けない */
    isDragReject: boolean;
}

/** 受け付ける種類ごとの拡張子。例: `{ "application/json": [".json"] }` */
export type FileAccept = Record<string, string[]>;

export interface FileDropZoneProps {
    /** 受け付ける種類と拡張子。種類か拡張子のどちらかが合うファイルを受け付ける */
    accept: FileAccept;
    /** 受け付けたファイルを1つ受け取る関数 */
    onFile: (file: File) => void;
    /** 受け付けなかったときに呼ぶ関数 */
    onReject: () => void;
    /** 欄の見た目。ドラッグの間の状態で変える */
    sx?: (state: FileDragState) => SxProps<Theme>;
    /** 欄の中身。ドラッグの間の状態で変える */
    children: (state: FileDragState) => ReactNode;
}

/** macOS と Windows がフォルダに作るファイル。一緒に落としても数に入れない */
const IGNORED_FILE_NAMES = new Set([".DS_Store", "Thumbs.db"]);

/** 欄を開くキー */
const OPEN_KEYS = new Set(["Enter", " "]);

const IDLE: FileDragState = { isDragActive: false, isDragReject: false };

/** 隠した入力欄の見た目。画面からは見えないが、ファイルを選ぶ画面は開ける */
const HIDDEN_INPUT_STYLE = {
    border: 0,
    clip: "rect(0, 0, 0, 0)",
    clipPath: "inset(50%)",
    height: "1px",
    margin: "0 -1px -1px 0",
    overflow: "hidden",
    padding: 0,
    position: "absolute",
    width: "1px",
    whiteSpace: "nowrap",
} as const;

/** ドラッグとドロップにファイルが含まれる */
const hasFiles = (event: { dataTransfer: DataTransfer | null }) =>
    Array.from(event.dataTransfer?.types ?? []).includes("Files");

const acceptsType = (type: string, accept: FileAccept) =>
    Object.keys(accept).some((acceptedType) => acceptedType.toLowerCase() === type.toLowerCase());

const acceptsName = (name: string, accept: FileAccept) => {
    const lowerName = name.toLowerCase();
    return Object.values(accept).some((extensions) =>
        extensions.some((extension) => lowerName.endsWith(extension.toLowerCase())),
    );
};

/**
 * ドラッグの間は、ブラウザが種類だけを渡す。種類の空いたファイルは、落とすまで分からないので受け付ける。
 * ファイルを選べるのは1つだけなので、2つ以上のドラッグは受け付けない
 */
const rejectsDrag = (dataTransfer: DataTransfer | null, accept: FileAccept) => {
    const items = Array.from(dataTransfer?.items ?? []).filter((item) => item.kind === "file");
    return items.length > 1 || items.some((item) => item.type !== "" && !acceptsType(item.type, accept));
};

/**
 * ファイルのドロップの欄。ファイルを1つだけ、ドラッグとドロップか、ファイルを選ぶ画面で選ばせる。
 * 欄を押すか、欄に移って Enter かスペースを押すと、ファイルを選ぶ画面を開く。
 * 欄の外に落としたファイルは、ブラウザが開かないように止める
 */
export const FileDropZone = ({ accept, onFile, onReject, sx, children }: FileDropZoneProps) => {
    const rootRef = useRef<HTMLDivElement>(null);
    const inputRef = useRef<HTMLInputElement>(null);
    /** ドラッグで入った要素。欄の中の要素をすべて出たときに、ドラッグが終わったとみなす */
    const dragTargets = useRef<EventTarget[]>([]);
    const [dragState, setDragState] = useState<FileDragState>(IDLE);

    useEffect(() => {
        // ブラウザは、取り消されなかったドラッグとドロップで、落としたファイルを開く。欄の中も外も、ここで取り消す
        const preventOpen = (event: globalThis.DragEvent) => event.preventDefault();
        document.addEventListener("dragover", preventOpen);
        document.addEventListener("drop", preventOpen);
        return () => {
            document.removeEventListener("dragover", preventOpen);
            document.removeEventListener("drop", preventOpen);
        };
    }, []);

    const receiveFiles = (fileList: FileList | File[] | null) => {
        const files = Array.from(fileList ?? []).filter((file) => !IGNORED_FILE_NAMES.has(file.name));
        if (files.length === 0) {
            return;
        }
        const [file] = files;
        if (files.length === 1 && (acceptsType(file.type, accept) || acceptsName(file.name, accept))) {
            onFile(file);
        } else {
            onReject();
        }
    };

    const openFileDialog = () => {
        const input = inputRef.current;
        if (input) {
            // 同じファイルを選び直しても受け取れるよう、前に選んだファイルを外してから開く
            input.value = "";
            input.click();
        }
    };

    const handleKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
        // 欄の中のボタンで押したキーは受けない
        if (event.target !== event.currentTarget || !OPEN_KEYS.has(event.key)) {
            return;
        }
        event.preventDefault();
        openFileDialog();
    };

    const handleDragEnter = (event: DragEvent<HTMLDivElement>) => {
        // 取り消すと、ブラウザが欄を落とす先として扱う
        event.preventDefault();
        dragTargets.current = [...dragTargets.current, event.target];
        if (hasFiles(event)) {
            setDragState({ isDragActive: true, isDragReject: rejectsDrag(event.dataTransfer, accept) });
        }
    };

    const handleDragOver = (event: DragEvent<HTMLDivElement>) => {
        if (hasFiles(event)) {
            event.dataTransfer.dropEffect = "copy";
        }
    };

    const handleDragLeave = (event: DragEvent<HTMLDivElement>) => {
        // ドラッグの間に外された要素は数えない
        const targets = dragTargets.current.filter(
            (target) => target instanceof Node && rootRef.current?.contains(target),
        );
        const index = targets.indexOf(event.target);
        if (index !== -1) {
            targets.splice(index, 1);
        }
        dragTargets.current = targets;
        if (targets.length === 0) {
            setDragState(IDLE);
        }
    };

    const handleDrop = (event: DragEvent<HTMLDivElement>) => {
        dragTargets.current = [];
        setDragState(IDLE);
        if (hasFiles(event)) {
            receiveFiles(event.dataTransfer.files);
        }
    };

    return (
        <Box
            ref={rootRef}
            role="presentation"
            tabIndex={0}
            onClick={openFileDialog}
            onKeyDown={handleKeyDown}
            onDragEnter={handleDragEnter}
            onDragOver={handleDragOver}
            onDragLeave={handleDragLeave}
            onDrop={handleDrop}
            sx={sx?.(dragState)}
        >
            <input
                ref={inputRef}
                type="file"
                accept={[...Object.keys(accept), ...Object.values(accept).flat()].join(",")}
                tabIndex={-1}
                style={HIDDEN_INPUT_STYLE}
                // 入力欄を押す処理が欄まで届くと、選ぶ画面をもう一度開いてしまう
                onClick={(event: MouseEvent<HTMLInputElement>) => event.stopPropagation()}
                onChange={(event: ChangeEvent<HTMLInputElement>) => receiveFiles(event.target.files)}
            />
            {children(dragState)}
        </Box>
    );
};
