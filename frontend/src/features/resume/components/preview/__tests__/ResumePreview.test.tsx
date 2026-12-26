import { vi } from "vitest";

vi.mock("@/features/resume/utils/documentFont", () => ({
    getDocumentFontFamily: (fontFamily: string) => `"${fontFamily}"`,
    registerDocumentFont: vi.fn(() => Promise.resolve()),
}));

import { act, screen, within } from "@testing-library/react";
import { useState } from "react";

import type { Resume } from "@/features/resume";
import { DEFAULT_RESUME_PDF_SETTINGS, registerDocumentFont, ResumePreview } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";
import { renderWithProviders, resetStoresAndMocks } from "@/test";

import { cloneResume } from "../../__tests__/resumeTestData";

const PAGE_WIDTH_PX = (210 / 25.4) * 96;
const COLUMN_WIDTH_PX = (188 / 25.4) * 96;

let fonts: EventTarget;
let paperScrollWidth: number;

const twoCompanies = (): Resume => {
    const [project] = cloneResume().projects;
    return cloneResume({ projects: [project!, { ...project!, id: "project-2", companyName: "Company B" }] });
};

/** 書類は Shadow DOM の中にあるので、screen では探せない */
const pages = (): HTMLElement[] => {
    const host = [...screen.getByRole("region", { name: "書類" }).querySelectorAll("*")].find((e) => e.shadowRoot);
    return host ? [...host.shadowRoot!.querySelectorAll<HTMLElement>(".page")] : [];
};

const pageNumbers = () => pages().map((page) => page.querySelector(".page-number")?.textContent);

const Preview = ({
    resume,
    nextResume,
    onSettingsChange,
}: {
    resume: Resume;
    nextResume: Resume;
    onSettingsChange: (settings: PdfSettings) => void;
}) => {
    const [current, setCurrent] = useState(resume);
    const [settings, setSettings] = useState(DEFAULT_RESUME_PDF_SETTINGS);
    return (
        <>
            <button onClick={() => setCurrent(nextResume)}>内容を変更</button>
            <ResumePreview
                titleId="preview-title"
                resume={current}
                settings={settings}
                isSettingsEditable
                onSettingsChange={(next) => {
                    setSettings(next);
                    onSettingsChange(next);
                }}
            />
        </>
    );
};

const renderPreview = ({
    resume = cloneResume(),
    nextResume = resume,
}: { resume?: Resume; nextResume?: Resume } = {}) => {
    const onSettingsChange = vi.fn<(settings: PdfSettings) => void>();
    const utils = renderWithProviders(
        <Preview resume={resume} nextResume={nextResume} onSettingsChange={onSettingsChange} />,
    );
    return { ...utils, onSettingsChange };
};

const openSettings = async (user: ReturnType<typeof renderPreview>["user"]) => {
    await user.click(screen.getByRole("button", { name: "PDFの設定" }));
    return screen.getByRole("group", { name: "PDFの設定" });
};

