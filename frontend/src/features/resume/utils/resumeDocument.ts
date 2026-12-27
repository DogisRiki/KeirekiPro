import type { Career, Occupation, ProcessName, Project, Resume, TechStack } from "@/features/resume";
import { isProcessSelected, processList, WORKING_CONDITION_FIELDS } from "@/features/resume";

/**
 * 書類に表示する値。backend の出力のモデル(backend/internal/resume/exportmodel.go の exportModel)と同じ内容にする
 */
export interface ResumeDocument {
    asOfDate: string;
    fullName: string;
    summary: string;
    conditions: { label: string; value: string }[];
    skills: { label: string; skills: { name: string; experience: string }[] }[];
    careers: { period: string; companyName: string }[];
    /** isClient は、会社が勤務先でなく業務委託の取引先であること */
    companies: { name: string; isClient: boolean; period: string; projects: DocumentProject[] }[];
    certifications: { acquiredAt: string; name: string }[];
    portfolios: { name: string; overview: string; url: string; techStack: string }[];
    snsPlatforms: { name: string; url: string }[];
    selfPromotions: { title: string; content: string }[];
}

export interface DocumentProject {
    periodStart: string;
    periodEnd: string;
    name: string;
    overview: string;
    url: string;
    teamComp: string;
    scale: string;
    role: string;
    achievements: string[];
    process: string;
    techSections: { title: string; lines: { label: string; value: string }[] }[];
}

type TechNames = (string | null)[] | null | undefined;

const isBlank = (text: string): boolean => text.trim() === "";

/** 全角の空白は、行の頭の字下げに使うので残す */
const trimHalfWidth = (text: string): string => {
    let start = 0;
    let end = text.length;
    while (start < end && text.charCodeAt(start) <= 0x20) start++;
    while (end > start && text.charCodeAt(end - 1) <= 0x20) end--;
    return text.slice(start, end);
};

/** 入力の途中の日付は、空文字か "Invalid Date" になる */
const parseYearMonth = (date: string | null | undefined) => {
    const match = /^(\d{4})-(\d{2})/.exec(date ?? "");
    return match ? { year: Number(match[1]), month: Number(match[2]) } : null;
};

const formatYearMonth = (date: string | null): string => {
    const yearMonth = parseYearMonth(date);
    return yearMonth ? `${yearMonth.year}年${yearMonth.month}月` : "";
};

const formatAsOfDate = (date: string): string => {
    const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(date);
    return match ? `${Number(match[1])}年${Number(match[2])}月${Number(match[3])}日現在` : "";
};

type Period = Pick<Career | Project, "startDate" | "endDate" | "active">;

const formatPeriodEnd = ({ endDate, active }: Period): string => (active ? "現在" : formatYearMonth(endDate));

const formatPeriod = (period: Period): string => {
    const start = formatYearMonth(period.startDate);
    const end = formatPeriodEnd(period);
    return start === "" && end === "" ? "" : `${start} 〜 ${end}`;
};

/** 頭の「- 」「* 」「• 」を「・」に置き換える */
const normalizeBullet = (line: string): string => {
    const body = line.slice(1);
    const rest = trimHalfWidth(body);
    return /^[-*•]/.test(line) && rest.length < body.length ? `・${rest}` : line;
};

const splitAchievement = (achievement: string): string[] =>
    achievement
        .split(/\r\n|\r|\n/)
        .map((line) => normalizeBullet(trimHalfWidth(line)))
        .filter((line) => !isBlank(line));

const normalizeNames = (names: TechNames): string[] => [
    ...new Set((names ?? []).filter((name) => name !== null && !isBlank(name)).map((name) => trimHalfWidth(name!))),
];

