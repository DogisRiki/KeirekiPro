import { Box } from "@mui/material";
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";

import type { DocumentPart, ResumeDocument } from "@/features/resume";
import {
    buildResumeDocumentCss,
    buildResumePdfSettingsPayload,
    getDocumentFontFamily,
    registerDocumentFont,
    ResumeDocumentBody,
} from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";

const PX_PER_MM = 96 / 25.4;
const PAGE_WIDTH = 210 * PX_PER_MM;
const PAGE_HEIGHT = 297 * PX_PER_MM;

/**
 * 用紙の余白は、PDF のひな形の @page と同じにする。2ページ目からは、上の余白が 5.9pt 広い。
 * .paper は CSS の段組みで、1段が1ページの本文になる。段は横に並ぶので、ページごとに横にずらして1段だけを見せる
 */
const buildPageCss = (fontFamily: string): string => `
.page {
    position: relative;
    width: 210mm;
    height: 297mm;
    background: #fff;
    box-shadow: 0 1px 4px rgba(0, 0, 0, 0.35);
    transform-origin: 0 0;
}

.page-content {
    position: absolute;
    top: 9mm;
    left: 11mm;
    width: 188mm;
    height: calc(297mm - 22mm);
    overflow: hidden;
}

.page-number {
    position: absolute;
    right: 0;
    bottom: 4.5mm;
    left: 0;
    color: #000;
    font-family: ${fontFamily};
    font-size: 9px;
    line-height: 1.4;
    text-align: center;
}

.paper {
    position: absolute;
    top: 5.9pt;
    width: 188mm;
    height: calc(297mm - 22mm - 5.9pt);
    column-width: 188mm;
    column-gap: 22mm;
    column-fill: auto;
}

.paper > .header {
    margin-top: -5.9pt;
}

.paper.continued > .section:first-child {
    margin-top: 0;
}

/* PDF では、表が次のページに続くと見出しの行を繰り返す。段組みでは、この指定が無いと繰り返さない */
.sub-table thead {
    break-inside: avoid;
}
`;

/**
 * 会社ごとに改ページするときは、改ページする位置で書類を分ける。
 * 段組みの中で必ず改ページする指定(break-before)が、Firefox では効かないためである
 */
const splitDocument = ({ companies }: ResumeDocument, companyPageBreak: boolean): DocumentPart[] => {
    const count = companies.length;
    if (!companyPageBreak || count < 2) {
        return [{ companies: { from: 0, to: count }, isFirst: true, isLast: true }];
    }
    return companies.map((_, index) => ({
        companies: { from: index, to: index + 1 },
        isFirst: index === 0,
        isLast: index === count - 1,
    }));
};

// 段の間の余白を含む1ページの幅は 210mm になる。最後の段の右には段の間の余白が無いので、割り切れない
const countPages = ({ scrollWidth, clientWidth }: HTMLElement): number =>
    // 画面に表示されていない間は、幅が0になる
    clientWidth === 0 ? 1 : Math.max(1, Math.round(scrollWidth / (clientWidth * (210 / 188))));

const useDevicePixelRatio = (): number => {
    const [ratio, setRatio] = useState(window.devicePixelRatio);

    useEffect(() => {
        const query = window.matchMedia(`(resolution: ${ratio}dppx)`);
        const update = () => setRatio(window.devicePixelRatio);
        query.addEventListener("change", update);
        return () => query.removeEventListener("change", update);
    }, [ratio]);

    return ratio;
};

interface ResumePagesProps {
    resumeDocument: ResumeDocument;
    settings: PdfSettings;
}

