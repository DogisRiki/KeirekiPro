import { vi } from "vitest";

type NotFoundOptions = { onResumeNotFound?: (errorResponse?: unknown) => void } | undefined;

const hookState = vi.hoisted(() => ({
    deleteMutate: vi.fn(),
    deletePending: false,
    exportMutate: vi.fn(),
    exportPending: false,
    exportOptions: undefined as NotFoundOptions,
}));

vi.mock("@/features/resume/hooks/useDeleteResume", () => ({
    useDeleteResume: () => ({ mutate: hookState.deleteMutate, isPending: hookState.deletePending }),
}));

vi.mock("@/features/resume/hooks/useExportResume", () => ({
    useExportResume: (options: NotFoundOptions) => {
        hookState.exportOptions = options;
        return { mutate: hookState.exportMutate, isPending: hookState.exportPending };
    },
}));

import { act, screen, within } from "@testing-library/react";
import { createRef } from "react";
import { Route, Routes, useLocation } from "react-router";

import { lightTheme } from "@/config/theme";
import {
    BASIC_INFO_ENTRY_ID,
    BottomMenu,
    DEFAULT_RESUME_PDF_SETTINGS,
    getEditScreenColors,
    useResumeStore,
} from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../__tests__/resumeTestData";

/** 背景の色から不透明度を読む。色は rgba(R, G, B, A) の形で返る */
const backgroundAlpha = (element: HTMLElement) =>
    Number(/rgba\((?:[^,]+,){3}\s*([\d.]+)\)/.exec(getComputedStyle(element).backgroundColor)?.[1] ?? 1);

const ResumeListProbe = () => {
    const location = useLocation();
    return <div>一覧画面:{JSON.stringify(location.state ?? null)}</div>;
};

/** 画面幅の判定(useMediaQuery)を、スマホ幅かどうかで固定する */
const mockMobile = (isMobile: boolean) => {
    vi.spyOn(window, "matchMedia").mockImplementation(
        (query: string) =>
            ({
                matches: isMobile,
                media: query,
                onchange: null,
                addEventListener: vi.fn(),
                removeEventListener: vi.fn(),
                dispatchEvent: vi.fn(() => false),
            }) as unknown as MediaQueryList,
    );
};

const renderMenu = (props: { pdfSettings?: PdfSettings; onPreviewOpen?: () => void } = {}) => {
    useResumeStore.getState().setResume(cloneResume({ id: "resume-1", resumeName: "Alpha Resume" }));
    const onSaveNow = vi.fn();
    const menuRef = createRef<HTMLDivElement>();
    const utils = renderWithProviders(
        <Routes>
            <Route path="/resume/:id" element={<BottomMenu ref={menuRef} onSaveNow={onSaveNow} {...props} />} />
            <Route path="/resume/list" element={<ResumeListProbe />} />
        </Routes>,
        { route: "/resume/resume-1" },
    );
    return { onSaveNow, menu: menuRef.current!, ...utils };
};

const failToSave = () =>
    act(() => {
        const { updateResume, setSaveFailure } = useResumeStore.getState();
        updateResume({ lastName: "変更後" });
        setSaveFailure(BASIC_INFO_ENTRY_ID, "connection");
    });