/** 書類に表示する小分類の名前は、入力画面の名前(techStackInfo)と一部が違う */
const buildTechSections = ({
    frontend,
    backend,
    mobile,
    embedded,
    infrastructure,
    dataAi,
    tools,
}: TechStack): DocumentProject["techSections"] => {
    const groups: { title: string; fields: [string, TechNames][] }[] = [
        {
            title: "フロントエンド",
            fields: [
                ["開発言語", frontend?.languages],
                ["フレームワーク", frontend?.frameworks],
                ["ライブラリ", frontend?.libraries],
                ["ビルドツール", frontend?.buildTools],
                ["パッケージマネージャー", frontend?.packageManagers],
                ["リンター", frontend?.linters],
                ["フォーマッター", frontend?.formatters],
                ["テストツール", frontend?.testingTools],
            ],
        },
        {
            title: "バックエンド",
            fields: [
                ["開発言語", backend?.languages],
                ["フレームワーク", backend?.frameworks],
                ["ライブラリ", backend?.libraries],
                ["ビルドツール", backend?.buildTools],
                ["パッケージマネージャー", backend?.packageManagers],
                ["リンター", backend?.linters],
                ["フォーマッター", backend?.formatters],
                ["テストツール", backend?.testingTools],
                ["ORM", backend?.ormTools],
                ["認証", backend?.auth],
            ],
        },
        {
            title: "モバイル",
            fields: [
                ["開発言語", mobile?.languages],
                ["フレームワーク・ライブラリ", mobile?.frameworks],
                ["開発・配布ツール", mobile?.developmentTools],
            ],
        },
        {
            title: "組み込み",
            fields: [
                ["開発言語", embedded?.languages],
                ["OS・RTOS", embedded?.operatingSystems],
                ["マイコン・開発ツール", embedded?.developmentTools],
            ],
        },
        {
            title: "インフラ",
            fields: [
                ["開発言語", infrastructure?.languages],
                ["クラウド", infrastructure?.clouds],
                ["OS", infrastructure?.operatingSystems],
                ["仮想化", infrastructure?.virtualizationTools],
                ["コンテナ", infrastructure?.containers],
                ["データベース", infrastructure?.databases],
                ["Webサーバー", infrastructure?.webServers],
                ["ネットワーク機器", infrastructure?.networkDevices],
                ["CI/CD", infrastructure?.ciCdTools],
                ["IaC", infrastructure?.iacTools],
                ["監視", infrastructure?.monitoringTools],
                ["ロギング", infrastructure?.loggingTools],
                ["セキュリティ・認証基盤", infrastructure?.securityTools],
            ],
        },
        {
            title: "データ分析・AI",
            fields: [
                ["開発言語", dataAi?.languages],
                ["データ基盤", dataAi?.dataPlatforms],
                ["BI", dataAi?.biTools],
                ["ETL・ワークフロー", dataAi?.etlTools],
                ["機械学習", dataAi?.machineLearningTools],
                ["生成AI開発", dataAi?.generativeAiTools],
            ],
        },
        {
            title: "開発支援ツール",
            fields: [
                ["ソース管理", tools?.sourceControls],
                ["プロジェクト管理", tools?.projectManagements],
                ["コミュニケーション", tools?.communicationTools],
                ["ドキュメント", tools?.documentationTools],
                ["API開発", tools?.apiDevelopmentTools],
                ["テスト管理・自動化", tools?.testManagementTools],
                ["デザイン", tools?.designTools],
                ["エディタ", tools?.editors],
                ["AIツール", tools?.aiTools],
                ["業務システム・CMS", tools?.businessSystems],
                ["開発環境", tools?.developmentEnvironments],
            ],
        },
    ];

    return groups
        .map(({ title, fields }) => ({
            title,
            lines: fields
                .map(([label, names]) => ({ label, value: normalizeNames(names).join("、") }))
                .filter(({ value }) => value !== ""),
        }))
        .filter(({ lines }) => lines.length > 0);
};

type SkillCategory = { label: string; pickNames: (techStack: TechStack) => TechNames[] };

const INFRASTRUCTURE_SKILLS: SkillCategory = {
    label: "クラウド・インフラ",
    pickNames: ({ infrastructure }) => [
        infrastructure?.clouds,
        infrastructure?.operatingSystems,
        infrastructure?.virtualizationTools,
        infrastructure?.containers,
        infrastructure?.webServers,
        infrastructure?.networkDevices,
        infrastructure?.ciCdTools,
        infrastructure?.iacTools,
        infrastructure?.monitoringTools,
        infrastructure?.loggingTools,
        infrastructure?.securityTools,
    ],
};

const SKILL_CATEGORIES: SkillCategory[] = [
    {
        label: "言語",
        pickNames: ({ frontend, backend, mobile, embedded, infrastructure, dataAi }) => [
            frontend?.languages,
            backend?.languages,
            mobile?.languages,
            embedded?.languages,
            infrastructure?.languages,
            dataAi?.languages,
        ],
    },
    {
        label: "フレームワーク・ライブラリ",
        pickNames: ({ frontend, backend, mobile, dataAi }) => [
            frontend?.frameworks,
            frontend?.libraries,
            backend?.frameworks,
            backend?.libraries,
            backend?.ormTools,
            mobile?.frameworks,
            dataAi?.machineLearningTools,
            dataAi?.generativeAiTools,
        ],
    },
    {
        label: "データベース",
        pickNames: ({ infrastructure, dataAi }) => [infrastructure?.databases, dataAi?.dataPlatforms],
    },
    INFRASTRUCTURE_SKILLS,
    {
        label: "開発ツール・その他",
        pickNames: ({ frontend, backend, mobile, embedded, dataAi, tools }) => [
            backend?.auth,
            frontend?.testingTools,
            backend?.testingTools,
            frontend?.buildTools,
            backend?.buildTools,
            frontend?.packageManagers,
            backend?.packageManagers,
            frontend?.linters,
            backend?.linters,
            frontend?.formatters,
            backend?.formatters,
            tools?.sourceControls,
            tools?.projectManagements,
            tools?.communicationTools,
            tools?.documentationTools,
            tools?.apiDevelopmentTools,
            tools?.testManagementTools,
            tools?.designTools,
            tools?.editors,
            tools?.aiTools,
            tools?.businessSystems,
            tools?.developmentEnvironments,
            mobile?.developmentTools,
            embedded?.operatingSystems,
            embedded?.developmentTools,
            dataAi?.biTools,
            dataAi?.etlTools,
        ],
    },
];

