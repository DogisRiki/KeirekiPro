package resume

import (
	"time"

	"github.com/google/uuid"
)

// YearMonth は、職歴とプロジェクトの期間と資格の取得年月の年と月である。
// データベースには、その月の1日の日付として書く。
type YearMonth struct {
	Year  int
	Month time.Month
}

// Date は、経歴書の日付である。時差を持たない。
type Date struct {
	Year  int
	Month time.Month
	Day   int
}

// Resume は、経歴書と6つの欄の項目である。
type Resume struct {
	ID     uuid.UUID
	UserID uuid.UUID
	// Name は経歴書の名前である。答えの鍵は resumeName である。
	Name string
	Date Date
	// LastName と FirstName は姓と名である。データベースの値が NULL のとき nil にする。
	LastName  *string
	FirstName *string
	// Summary は職務要約である。データベースの値が NULL のとき nil にする。
	Summary *string
	// WorkingConditions は、業務委託の案件に応募するときの希望である。
	WorkingConditions WorkingConditions
	Occupation        Occupation
	// PDFSettings は、この経歴書に保存した PDF の設定である。保存した設定が無いとき nil にする。
	PDFSettings *PDFSettings
	// CreatedAt と UpdatedAt は、時差を持たない日本の時刻である。
	CreatedAt time.Time
	UpdatedAt time.Time

	Careers        []Career
	Projects       []Project
	Certifications []Certification
	Portfolios     []Portfolio
	SnsPlatforms   []SnsPlatform
	SelfPromotions []SelfPromotion
}

// ListedResume は、一覧に出す経歴書である。Resume の6つの欄の項目は、どれも nil のままである。
type ListedResume struct {
	Resume
	// MissingExportItems は、出力の前提を満たすために足りないものの数である。0 なら、そのまま出力できる。
	MissingExportItems int
}

// Period は、職歴とプロジェクトの期間である。
type Period struct {
	StartDate YearMonth
	// EndDate は終了年月である。在籍中と継続中のとき nil にする。
	EndDate *YearMonth
	// Active は、職歴では在籍中、プロジェクトでは継続中である。
	Active bool
}

// WorkingConditions は、稼働条件である。入力していない項目は nil にする。
type WorkingConditions struct {
	AvailableDays  *string
	AvailableFrom  *string
	WorkStyle      *string
	NearestStation *string
	DesiredRate    *string
}

// ContractType は、職歴の就業形態である。
// 同じ値を API とデータベースとバックアップのファイルに書くので、値を変更すると、保存済みのデータとファイルを読めなくなる。
type ContractType string

// 就業形態の値である。
const (
	ContractEmployee ContractType = "employee"
	// ContractFreelance は、業務委託とフリーランスである。
	ContractFreelance ContractType = "freelance"
)

func parseContractType(s *string, absent ContractType) (ContractType, bool) {
	if s == nil {
		return absent, true
	}
	t := ContractType(*s)
	return t, t == ContractEmployee || t == ContractFreelance
}

// Career は、職歴の欄の項目である。
type Career struct {
	ID           uuid.UUID
	CompanyName  string
	Period       Period
	ContractType ContractType
}

// Process は、プロジェクトの作業の工程である。
type Process struct {
	Requirements    bool
	BasicDesign     bool
	DetailedDesign  bool
	Implementation  bool
	IntegrationTest bool
	SystemTest      bool
	Maintenance     bool
}

// Project は、プロジェクトの欄の項目である。
type Project struct {
	ID          uuid.UUID
	CompanyName string
	Period      Period
	Name        string
	Overview    string
	// URL と Scale は、入力していないとき nil にする。
	URL         *string
	TeamComp    string
	Scale       *string
	Role        string
	Achievement string
	Process     Process
	// AdditionalProcesses は、選んだ工程のうち、Process の7つのほかの工程のコードである。表示する順に並べる。
	AdditionalProcesses []string
	TechStack           TechStack
}

// Certification は、資格の欄の項目である。
type Certification struct {
	ID   uuid.UUID
	Name string
	Date YearMonth
}

// Portfolio は、ポートフォリオの欄の項目である。
type Portfolio struct {
	ID       uuid.UUID
	Name     string
	Overview string
	// TechStack は技術スタックの文である。データベースの値が NULL のとき nil にする。
	TechStack *string
	Link      string
}

// SnsPlatform は、SNS の欄の項目である。
type SnsPlatform struct {
	ID   uuid.UUID
	Name string
	Link string
}

// SelfPromotion は、自己PR の欄の項目である。
type SelfPromotion struct {
	ID      uuid.UUID
	Title   string
	Content string
}