describe("BottomMenu", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        hookState.deleteMutate.mockReset();
        hookState.exportMutate.mockReset();
        hookState.deletePending = false;
        hookState.exportPending = false;
        hookState.exportOptions = undefined;
    });

    describe("PC幅", () => {
        beforeEach(() => {
            mockMobile(false);
        });

        it("背景の不透明度を95%にすること", () => {
            const { menu } = renderMenu();

            expect(backgroundAlpha(menu)).toBe(0.95);
        });

        it("「職務経歴書を削除」を、白い背景に赤い文字で表示すること", () => {
            renderMenu();

            expect(screen.getByRole("button", { name: "職務経歴書を削除" })).toHaveStyle({
                backgroundColor: lightTheme.palette.background.paper,
                color: getEditScreenColors(lightTheme).error,
            });
        });

        it("保存の状態と最後に保存した時刻を、メニューを折りたたんでも表示すること", async () => {
            const { user } = renderMenu();
            expect(screen.getByRole("status")).toHaveTextContent(/^保存済み最終保存 /);

            await user.click(screen.getByRole("button", { name: "メニューを折りたたむ" }));

            expect(screen.getByRole("status")).toHaveTextContent(/^保存済み最終保存 /);
        });

        it("「エクスポート」を押すと待たずに保存し、保存が終わるまで形式を選べないこと", async () => {
            const { user, onSaveNow } = renderMenu();
            act(() => useResumeStore.getState().updateResume({ lastName: "変更後" }));
            expect(onSaveNow).not.toHaveBeenCalled();

            await user.click(screen.getByRole("button", { name: "エクスポート" }));

            expect(onSaveNow).toHaveBeenCalledTimes(1);
            for (const item of screen.getAllByRole("menuitem")) {
                expect(item).toHaveAttribute("aria-disabled", "true");
            }

            act(() => useResumeStore.getState().setSaveFailure(BASIC_INFO_ENTRY_ID, "connection"));

            await user.click(screen.getByRole("menuitem", { name: "Markdownでエクスポート" }));
            expect(hookState.exportMutate).toHaveBeenCalledTimes(1);
        });

        it("保存に失敗したときは、メニューを折りたたんでも「再試行」を押せること", async () => {
            const { user, onSaveNow } = renderMenu();
            failToSave();
            await user.click(screen.getByRole("button", { name: "再試行" }));
            expect(onSaveNow).toHaveBeenCalledTimes(1);

            await user.click(screen.getByRole("button", { name: "メニューを折りたたむ" }));
            await user.click(screen.getByRole("button", { name: "再試行" }));

            expect(onSaveNow).toHaveBeenCalledTimes(2);
        });

        it("自動保存だけで保存するので、「保存」のボタンと自動保存のスイッチを表示しないこと", () => {
            renderMenu();

            expect(screen.queryByRole("button", { name: "保存" })).not.toBeInTheDocument();
            expect(screen.queryByRole("switch")).not.toBeInTheDocument();
        });

        it("エクスポートからPDFを選ぶと、プレビューの設定で表示中の職務経歴書をPDFで出力し、メニューを閉じること", async () => {
            const pdfSettings: PdfSettings = { ...DEFAULT_RESUME_PDF_SETTINGS, layout: "simple" };
            const { user } = renderMenu({ pdfSettings });

            await user.click(screen.getByRole("button", { name: "エクスポート" }));
            await user.click(screen.getByRole("menuitem", { name: "PDFでエクスポート" }));

            expect(hookState.exportMutate).toHaveBeenCalledExactlyOnceWith({
                resumeId: "resume-1",
                format: "pdf",
                pdfSettings,
            });
            expect(screen.queryByRole("menu")).not.toBeInTheDocument();
        });

        it("書類を横に表示しているときは「プレビュー」を表示せず、表示していないときは押すと開くこと", async () => {
            const { unmount } = renderMenu();
            expect(screen.queryByRole("button", { name: "プレビュー" })).not.toBeInTheDocument();
            unmount();

            const onPreviewOpen = vi.fn();
            const { user } = renderMenu({ onPreviewOpen });
            await user.click(screen.getByRole("button", { name: "プレビュー" }));

            expect(onPreviewOpen).toHaveBeenCalledTimes(1);
        });

        it("エクスポートからMarkdownを選ぶと、表示中の職務経歴書をMarkdownで出力し、メニューを閉じること", async () => {
            const { user } = renderMenu();

            await user.click(screen.getByRole("button", { name: "エクスポート" }));
            await user.click(screen.getByRole("menuitem", { name: "Markdownでエクスポート" }));

            expect(hookState.exportMutate).toHaveBeenCalledWith({ resumeId: "resume-1", format: "markdown" });
            expect(screen.queryByRole("menu")).not.toBeInTheDocument();
        });

        it("職務経歴書が読み込まれていないときは、エクスポートを選んでも何もしないこと", async () => {
            const { user } = renderMenu();
            act(() => useResumeStore.getState().clearResume());

            await user.click(screen.getByRole("button", { name: "エクスポート" }));
            await user.click(screen.getByRole("menuitem", { name: "PDFでエクスポート" }));
            await user.click(screen.getByRole("button", { name: "エクスポート" }));
            await user.click(screen.getByRole("menuitem", { name: "Markdownでエクスポート" }));

            expect(hookState.exportMutate).not.toHaveBeenCalled();
        });

        it("エクスポートの処理中は、エクスポートボタンを押せないこと", () => {
            hookState.exportPending = true;

            renderMenu();

            expect(screen.getByRole("button", { name: "エクスポート" })).toBeDisabled();
        });

        it("エクスポートで職務経歴書が見つからなかったときは、エラー内容を持って一覧へ移ること", () => {
            renderMenu();

            act(() => hookState.exportOptions?.onResumeNotFound?.({ message: "見つかりません", errors: {} }));

            expect(
                screen.getByText('一覧画面:{"errorResponse":{"message":"見つかりません","errors":{}}}'),
            ).toBeInTheDocument();
        });

        it("削除を押すと職務経歴書名を添えて確認し、「はい」で削除して、成功したら一覧へ移ること", async () => {
            const { user } = renderMenu();

            await user.click(screen.getByRole("button", { name: "職務経歴書を削除" }));
            const dialog = screen.getByRole("dialog");
            expect(dialog).toHaveTextContent("「Alpha Resume」を削除しますか？この操作は取り消せません。");
            await user.click(within(dialog).getByRole("button", { name: "はい" }));

            expect(hookState.deleteMutate).toHaveBeenCalledWith("resume-1", expect.anything());
            expect(screen.queryByText(/一覧画面/)).not.toBeInTheDocument();
            act(() => hookState.deleteMutate.mock.calls[0][1].onSuccess());
            expect(screen.getByText("一覧画面:null")).toBeInTheDocument();
        });

        it("削除の確認で「いいえ」を選ぶと、削除しないこと", async () => {
            const { user } = renderMenu();

            await user.click(screen.getByRole("button", { name: "職務経歴書を削除" }));
            await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "いいえ" }));

            expect(hookState.deleteMutate).not.toHaveBeenCalled();
            expect(screen.queryByText(/一覧画面/)).not.toBeInTheDocument();
        });

        it("削除の処理中は、削除ボタンを押せないこと", () => {
            hookState.deletePending = true;

            renderMenu();

            expect(screen.getByRole("button", { name: "職務経歴書を削除" })).toBeDisabled();
        });

        it("折りたたむと展開ボタンだけを出し、展開すると元のメニューに戻すこと", async () => {
            const { user } = renderMenu();

            await user.click(screen.getByRole("button", { name: "メニューを折りたたむ" }));

            expect(screen.getByRole("button", { name: "メニューを展開" })).toBeInTheDocument();
            expect(screen.queryByRole("button", { name: "エクスポート" })).not.toBeInTheDocument();

            await user.click(screen.getByRole("button", { name: "メニューを展開" }));

            expect(screen.getByRole("button", { name: "エクスポート" })).toBeInTheDocument();
        });
    });

    describe("スマホ幅", () => {
        beforeEach(() => {
            mockMobile(true);
        });

        it("背景の不透明度を95%にすること", () => {
            const { menu } = renderMenu();

            expect(backgroundAlpha(menu)).toBe(0.95);
        });

        it("削除とエクスポートの名前と、保存の状態を文字で表示すること", () => {
            renderMenu();

            for (const name of ["削除", "エクスポート"]) {
                expect(screen.getByText(name)).toBeVisible();
            }
            expect(screen.getByRole("status")).toHaveTextContent(/^保存済み最終保存 /);
        });

        it("自動保存だけで保存するので、「保存」のボタンと自動保存のスイッチを表示しないこと", () => {
            renderMenu();

            expect(screen.queryByRole("button", { name: "保存" })).not.toBeInTheDocument();
            expect(screen.queryByRole("switch")).not.toBeInTheDocument();
        });

        it("保存に失敗したときは、「再試行」を押せること", async () => {
            const { user, onSaveNow } = renderMenu();
            failToSave();

            await user.click(screen.getByRole("button", { name: "再試行" }));

            expect(onSaveNow).toHaveBeenCalledTimes(1);
        });

        it("アイコンのボタンで、プレビューとエクスポートと削除を操作できること", async () => {
            const onPreviewOpen = vi.fn();
            const { user } = renderMenu({ onPreviewOpen });

            await user.click(screen.getByRole("button", { name: "プレビュー" }));
            expect(onPreviewOpen).toHaveBeenCalledTimes(1);

            await user.click(screen.getByRole("button", { name: "エクスポート" }));
            await user.click(screen.getByRole("menuitem", { name: "Markdownでエクスポート" }));
            expect(hookState.exportMutate).toHaveBeenCalledWith({ resumeId: "resume-1", format: "markdown" });

            await user.click(screen.getByRole("button", { name: "エクスポート" }));
            await user.click(screen.getByRole("menuitem", { name: "PDFでエクスポート" }));
            expect(hookState.exportMutate).toHaveBeenCalledWith({ resumeId: "resume-1", format: "pdf" });

            await user.click(screen.getByRole("button", { name: "職務経歴書を削除" }));
            const dialog = screen.getByRole("dialog");
            expect(dialog).toHaveTextContent("「Alpha Resume」を削除しますか？この操作は取り消せません。");
            await user.click(within(dialog).getByRole("button", { name: "はい" }));
            expect(hookState.deleteMutate).toHaveBeenCalledWith("resume-1", expect.anything());
        });

        it("処理中は、対応するボタンを押せないこと", () => {
            hookState.deletePending = true;
            hookState.exportPending = true;

            renderMenu();

            expect(screen.getByRole("button", { name: "エクスポート" })).toBeDisabled();
            expect(screen.getByRole("button", { name: "職務経歴書を削除" })).toBeDisabled();
        });
    });
});