const TEST_TOOLS: SkillCategory = {
    label: "テストツール",
    pickNames: ({ frontend, backend, tools }) => [
        frontend?.testingTools,
        backend?.testingTools,
        tools?.testManagementTools,
    ],
};
const DESIGN_TOOLS: SkillCategory = { label: "デザインツール", pickNames: ({ tools }) => [tools?.designTools] };
const DATA_TOOLS: SkillCategory = {
    label: "データ分析・AI",
    pickNames: ({ dataAi }) => [
        dataAi?.dataPlatforms,
        dataAi?.biTools,
        dataAi?.etlTools,
        dataAi?.machineLearningTools,
        dataAi?.generativeAiTools,
    ],
};
const MANAGEMENT_TOOLS: SkillCategory = {
    label: "管理・ドキュメントツール",
    pickNames: ({ tools }) => [tools?.projectManagements, tools?.documentationTools, tools?.communicationTools],
};

const PRIMARY_SKILLS: Partial<Record<Occupation, SkillCategory>> = {
    infrastructure: INFRASTRUCTURE_SKILLS,
    sre: INFRASTRUCTURE_SKILLS,
    security: INFRASTRUCTURE_SKILLS,
    inHouse: INFRASTRUCTURE_SKILLS,
    support: INFRASTRUCTURE_SKILLS,
    qa: TEST_TOOLS,
    dataEngineer: DATA_TOOLS,
    dataScientist: DATA_TOOLS,
    projectManager: MANAGEMENT_TOOLS,
    productManager: MANAGEMENT_TOOLS,
    itConsultant: MANAGEMENT_TOOLS,
    webDesigner: DESIGN_TOOLS,
    uiDesigner: DESIGN_TOOLS,
};

const skillCategoriesOf = (occupation: Occupation | null): SkillCategory[] => {
    const primary = occupation && PRIMARY_SKILLS[occupation];
    return primary ? [primary, ...SKILL_CATEGORIES.filter((category) => category !== primary)] : SKILL_CATEGORIES;
};

type MonthRange = [first: number, last: number];

const toMonthNumber = (date: string | null): number | null => {
    const yearMonth = parseYearMonth(date);
    return yearMonth && yearMonth.year * 12 + yearMonth.month - 1;
};

const countMonths = (ranges: MonthRange[]): number => {
    let total = 0;
    let next = -Infinity; // まだ数えていない最初の月
    [...ranges]
        .sort(([a], [b]) => a - b)
        .forEach(([first, last]) => {
            const from = Math.max(first, next);
            // 開始が書類の日付より後の、継続中のプロジェクトは数えない
            if (last < from) return;
            total += last - from + 1;
            next = last + 1;
        });
    return total;
};

const formatExperience = (months: number): string => {
    const years = Math.floor(months / 12);
    const rest = months % 12;
    return (years > 0 ? `${years}年` : "") + (rest > 0 ? `${rest}か月` : "");
};

/**
 * 同じ名前が2つ以上の分類にあれば、先の分類にだけ表示し、すべての分類の期間を合わせて数える。
 * 期間が重なる月は1回だけ数える。分類の中は経験の長い順に並べる
 */
const buildSkills = (
    projects: Project[],
    asOfDate: string,
    occupation: Occupation | null,
): ResumeDocument["skills"] => {
    const rangesByName = new Map<string, MonthRange[]>();

    const groups = skillCategoriesOf(occupation).map(({ label, pickNames }) => {
        const newNames: string[] = [];
        projects.forEach(({ techStack, startDate, endDate }) => {
            const first = toMonthNumber(startDate);
            const last = toMonthNumber(endDate) ?? toMonthNumber(asOfDate);
            pickNames(techStack)
                .flatMap(normalizeNames)
                .forEach((name) => {
                    let ranges = rangesByName.get(name);
                    if (!ranges) {
                        ranges = [];
                        rangesByName.set(name, ranges);
                        newNames.push(name);
                    }
                    if (first !== null && last !== null) ranges.push([first, last]);
                });
        });
        return { label, names: newNames };
    });

    const getMonths = (name: string) => countMonths(rangesByName.get(name) ?? []);
    return groups
        .filter(({ names }) => names.length > 0)
        .map(({ label, names }) => ({
            label,
            skills: [...names]
                .sort((a, b) => getMonths(b) - getMonths(a))
                .map((name) => ({ name, experience: formatExperience(getMonths(name)) })),
        }));
};

