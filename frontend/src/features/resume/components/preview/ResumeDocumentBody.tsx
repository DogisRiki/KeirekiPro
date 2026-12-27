import { Fragment, memo } from "react";

import type { DocumentProject, ResumeDocument } from "@/features/resume";
import type { PdfSettings } from "@/lib/api/generated/keirekiProAPI.schemas";

/** 会社ごとに改ページするときは、会社ごとに分ける */
export interface DocumentPart {
    companies: { from: number; to: number };
    isFirst: boolean;
    isLast: boolean;
}

interface ResumeDocumentBodyProps {
    resumeDocument: ResumeDocument;
    settings: Pick<PdfSettings, "layout" | "companyPageBreak">;
    part?: DocumentPart;
}

const isFilled = (text: string): boolean => text.trim() !== "";

const joinTechValues = ({ techSections }: DocumentProject): string =>
    techSections.flatMap(({ lines }) => lines.map(({ value }) => value)).join("、");

const StandardProject = ({ project }: { project: DocumentProject }) => (
    <tr>
        <PeriodCell project={project} />
        <td className="content-cell">
            <div className="project-block">
                <div className="project-heading">【プロジェクト内容】</div>
                <div className="project-name">{project.name}</div>
                {isFilled(project.overview) && (
                    <div className="field-block">
                        <span className="field-label">プロジェクト概要：</span>
                        <p className="field-text">{project.overview}</p>
                    </div>
                )}
                {isFilled(project.url) && (
                    <div className="field-block">
                        <span className="field-label">URL：</span>
                        <p className="field-text">{project.url}</p>
                    </div>
                )}
                {isFilled(project.teamComp) && (
                    <div className="field-block">
                        <span className="field-label">チーム構成：</span>
                        <p className="field-text">{project.teamComp}</p>
                    </div>
                )}
                {isFilled(project.scale) && (
                    <div className="field-block">
                        <span className="field-label">規模：</span>
                        <p className="field-text">{project.scale}</p>
                    </div>
                )}
                {isFilled(project.role) && (
                    <div className="field-block">
                        <span className="field-label">役割：</span>
                        <p className="field-text">{project.role}</p>
                    </div>
                )}
                {project.achievements.length > 0 && (
                    <div className="field-block">
                        <span className="field-label">主な成果：</span>
                        <ul className="achievement-list">
                            {project.achievements.map((line, index) => (
                                <li key={index}>{line}</li>
                            ))}
                        </ul>
                    </div>
                )}
                {project.process !== "" && (
                    <div className="field-block">
                        <span className="field-label">【作業工程】</span>
                        <p className="field-text process-names">{project.process}</p>
                    </div>
                )}
            </div>
        </td>
        <td className="tech-cell">
            {project.techSections.length > 0 && (
                <div>
                    {project.techSections.map(({ title, lines }) => (
                        <div key={title} className="tech-section">
                            <div className="tech-section-title">
                                【<span>{title}</span>】
                            </div>
                            {lines.map(({ label, value }) => (
                                <p key={label} className="tech-line tech-names">
                                    <span>{label}</span>：<span>{value}</span>
                                </p>
                            ))}
                        </div>
                    ))}
                </div>
            )}
        </td>
    </tr>
);

const CompactProject = ({ project }: { project: DocumentProject }) => (
    <tr>
        <PeriodCell project={project} />
        <td className="compact-content-cell">
            <div className="project-name">{project.name}</div>
            {isFilled(project.overview) && <p>{project.overview}</p>}
            {isFilled(project.url) && (
                <p>
                    <span className="compact-label">URL：</span>
                    {project.url}
                </p>
            )}
            {isFilled(project.teamComp) && (
                <p>
                    <span className="compact-label">チーム構成：</span>
                    {project.teamComp}
                </p>
            )}
            {isFilled(project.scale) && (
                <p>
                    <span className="compact-label">規模：</span>
                    {project.scale}
                </p>
            )}
            {isFilled(project.role) && (
                <p>
                    <span className="compact-label">役割：</span>
                    {project.role}
                </p>
            )}
            {project.achievements.length > 0 && (
                <>
                    <p className="compact-label">主な成果：</p>
                    {project.achievements.map((line, index) => (
                        <p key={index}>{line}</p>
                    ))}
                </>
            )}
            {project.process !== "" && (
                <p className="process-names">
                    <span className="compact-label">作業工程：</span>
                    {project.process}
                </p>
            )}
            {project.techSections.length > 0 && (
                <p className="tech-names">
                    <span className="compact-label">技術：</span>
                    {joinTechValues(project)}
                </p>
            )}
        </td>
    </tr>
);