/** 書類を、PDF と同じ A4 のページに分けて、表示する場所の幅に合わせた大きさで表示する */
export const ResumePages = ({ resumeDocument, settings }: ResumePagesProps) => {
    // 画面の CSS と書類の CSS が互いに影響しないように、書類は Shadow DOM の中に表示する
    const [shadowRoot, setShadowRoot] = useState<ShadowRoot | null>(null);
    const [width, setWidth] = useState(0);
    const [pageCounts, setPageCounts] = useState<number[]>([]);
    const papersRef = useRef<(HTMLElement | null)[]>([]);

    const hostRef = useCallback((host: HTMLElement | null) => {
        if (!host) return;
        setShadowRoot(host.shadowRoot ?? host.attachShadow({ mode: "open" }));
        const observer = new ResizeObserver(() => setWidth(host.clientWidth));
        observer.observe(host);
        return () => observer.disconnect();
    }, []);

    const { fontFamily, fontSizes, tableHeaderColor, companyPageBreak } = buildResumePdfSettingsPayload(settings);

    useEffect(() => {
        void registerDocumentFont(fontFamily);
    }, [fontFamily]);

    const documentFontFamily = getDocumentFontFamily(fontFamily);
    const documentCss = buildResumeDocumentCss({
        fontFamily: documentFontFamily,
        fontSizes,
        tableHeaderColor: `#${tableHeaderColor.hex}`,
    });
    const css = documentCss + buildPageCss(documentFontFamily);

    const parts = useMemo(() => splitDocument(resumeDocument, companyPageBreak), [resumeDocument, companyPageBreak]);

    const measure = useCallback(() => {
        const next = papersRef.current.filter((paper) => paper !== null).map(countPages);
        setPageCounts((current) => (current.join() === next.join() ? current : next));
    }, []);

    useLayoutEffect(measure);

    // フォントを読み込むと文字の幅が変わり、ページの数が変わる
    useEffect(() => {
        document.fonts.addEventListener("loadingdone", measure);
        return () => document.fonts.removeEventListener("loadingdone", measure);
    }, [measure]);

    const scale = width / PAGE_WIDTH;
    // ブラウザは、罫線の太さを画面の点の数に切り捨ててから配置を決めるので、画面の表示倍率によってページの切れ目が変わる。
    // 倍率を打ち消して、PDF と同じ倍率1で配置を決め、見た目の大きさだけを transform で変える
    const pixelRatio = useDevicePixelRatio();
    const zoom = 1 / pixelRatio;
    const pages = parts.flatMap((part, partIndex) =>
        Array.from({ length: pageCounts[partIndex] ?? 1 }, (_, pageIndex) => ({ part, partIndex, pageIndex })),
    );

    return (
        <Box ref={hostRef}>
            {shadowRoot &&
                createPortal(
                    <>
                        <style>{css}</style>
                        {pages.map(({ part, partIndex, pageIndex }, index) => (
                            <div
                                key={`${partIndex}-${pageIndex}`}
                                // どのページにも書類の全体が入っているので、読み上げは先頭のページだけにする
                                aria-hidden={pageIndex > 0}
                                style={{
                                    height: PAGE_HEIGHT * scale,
                                    marginBottom: index < pages.length - 1 ? 16 : 0,
                                }}
                            >
                                <div className="page" style={{ zoom, transform: `scale(${scale * pixelRatio})` }}>
                                    <div className="page-content">
                                        <div
                                            ref={
                                                pageIndex === 0
                                                    ? (paper) => {
                                                          papersRef.current[partIndex] = paper;
                                                      }
                                                    : undefined
                                            }
                                            className={`paper layout-${settings.layout}${part.isFirst ? "" : " continued"}`}
                                            style={{ left: -PAGE_WIDTH * pageIndex }}
                                        >
                                            <ResumeDocumentBody
                                                resumeDocument={resumeDocument}
                                                settings={settings}
                                                part={part}
                                            />
                                        </div>
                                    </div>
                                    <div className="page-number">
                                        {index + 1} / {pages.length}
                                    </div>
                                </div>
                            </div>
                        ))}
                    </>,
                    shadowRoot,
                )}
        </Box>
    );
};
