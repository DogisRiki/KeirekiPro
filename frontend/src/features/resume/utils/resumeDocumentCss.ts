import type { FontSizes } from "@/lib/api/generated/keirekiProAPI.schemas";

interface ResumeDocumentStyle {
    fontFamily: string;
    fontSizes: FontSizes;
    /** #rrggbb */
    tableHeaderColor: string;
}

/**
 * 書類の見た目。backend の PDF のひな形(backend/internal/resume/templates/resume.html.tmpl)の CSS と同じ内容にする。
 * ひな形の body は、この CSS では .paper になる。用紙の大きさと余白は ResumePages が決める
 */
export const buildResumeDocumentCss = ({ fontFamily, fontSizes, tableHeaderColor }: ResumeDocumentStyle): string => `
* {
    box-sizing: border-box;
}

.paper {
    font-family: ${fontFamily};
    color: #000;
    font-size: 10.4px;
    line-height: 1.4;
    word-break: break-all;
    overflow-wrap: break-word;
    font-variant-ligatures: none;
}

.header {
    margin-bottom: 8px;
    position: relative;
}

.document-title {
    text-align: center;
    font-size: ${fontSizes.title}px;
    font-weight: 700;
    letter-spacing: 0.55em;
    margin: 0 0 7px;
    line-height: 1.2;
}

.header-meta {
    text-align: right;
    font-size: ${fontSizes.date}px;
    line-height: 1.35;
    margin-top: 0;
}

.header-name-label {
    display: inline-block;
    border-bottom: 1px solid #000;
    padding: 0 2px 1px;
    font-size: ${fontSizes.fullName}px;
}

.section {
    margin-top: 8px;
}

.section:last-child {
    margin-bottom: 0;
}

.section-title {
    font-size: ${fontSizes.sectionHeading}px;
    font-weight: 700;
    margin: 0 0 3px;
    line-height: 1.25;
    break-after: avoid;
}

.section-title::before {
    content: "■";
}

.summary-text {
    margin: 0 0 6px;
    white-space: pre-line;
}

.skill-table {
    width: 100%;
    border-collapse: collapse;
    table-layout: fixed;
    margin: 0 0 6px;
}

.skill-table th,
.skill-table td {
    border: 1px solid #000;
    padding: 2.5px 5px;
    vertical-align: top;
    line-height: 1.45;
}

.skill-table th {
    width: 152px;
    background-color: ${tableHeaderColor};
    font-weight: 400;
    text-align: left;
    white-space: nowrap;
}

.skill {
    display: inline-block;
    margin-right: 6px;
}

.career-list {
    width: 100%;
    border-collapse: collapse;
    margin: 0 0 6px;
    table-layout: fixed;
}

.career-list td {
    border: none;
    padding: 0 8px 1px 0;
    font-size: 10.4px;
    line-height: 1.35;
    vertical-align: top;
}

.career-list .career-period {
    width: 185px;
    white-space: nowrap;
    box-sizing: content-box;
}

.company-section {
    page-break-inside: auto;
}

.company-page-break {
    page-break-before: always;
}

.company-gap {
    margin-top: 10px;
}

.company-title {
    font-weight: 700;
    font-size: 11px;
    line-height: 1.35;
    margin: 0 0 2px;
    break-after: avoid;
}

.work-table {
    width: 100%;
    border-collapse: collapse;
    table-layout: fixed;
    margin: 0 0 6px;
    page-break-inside: auto;
}

.work-table th,
.work-table td {
    border: 1px solid #000;
    padding: 2.5px 4.5px;
    vertical-align: top;
}

.work-table thead {
    display: table-row-group;
}

.work-table thead tr {
    break-inside: avoid;
    break-after: avoid;
}

.work-table th {
    background-color: ${tableHeaderColor};
    text-align: center;
    font-weight: 400;
    line-height: 1.2;
}

.period-col {
    width: 87px;
}

.content-col {
    width: 400.33px;
}

.tech-col {
    width: auto;
}

.period-cell {
    text-align: center;
    line-height: 1.7;
    white-space: normal;
    break-inside: avoid;
}

.period-cell .period-part {
    display: block;
}

.content-cell {
    line-height: 1.4;
}

.tech-cell {
    line-height: 1.34;
    font-size: 9.8px;
}

.project-block {
    margin: 0;
}

.project-heading {
    font-weight: 700;
    margin: 0 0 5px;
    line-height: 1.3;
    break-after: avoid;
}

.project-name {
    font-weight: 700;
    margin: 0 0 7px;
    line-height: 1.3;
    break-after: avoid;
}

.field-block {
    margin: 0 0 7px;
}

.field-label {
    display: block;
    margin: 0;
}

.field-text {
    margin: 0;
    white-space: pre-line;
}

.achievement-list {
    list-style: none;
    margin: 0;
    padding: 0;
}

.achievement-list li {
    margin: 0 0 1px;
    padding: 0;
    text-indent: 0;
}

.tech-section {
    margin: 0 0 7px;
}

.tech-section-title {
    font-weight: 700;
    margin: 0 0 1px;
    line-height: 1.3;
}

.tech-line {
    margin: 0;
    line-height: 1.34;
}

.sub-table {
    width: 100%;
    border-collapse: collapse;
    table-layout: fixed;
    margin-top: 2px;
}

.sub-table th,
.sub-table td {
    border: 1px solid #000;
    padding: 3px 5px;
    vertical-align: top;
    font-size: 10.4px;
    line-height: 1.35;
}

.sub-table th {
    background-color: ${tableHeaderColor};
    text-align: center;
    font-weight: 400;
}

.cert-date-col {
    width: 22%;
}

.portfolio-title,
.pr-title {
    font-weight: 700;
    margin: 0 0 3px;
}

.portfolio-box {
    border: 1px solid #000;
    padding: 4px 5px;
    margin-bottom: 6px;
    page-break-inside: avoid;
}

.pr-section {
    border: 1px solid #000;
    padding: 4px 5px;
    margin-bottom: 6px;
    page-break-inside: auto;
}

.portfolio-box p,
.pr-section p {
    margin: 0 0 3px;
    white-space: pre-line;
    line-height: 1.4;
}

.sns-list {
    margin: 0;
    padding: 0;
}

.sns-item {
    margin: 0 0 1px;
    line-height: 1.35;
    padding-top: 5.9pt;
}

.sns-bullet {
    display: inline;
    font-size: 10.4px;
    line-height: 1;
}

.tech-names {
    word-break: normal;
    overflow-wrap: anywhere;
}

.process-names {
    word-break: keep-all;
    overflow-wrap: anywhere;
}

.layout-simple .section {
    margin-top: 13px;
}

.layout-simple .section-title {
    border-bottom: 1.5px solid #000;
    padding-bottom: 2px;
    margin-bottom: 5px;
}

.layout-simple .section-title::before {
    content: "";
}

.layout-simple .skill-table th,
.layout-simple .skill-table td,
.layout-simple .sub-table th,
.layout-simple .sub-table td {
    border: none;
    border-bottom: 1px solid #ccc;
}

.layout-simple .skill-table th {
    background: none;
    font-weight: 700;
}

.layout-simple .company-title {
    background-color: ${tableHeaderColor};
    padding: 3px 6px;
    margin: 0 0 6px;
}

.layout-simple .portfolio-box,
.layout-simple .pr-section {
    border: none;
    padding: 0;
    margin-bottom: 8px;
}

.simple-project {
    margin: 0 0 12px;
    padding: 0 6px;
}

.simple-project-heading {
    display: flex;
    justify-content: space-between;
    gap: 16px;
    font-weight: 700;
    margin: 0 0 3px;
    break-after: avoid;
}

.simple-project-period {
    font-weight: 400;
    white-space: nowrap;
}

.simple-project-overview {
    margin: 0 0 3px;
    white-space: pre-line;
}

.simple-project-fields {
    display: grid;
    grid-template-columns: 76px 1fr;
    row-gap: 2px;
    margin: 0;
}

.simple-project-fields dt {
    color: #444;
}

.simple-project-fields dd {
    margin: 0;
    white-space: pre-line;
}

.layout-compact .section {
    margin-top: 6px;
}

.layout-compact .period-col {
    width: 76px;
}

.layout-compact .portfolio-box,
.layout-compact .pr-section {
    margin-bottom: 3px;
    padding: 2.5px 5px;
}

.compact-content-cell p {
    margin: 0 0 1px;
    white-space: pre-line;
    line-height: 1.35;
}

.compact-content-cell .project-name {
    margin: 0 0 1px;
}

.compact-label {
    font-weight: 700;
}

.paper>*:last-child,
.section:last-child,
.pr-section:last-child,
.pr-section:last-child p:last-child {
    margin-bottom: 0;
}
`;