// TechStackSet は、技術スタックの大分類7つと小分類54の名前の並びである。E は並びの要素の型である。
// json の鍵は、画面が読む鍵なので変えない。技術スタックのマスタの答えとプロジェクトの techStack は、同じ鍵を使う。
type TechStackSet[E any] struct {
	Frontend       FrontendStacks[E]       `json:"frontend"`
	Backend        BackendStacks[E]        `json:"backend"`
	Mobile         MobileStacks[E]         `json:"mobile"`
	Embedded       EmbeddedStacks[E]       `json:"embedded"`
	Infrastructure InfrastructureStacks[E] `json:"infrastructure"`
	DataAI         DataAIStacks[E]         `json:"dataAi"`
	Tools          ToolStacks[E]           `json:"tools"`
}

// FrontendStacks は、技術スタックの大分類 frontend の8つの小分類である。
type FrontendStacks[E any] struct {
	Languages       []E `json:"languages"`
	Frameworks      []E `json:"frameworks"`
	Libraries       []E `json:"libraries"`
	BuildTools      []E `json:"buildTools"`
	PackageManagers []E `json:"packageManagers"`
	Linters         []E `json:"linters"`
	Formatters      []E `json:"formatters"`
	TestingTools    []E `json:"testingTools"`
}

// BackendStacks は、技術スタックの大分類 backend の10の小分類である。
type BackendStacks[E any] struct {
	Languages       []E `json:"languages"`
	Frameworks      []E `json:"frameworks"`
	Libraries       []E `json:"libraries"`
	BuildTools      []E `json:"buildTools"`
	PackageManagers []E `json:"packageManagers"`
	Linters         []E `json:"linters"`
	Formatters      []E `json:"formatters"`
	TestingTools    []E `json:"testingTools"`
	OrmTools        []E `json:"ormTools"`
	Auth            []E `json:"auth"`
}

// MobileStacks は、技術スタックの大分類 mobile の3つの小分類である。
type MobileStacks[E any] struct {
	Languages        []E `json:"languages"`
	Frameworks       []E `json:"frameworks"`
	DevelopmentTools []E `json:"developmentTools"`
}

// EmbeddedStacks は、技術スタックの大分類 embedded の3つの小分類である。
type EmbeddedStacks[E any] struct {
	Languages        []E `json:"languages"`
	OperatingSystems []E `json:"operatingSystems"`
	DevelopmentTools []E `json:"developmentTools"`
}

// InfrastructureStacks は、技術スタックの大分類 infrastructure の13の小分類である。
type InfrastructureStacks[E any] struct {
	Languages           []E `json:"languages"`
	Clouds              []E `json:"clouds"`
	OperatingSystems    []E `json:"operatingSystems"`
	VirtualizationTools []E `json:"virtualizationTools"`
	Containers          []E `json:"containers"`
	Databases           []E `json:"databases"`
	WebServers          []E `json:"webServers"`
	NetworkDevices      []E `json:"networkDevices"`
	CiCdTools           []E `json:"ciCdTools"`
	IacTools            []E `json:"iacTools"`
	MonitoringTools     []E `json:"monitoringTools"`
	LoggingTools        []E `json:"loggingTools"`
	SecurityTools       []E `json:"securityTools"`
}

// DataAIStacks は、技術スタックの大分類 dataAi の6つの小分類である。
type DataAIStacks[E any] struct {
	Languages            []E `json:"languages"`
	DataPlatforms        []E `json:"dataPlatforms"`
	BITools              []E `json:"biTools"`
	EtlTools             []E `json:"etlTools"`
	MachineLearningTools []E `json:"machineLearningTools"`
	GenerativeAITools    []E `json:"generativeAiTools"`
}

// ToolStacks は、技術スタックの大分類 tools の11の小分類である。
type ToolStacks[E any] struct {
	SourceControls          []E `json:"sourceControls"`
	ProjectManagements      []E `json:"projectManagements"`
	CommunicationTools      []E `json:"communicationTools"`
	DocumentationTools      []E `json:"documentationTools"`
	APIDevelopmentTools     []E `json:"apiDevelopmentTools"`
	TestManagementTools     []E `json:"testManagementTools"`
	DesignTools             []E `json:"designTools"`
	Editors                 []E `json:"editors"`
	AITools                 []E `json:"aiTools"`
	BusinessSystems         []E `json:"businessSystems"`
	DevelopmentEnvironments []E `json:"developmentEnvironments"`
}

// TechStack は、プロジェクトの技術スタックである。要求の本文の並びと、データベースの列の配列は、null の要素を持てるので、
// 要素を *string にする。並びが無いときは nil にし、答えでは null になる。
type TechStack = TechStackSet[*string]

// TechStackMaster は、技術スタックのマスタの名前の振り分けである。マスタの名前は NULL にならないので、要素を string にする。
type TechStackMaster = TechStackSet[string]