const SimpleProject = ({ project }: { project: DocumentProject }) => (
    <div className="simple-project">
        <div className="simple-project-heading">
            <span>{project.name}</span>{" "}
            <span className="simple-project-period">
                {project.periodStart} 〜 {project.periodEnd}
            </span>
        </div>
        {isFilled(project.overview) && <p className="simple-project-overview">{project.overview}</p>}
        <dl className="simple-project-fields">
            {isFilled(project.url) && (
                <>
                    <dt>URL</dt>
                    <dd>{project.url}</dd>
                </>
            )}
            {isFilled(project.teamComp) && (
                <>
                    <dt>チーム構成</dt>
                    <dd>{project.teamComp}</dd>
                </>
            )}
            {isFilled(project.scale) && (
                <>
                    <dt>規模</dt>
                    <dd>{project.scale}</dd>
                </>
            )}
            {isFilled(project.role) && (
                <>
                    <dt>役割</dt>
                    <dd>{project.role}</dd>
                </>
            )}
            {project.achievements.length > 0 && (
                <>
                    <dt>主な成果</dt>
                    <dd>
                        {project.achievements.map((line, index) => (
                            <div key={index}>{line}</div>
                        ))}
                    </dd>
                </>
            )}
            {project.process !== "" && (
                <>
                    <dt>作業工程</dt>
                    <dd className="process-names">{project.process}</dd>
                </>
            )}
            {project.techSections.length > 0 && (
                <>
                    <dt>技術</dt>
                    <dd className="tech-names">
                        {project.techSections.map(({ title, lines }) => (
                            <div key={title}>
                                {title}：{lines.map(({ value }) => value).join("、")}
                            </div>
                        ))}
                    </dd>
                </>
            )}
        </dl>
    </div>
);

// 要素の間の空白も PDF のひな形と同じにする
const PeriodCell = ({ project }: { project: DocumentProject }) => (
    <td className="period-cell">
        <span className="period-part">{project.periodStart}</span> <span className="period-part">～</span>{" "}
        <span className="period-part">{project.periodEnd}</span>
    </td>
);

const Projects = ({ projects, layout }: { projects: DocumentProject[]; layout: PdfSettings["layout"] }) => {
    if (layout === "simple") {
        return projects.map((project, index) => <SimpleProject key={index} project={project} />);
    }
    const isCompact = layout === "compact";
    const Project = isCompact ? CompactProject : StandardProject;
    return (
        <table className="work-table">
            <thead>
                <tr>
                    <th className="period-col">期間</th>
                    <th className={isCompact ? undefined : "content-col"}>業務内容</th>
                    {!isCompact && <th className="tech-col">技術スタック</th>}
                </tr>
            </thead>
            <tbody>
                {projects.map((project, index) => (
                    <Project key={index} project={project} />
                ))}
            </tbody>
        </table>
    );
};

const DocumentHead = ({ resumeDocument }: { resumeDocument: ResumeDocument }) => (
    <>
        <div className="header">
            <h1 className="document-title">職務経歴書</h1>
            <div className="header-meta">
                <div>{resumeDocument.asOfDate}</div>
                <div className="header-name-label">
                    氏名：<span>{resumeDocument.fullName}</span>
                </div>
            </div>
        </div>
        {isFilled(resumeDocument.summary) && (
            <div className="section">
                <div className="section-title">職務要約</div>
                <p className="summary-text">{resumeDocument.summary}</p>
            </div>
        )}
        {resumeDocument.conditions.length > 0 && (
            <div className="section">
                <div className="section-title">稼働条件</div>
                <table className="skill-table">
                    <tbody>
                        {resumeDocument.conditions.map(({ label, value }) => (
                            <tr key={label}>
                                <th>{label}</th>
                                <td>{value}</td>
                            </tr>
                        ))}
                    </tbody>
                </table>
            </div>
        )}
        {resumeDocument.skills.length > 0 && (
            <div className="section">
                <div className="section-title">スキル（経験年数）</div>
                <table className="skill-table">
                    <tbody>
                        {resumeDocument.skills.map(({ label, skills }) => (
                            <tr key={label}>
                                <th>{label}</th>
                                <td className="tech-names">
                                    {skills.map(({ name, experience }) => (
                                        // 間の空白も PDF と同じにする。空白が無いと、行を折り返す位置が変わる
                                        <Fragment key={name}>
                                            <span className="skill">
                                                {name}
                                                {experience !== "" && `（${experience}）`}
                                            </span>{" "}
                                        </Fragment>
                                    ))}
                                </td>
                            </tr>
                        ))}
                    </tbody>
                </table>
            </div>
        )}
        {resumeDocument.careers.length > 0 && (
            <div className="section">
                <div className="section-title">職歴</div>
                <table className="career-list">
                    <tbody>
                        {resumeDocument.careers.map(({ period, companyName }, index) => (
                            <tr key={index}>
                                <td className="career-period">{period}</td>
                                <td>{companyName}</td>
                            </tr>
                        ))}
                    </tbody>
                </table>
            </div>
        )}
    </>
);