const buildProject = (project: Project): DocumentProject => ({
    periodStart: formatYearMonth(project.startDate),
    periodEnd: formatPeriodEnd(project),
    name: project.name,
    overview: project.overview,
    url: project.url,
    teamComp: project.teamComp,
    scale: project.scale,
    role: project.role,
    achievements: splitAchievement(project.achievement),
    process: (Object.keys(processList) as ProcessName[])
        .filter((key) => isProcessSelected(project, key))
        .map((key) => processList[key])
        .join("、"),
    techSections: buildTechSections(project.techStack),
});

const isFreelance = ({ contractType }: Career): boolean => contractType === "freelance";

/** 両端の月を含めて、2つの期間が重なる月の数を数える。終了年月の無い期間は、終わらないものとする */
const countSharedMonths = (a: Period, b: Period): number => {
    const first = Math.max(...[a, b].map(({ startDate }) => toMonthNumber(startDate) ?? Infinity));
    const last = Math.min(...[a, b].map(({ endDate }) => toMonthNumber(endDate) ?? Number.MAX_SAFE_INTEGER));
    return Math.max(last - first + 1, 0);
};

/**
 * プロジェクトの会社が、勤務先でなく業務委託の取引先か。backend の exportmodel.go の isClientProject と同じ判定にする。
 * 会社名が同じ職歴が無いときも業務委託の職歴を見るのは、職歴に自分の屋号を1件だけ書き、プロジェクトに取引先を書く人がいるためである
 */
const isClientProject = (project: Project, careers: Career[]): boolean => {
    const [matched] = careers
        .filter(({ companyName }) => companyName === project.companyName)
        .sort((a, b) => countSharedMonths(project, b) - countSharedMonths(project, a));
    if (matched) return isFreelance(matched);
    return careers.some((career) => isFreelance(career) && countSharedMonths(project, career) > 0);
};

const buildCompanies = (projects: Project[], careers: Career[]): ResumeDocument["companies"] => {
    const companies: ResumeDocument["companies"] = [];
    projects.forEach((project) => {
        const { companyName } = project;
        const isClient = isClientProject(project, careers);
        // 会社員として勤めたあとに業務委託で契約した会社は、勤務先と取引先の2つの見出しに分ける
        let company = companies.find(({ name, isClient: other }) => name === companyName && other === isClient);
        if (!company) {
            const career = isBlank(companyName)
                ? undefined
                : careers.find((c) => c.companyName === companyName && isFreelance(c) === isClient);
            company = { name: companyName, isClient, period: career ? formatPeriod(career) : "", projects: [] };
            companies.push(company);
        }
        company.projects.push(buildProject(project));
    });
    return companies;
};

/**
 * 項目の並びは変えない。保存した項目は、backend が PDF と同じ順に並べて返している
 */
export const buildResumeDocument = (resume: Resume): ResumeDocument => ({
    asOfDate: formatAsOfDate(resume.date),
    fullName: trimHalfWidth(`${resume.lastName ?? ""} ${resume.firstName ?? ""}`),
    summary: resume.summary,
    conditions: WORKING_CONDITION_FIELDS.map(({ name, label }) => ({
        label,
        value: resume.workingConditions[name],
    })).filter(({ value }) => !isBlank(value)),
    skills: buildSkills(resume.projects, resume.date, resume.occupation),
    careers: resume.careers.map((career) => ({
        period: formatPeriod(career),
        companyName: career.companyName + (isFreelance(career) ? "（業務委託・フリーランス）" : ""),
    })),
    companies: buildCompanies(resume.projects, resume.careers),
    certifications: resume.certifications.map(({ date, name }) => ({ acquiredAt: formatYearMonth(date), name })),
    portfolios: resume.portfolios.map(({ name, overview, link, techStack }) => ({
        name,
        overview,
        url: link,
        techStack: techStack ?? "",
    })),
    snsPlatforms: resume.snsPlatforms.map(({ name, link }) => ({ name, url: link })),
    selfPromotions: resume.selfPromotions.map(({ title, content }) => ({ title, content })),
});
