package resume

import "slices"

// Occupation は、経歴書の職種のコードである。空の文字列は未選択である。
// 同じ値を API とデータベースとバックアップのファイルに書くので、値を変更すると、保存済みのデータとファイルを読めなくなる。
type Occupation string

type processDef struct {
	// code は、API とデータベースとバックアップのファイルに書く値である。
	code  string
	label string
}

// processDefs は、すべての作業工程を、画面の選択肢と書類に表示する順に並べたものである。
// frontend の constants/occupations.ts と同じ内容にする。両方のテストが testdata/export/html/occupations.json と比較する。
var processDefs = []processDef{
	{"userResearch", "ユーザー調査"},
	{"roadmap", "ロードマップ策定"},
	{"itStrategy", "IT戦略立案"},
	{"currentAnalysis", "現状分析"},
	{"concept", "構想策定"},
	{"systemPlanning", "システム企画"},
	{"planning", "企画"},
	{"proposal", "提案・見積"},
	{"projectPlanning", "プロジェクト計画"},
	{"riskAnalysis", "リスク分析"},
	{"businessDesign", "業務設計"},
	{"issueSetting", "課題設定・提案"},
	{"requirements", "要件定義"},
	{"specification", "仕様作成"},
	{"vendorSelection", "ベンダー選定"},
	{"vendorManagement", "ベンダー管理"},
	{"informationDesign", "情報設計"},
	{"screenDesign", "画面構成"},
	{"wireframe", "ワイヤーフレーム作成"},
	{"prototype", "プロトタイプ作成"},
	{"design", "デザイン"},
	{"uiDesign", "UIデザイン"},
	{"basicDesign", "基本設計"},
	{"detailedDesign", "詳細設計"},
	{"construction", "構築"},
	{"operationAutomation", "運用の自動化"},
	{"dataPlatformDesign", "データ基盤設計"},
	{"dataPlatformBuild", "データ基盤構築"},
	{"dataPipeline", "データパイプライン開発"},
	{"dashboard", "BI・ダッシュボード構築"},
	{"dataQuality", "データ品質管理"},
	{"dataAnalysis", "データ分析"},
	{"featureEngineering", "前処理・特徴量作成"},
	{"modeling", "モデル構築"},
	{"modelEvaluation", "モデル評価"},
	{"implementation", "実装・単体テスト"},
	{"coding", "コーディング"},
	{"modelDeployment", "本番実装"},
	{"integrationTest", "結合テスト"},
	{"systemTest", "総合テスト"},
	{"testPlanning", "テスト計画"},
	{"testDesign", "テスト設計"},
	{"testExecution", "テスト実行"},
	{"defectManagement", "不具合管理"},
	{"testAutomation", "テスト自動化"},
	{"qualityImprovement", "品質分析・改善"},
	{"acceptanceTest", "受け入れテスト"},
	{"usabilityTest", "ユーザビリティテスト"},
	{"verification", "検証"},
	{"deviceEvaluation", "実機評価"},
	{"massProduction", "量産対応"},
	{"vulnerabilityAssessment", "脆弱性診断"},
	{"securityMeasures", "セキュリティ対策の推進"},
	{"progressManagement", "進捗・課題管理"},
	{"qualityManagement", "品質管理"},
	{"budgetManagement", "予算管理"},
	{"migration", "移行"},
	{"rollout", "導入・展開"},
	{"adoption", "導入・定着支援"},
	{"release", "リリース"},
	{"monitoring", "システム監視"},
	{"logAnalysis", "ログ監視・分析"},
	{"inquiry", "問い合わせ対応"},
	{"firstResponse", "一次対応・切り分け"},
	{"incidentResponse", "障害対応"},
	{"securityIncident", "インシデント対応"},
	{"routineOperation", "定常運用"},
	{"documentation", "手順書・FAQ作成"},
	{"securityPolicy", "ルール策定・教育"},
	{"siteOperation", "更新・運用"},
	{"maintenance", "運用・保守"},
	{"effectMeasurement", "効果検証・改善"},
	{"operationImprovement", "運用改善"},
	{"designSystem", "デザインシステム構築"},
}

var developmentProcesses = []string{
	"requirements",
	"basicDesign",
	"detailedDesign",
	"implementation",
	"integrationTest",
	"systemTest",
	"maintenance",
}