const DocumentTail = ({ resumeDocument }: { resumeDocument: ResumeDocument }) => (
    <>
        {resumeDocument.certifications.length > 0 && (
            <div className="section">
                <div className="section-title">保有資格</div>
                <table className="sub-table">
                    <thead>
                        <tr>
                            <th className="cert-date-col">取得年月</th>
                            <th>資格名</th>
                        </tr>
                    </thead>
                    <tbody>
                        {resumeDocument.certifications.map(({ acquiredAt, name }, index) => (
                            <tr key={index}>
                                <td>{acquiredAt}</td>
                                <td>{name}</td>
                            </tr>
                        ))}
                    </tbody>
                </table>
            </div>
        )}
        {resumeDocument.portfolios.length > 0 && (
            <div className="section">
                <div className="section-title">個人開発・成果物</div>
                {resumeDocument.portfolios.map(({ name, overview, url, techStack }, index) => (
                    <div key={index} className="portfolio-box">
                        <div className="portfolio-title">{name}</div>
                        {isFilled(overview) && <p>{overview}</p>}
                        {isFilled(url) && (
                            <p>
                                URL：<span>{url}</span>
                            </p>
                        )}
                        {isFilled(techStack) && (
                            <p>
                                技術スタック：<span>{techStack}</span>
                            </p>
                        )}
                    </div>
                ))}
            </div>
        )}
        {resumeDocument.snsPlatforms.length > 0 && (
            <div className="section">
                <div className="section-title">SNS</div>
                <div className="sns-list">
                    {resumeDocument.snsPlatforms.map(({ name, url }, index) => (
                        <div key={index} className="sns-item">
                            <span className="sns-bullet">・</span>
                            <span>{name}</span>：<span>{url}</span>
                        </div>
                    ))}
                </div>
            </div>
        )}
        {resumeDocument.selfPromotions.length > 0 && (
            <div className="section">
                <div className="section-title">自己PR</div>
                {resumeDocument.selfPromotions.map(({ title, content }, index) => (
                    <div key={index} className="pr-section">
                        <div className="pr-title">{title}</div>
                        <p>{content}</p>
                    </div>
                ))}
            </div>
        )}
    </>
);

/**
 * backend の PDF のひな形(backend/internal/resume/templates/resume.html.tmpl)の body と同じ HTML にする。
 * ひな形だけか、このコンポーネントだけを変更すると、resumeDocumentTemplate.test.tsx が失敗する
 */
export const ResumeDocumentBody = memo(({ resumeDocument, settings, part }: ResumeDocumentBodyProps) => {
    const { from, to } = part?.companies ?? { from: 0, to: resumeDocument.companies.length };
    const companies = resumeDocument.companies.slice(from, to);

    return (
        <>
            {part?.isFirst !== false && <DocumentHead resumeDocument={resumeDocument} />}
            {companies.length > 0 && (
                <div className="section">
                    {from === 0 && <div className="section-title">職務内容</div>}
                    {companies.map(({ name, isClient, period, projects }, index) => {
                        const gapClass = settings.companyPageBreak ? " company-page-break" : " company-gap";
                        return (
                            <div
                                key={`${isClient} ${name}`}
                                className={`company-section${from + index > 0 ? gapClass : ""}`}
                            >
                                <div className="company-title">
                                    {isClient ? "取引先" : "勤務先"}：<span>{name}</span>{" "}
                                    {period !== "" && (
                                        <span>
                                            （{isClient ? "契約期間" : "勤務期間"}：<span>{period}</span>）
                                        </span>
                                    )}
                                </div>
                                <Projects projects={projects} layout={settings.layout} />
                            </div>
                        );
                    })}
                </div>
            )}
            {part?.isLast !== false && <DocumentTail resumeDocument={resumeDocument} />}
        </>
    );
});

ResumeDocumentBody.displayName = "ResumeDocumentBody";