describe("ResumePreview", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(registerDocumentFont).mockResolvedValue(undefined);
        fonts = new EventTarget();
        // happy-dom には、フォントの読み込みの状態も、段組みの計算も無い
        Object.defineProperty(document, "fonts", { configurable: true, value: fonts });
        paperScrollWidth = 0;
        vi.spyOn(HTMLElement.prototype, "clientWidth", "get").mockReturnValue(COLUMN_WIDTH_PX);
        vi.spyOn(HTMLElement.prototype, "scrollWidth", "get").mockImplementation(() => paperScrollWidth);
    });

    afterEach(() => {
        vi.unstubAllGlobals();
    });

    describe("書類", () => {
        it("職務経歴書の内容を表示し、変更した内容を反映すること", async () => {
            const { user } = renderPreview({ nextResume: cloneResume({ lastName: "Suzuki" }) });
            expect(pages()[0]).toHaveTextContent("氏名：Yamada Taro");

            await user.click(screen.getByRole("button", { name: "内容を変更" }));

            expect(pages()[0]).toHaveTextContent("氏名：Suzuki Taro");
        });

        it("段組みの幅からページの数を計算し、ページ番号を付けること", () => {
            // 10段の幅。最後の段の右には、段の間の余白が無い
            paperScrollWidth = PAGE_WIDTH_PX * 10 - (22 / 25.4) * 96;

            renderPreview();

            expect(pageNumbers()).toEqual(Array.from({ length: 10 }, (_, index) => `${index + 1} / 10`));
        });

        it("書類が画面に表示されていなくて幅が0の間は、1ページとして扱うこと", () => {
            vi.spyOn(HTMLElement.prototype, "clientWidth", "get").mockReturnValue(0);

            renderPreview();

            expect(pageNumbers()).toEqual(["1 / 1"]);
        });

        it("フォントを読み込んで文字の幅が変わったら、ページの数を計算し直すこと", () => {
            renderPreview();
            expect(pageNumbers()).toEqual(["1 / 1"]);

            paperScrollWidth = PAGE_WIDTH_PX * 2;
            act(() => fonts.dispatchEvent(new Event("loadingdone")));

            expect(pageNumbers()).toEqual(["1 / 2", "2 / 2"]);
        });

        it("画面の表示倍率が変わっても、書類の配置は倍率1で決めること", () => {
            vi.stubGlobal("devicePixelRatio", 1.5);
            const queries = new Map<string, EventTarget>();
            vi.spyOn(window, "matchMedia").mockImplementation((media) => {
                const query = Object.assign(new EventTarget(), { matches: false, media });
                queries.set(media, query);
                return query as unknown as MediaQueryList;
            });
            const zooms = () =>
                pages().map((page) => Number(page.style.getPropertyValue("zoom")) * window.devicePixelRatio);
            renderPreview({ resume: twoCompanies() });
            expect(zooms()).toEqual([1, 1]);

            vi.stubGlobal("devicePixelRatio", 1.25);
            act(() => queries.get("(resolution: 1.5dppx)")!.dispatchEvent(new Event("change")));

            expect(zooms()).toEqual([1, 1]);
        });

        it("会社ごとに改ページするときだけ、2社目を次のページに表示すること", async () => {
            const { user } = renderPreview({ resume: twoCompanies() });
            expect(pages()).toHaveLength(2);
            expect(pages()[0]).not.toHaveTextContent("勤務先：Company B");
            expect(pages()[1]).toHaveTextContent("勤務先：Company B");

            const settings = await openSettings(user);
            await user.click(within(settings).getByRole("checkbox", { name: "会社ごとに改ページする" }));

            expect(pages()).toHaveLength(1);
            expect(pages()[0]).toHaveTextContent("勤務先：Company B");
        });

        it("設定の読み込みが終わるまでは、書類を表示せず、設定を開けないこと", () => {
            renderWithProviders(
                <ResumePreview
                    titleId="preview-title"
                    resume={cloneResume()}
                    settings={null}
                    isSettingsEditable={false}
                    onSettingsChange={vi.fn()}
                />,
            );

            expect(pages()).toHaveLength(0);
            expect(screen.getByRole("button", { name: "PDFの設定" })).toBeDisabled();
        });
    });

    describe("PDFの設定", () => {
        it("ボタンを押すと開き、もう一度押すと閉じること", async () => {
            const { user } = renderPreview();
            expect(screen.queryByRole("group", { name: "PDFの設定" })).not.toBeInTheDocument();

            await openSettings(user);
            await user.click(screen.getByRole("button", { name: "PDFの設定" }));

            expect(screen.queryByRole("group", { name: "PDFの設定" })).not.toBeInTheDocument();
        });

        it("レイアウトとフォントを選ぶと、書類に反映すること", async () => {
            const { user, onSettingsChange } = renderPreview();
            const settings = await openSettings(user);

            await user.click(within(settings).getByRole("combobox", { name: "レイアウト" }));
            await user.click(screen.getByRole("option", { name: "シンプル（見出し形式）" }));
            await user.click(within(settings).getByRole("combobox", { name: "フォント" }));
            await user.click(screen.getByRole("option", { name: "明朝系（Noto Serif JP）" }));

            expect(onSettingsChange).toHaveBeenLastCalledWith({
                ...DEFAULT_RESUME_PDF_SETTINGS,
                layout: "simple",
                fontFamily: "NotoSerifJP",
            });
            expect(pages()[0]?.querySelector(".simple-project")).toHaveTextContent("Project A");
            expect(registerDocumentFont).toHaveBeenLastCalledWith("NotoSerifJP");
        });

        it.each([
            { label: "タイトルの文字サイズ", key: "title" },
            { label: "日付の文字サイズ", key: "date" },
            { label: "氏名の文字サイズ", key: "fullName" },
            { label: "見出しの文字サイズ", key: "sectionHeading" },
        ])(
            "$label は、候補に無い大きさも入力でき、数でない入力は、反映せずに欄を元の値に戻すこと",
            async ({ label, key }) => {
                const { user, onSettingsChange } = renderPreview();
                const settings = await openSettings(user);
                const input = within(settings).getByRole("combobox", { name: label });

                await user.clear(input);
                await user.type(input, "あ");
                await user.tab();
                expect(onSettingsChange).not.toHaveBeenCalled();
                expect(input).toHaveValue(
                    String(DEFAULT_RESUME_PDF_SETTINGS.fontSizes[key as keyof PdfSettings["fontSizes"]]),
                );

                await user.clear(input);
                await user.type(input, "13");
                await user.tab();

                expect(input).toHaveValue("13");
                expect(onSettingsChange).toHaveBeenLastCalledWith({
                    ...DEFAULT_RESUME_PDF_SETTINGS,
                    fontSizes: { ...DEFAULT_RESUME_PDF_SETTINGS.fontSizes, [key]: 13 },
                });
            },
        );

        it("表ヘッダー色は、カラーコードが6桁になってから反映し、RGB でも変更できること", async () => {
            const { user, onSettingsChange } = renderPreview();
            const settings = await openSettings(user);
            await user.click(within(settings).getByRole("button", { name: "表ヘッダー色を選択" }));
            const dialog = screen.getByRole("dialog", { name: "表ヘッダー色" });
            const colorCode = within(dialog).getByRole("textbox", { name: "カラーコード" });

            await user.clear(colorCode);
            await user.type(colorCode, "FF00");
            expect(onSettingsChange).not.toHaveBeenCalled();
            expect(colorCode).toHaveValue("ff00");

            await user.type(colorCode, "00");
            expect(onSettingsChange).toHaveBeenLastCalledWith({
                ...DEFAULT_RESUME_PDF_SETTINGS,
                tableHeaderColor: { hex: "ff0000" },
            });

            await user.type(within(dialog).getByRole("spinbutton", { name: "G" }), "9");
            expect(onSettingsChange).toHaveBeenLastCalledWith({
                ...DEFAULT_RESUME_PDF_SETTINGS,
                tableHeaderColor: { hex: "ff0900" },
            });
            expect(colorCode).toHaveValue("ff0900");
        });

        it("「設定値リセット」を押すと、すべての設定を初期値に戻すこと", async () => {
            const { user, onSettingsChange } = renderPreview();
            const settings = await openSettings(user);
            await user.click(within(settings).getByRole("checkbox", { name: "会社ごとに改ページする" }));

            await user.click(within(settings).getByRole("button", { name: "設定値リセット" }));

            expect(onSettingsChange).toHaveBeenLastCalledWith(DEFAULT_RESUME_PDF_SETTINGS);
        });
    });
});