var occupationProcesses = map[Occupation][]string{
	"systemEngineer": developmentProcesses,
	"frontend":       developmentProcesses,
	"backend":        developmentProcesses,
	"mobile": {
		"requirements",
		"basicDesign",
		"detailedDesign",
		"implementation",
		"integrationTest",
		"systemTest",
		"release",
		"maintenance",
	},
	"embedded": {
		"requirements",
		"basicDesign",
		"detailedDesign",
		"implementation",
		"integrationTest",
		"systemTest",
		"deviceEvaluation",
		"massProduction",
	},
	"infrastructure": {
		"requirements",
		"basicDesign",
		"detailedDesign",
		"construction",
		"verification",
		"migration",
		"monitoring",
		"incidentResponse",
		"maintenance",
	},
	"sre": {
		"basicDesign",
		"detailedDesign",
		"construction",
		"operationAutomation",
		"verification",
		"monitoring",
		"incidentResponse",
		"maintenance",
	},
	"security": {
		"riskAnalysis",
		"requirements",
		"basicDesign",
		"detailedDesign",
		"construction",
		"vulnerabilityAssessment",
		"securityMeasures",
		"logAnalysis",
		"securityIncident",
		"securityPolicy",
		"maintenance",
	},
	"qa": {
		"testPlanning",
		"testDesign",
		"testExecution",
		"defectManagement",
		"testAutomation",
		"qualityImprovement",
	},
	"dataEngineer": {
		"requirements",
		"dataPlatformDesign",
		"dataPlatformBuild",
		"dataPipeline",
		"dashboard",
		"dataQuality",
		"maintenance",
	},
	"dataScientist": {
		"issueSetting",
		"dataAnalysis",
		"featureEngineering",
		"modeling",
		"modelEvaluation",
		"modelDeployment",
		"maintenance",
		"effectMeasurement",
	},
	"projectManager": {
		"proposal",
		"projectPlanning",
		"requirements",
		"vendorManagement",
		"basicDesign",
		"progressManagement",
		"qualityManagement",
		"budgetManagement",
		"release",
	},
	"productManager": {
		"userResearch",
		"roadmap",
		"requirements",
		"specification",
		"prototype",
		"release",
		"effectMeasurement",
	},
	"itConsultant": {
		"itStrategy",
		"currentAnalysis",
		"concept",
		"businessDesign",
		"requirements",
		"vendorSelection",
		"progressManagement",
		"adoption",
	},
	"inHouse": {
		"systemPlanning",
		"requirements",
		"vendorSelection",
		"vendorManagement",
		"basicDesign",
		"detailedDesign",
		"implementation",
		"acceptanceTest",
		"rollout",
		"inquiry",
		"maintenance",
	},
	"support": {
		"monitoring",
		"inquiry",
		"firstResponse",
		"incidentResponse",
		"routineOperation",
		"documentation",
		"operationImprovement",
	},
	"webDesigner": {
		"planning",
		"screenDesign",
		"design",
		"coding",
		"siteOperation",
		"effectMeasurement",
	},
	"uiDesigner": {
		"userResearch",
		"requirements",
		"informationDesign",
		"wireframe",
		"prototype",
		"uiDesign",
		"usabilityTest",
		"designSystem",
	},
}

func parseOccupation(s *string) (Occupation, bool) {
	if s == nil {
		return "", true
	}
	o := Occupation(*s)
	_, ok := occupationProcesses[o]
	return o, ok
}

// parseAdditionalProcesses は、真偽の値で保存する7つの工程のほかの工程のコードを、表示する順に並べ、重なりを除いて返す。
func parseAdditionalProcesses(codes []string) ([]string, bool) {
	var out []string
	for _, d := range processDefs {
		if slices.Contains(codes, d.code) && !slices.Contains(developmentProcesses, d.code) {
			out = append(out, d.code)
		}
	}
	for _, code := range codes {
		if !slices.Contains(out, code) {
			return nil, false
		}
	}
	return out, true
}

func isProcessSelected(p Project, code string) bool {
	switch code {
	case "requirements":
		return p.Process.Requirements
	case "basicDesign":
		return p.Process.BasicDesign
	case "detailedDesign":
		return p.Process.DetailedDesign
	case "implementation":
		return p.Process.Implementation
	case "integrationTest":
		return p.Process.IntegrationTest
	case "systemTest":
		return p.Process.SystemTest
	case "maintenance":
		return p.Process.Maintenance
	default:
		return slices.Contains(p.AdditionalProcesses, code)
	}
}

func isOccupationProcess(o Occupation, code string) bool {
	if o == "" {
		return slices.Contains(developmentProcesses, code)
	}
	return slices.Contains(occupationProcesses[o], code)
}
