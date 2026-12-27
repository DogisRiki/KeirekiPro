package resume

import (
	"encoding/json"
	"errors"
	"fmt"

	"github.com/google/uuid"
)

// errUnreadableBody は、要求の本文が読めないことである。Service は、この誤りを、入力の検査より先に、
// 400 と項目ごとの文言を持たない答え(errUnreadableInput)にする。
var errUnreadableBody = errors.New("要求の本文が読めない")

// decodeBody は、要求の本文を Go の標準のライブラリ encoding/json の json.Unmarshal で、要求の型 T の値に読む。
// 読み方は encoding/json のとおりである。
//   - 鍵は、大文字と小文字を区別せずに構造体の欄と組にする。知らない鍵は読み飛ばし、同じ鍵が2つあればあとの値を使う
//   - 文字列の欄は *string、真偽の欄は *bool で読む。型の違う値は読めない。null と鍵が無いことは、値が無いことにする
//   - 技術スタックの欄は []*string で読む。null の要素は、値の無い要素にする
//   - 本文の全体が null のときは、すべての欄の値が無いことにする。本文の全体が並び、文字列、数、真偽のときは読めない
//   - UTF-8 として誤ったバイトと、対になっていないサロゲートの \uXXXX の書き方は、U+FFFD に置き換えて読む
//
// 読めない本文には、errUnreadableBody を包んだ誤りを返す。
func decodeBody[T any](body []byte) (T, error) {
	var v T
	if err := json.Unmarshal(body, &v); err != nil {
		var zero T
		return zero, fmt.Errorf("%w: %w", errUnreadableBody, err)
	}
	return v, nil
}

// jsonResumeID は、経歴書の作成の要求の resumeId の欄である。写す元の経歴書の ID にあたる。
// JSON の値を *string で読み、空の文字列と null と鍵が無いことは、写さない作成にする(Present が false)。
// ほかの文字列は parseID で読み、読めなければ errUnreadableBody を返す。文字列でない値も読めない。
type jsonResumeID struct {
	Value uuid.UUID
	// Present は、写す元の経歴書の ID があることである。
	Present bool
}

// UnmarshalJSON は、resumeId の欄を読む。
func (v *jsonResumeID) UnmarshalJSON(b []byte) error {
	*v = jsonResumeID{}
	var s *string
	if err := json.Unmarshal(b, &s); err != nil {
		return err
	}
	if s == nil || *s == "" {
		return nil
	}
	id, ok := parseID(*s)
	if !ok {
		return errUnreadableBody
	}
	*v = jsonResumeID{Value: id, Present: true}
	return nil
}

type createResumeRequest struct {
	ResumeName *string      `json:"resumeName"`
	ResumeID   jsonResumeID `json:"resumeId"`
}

type updateSummaryRequest struct {
	Summary *string `json:"summary"`
}

type updateWorkingConditionsRequest struct {
	AvailableDays  *string `json:"availableDays"`
	AvailableFrom  *string `json:"availableFrom"`
	WorkStyle      *string `json:"workStyle"`
	NearestStation *string `json:"nearestStation"`
	DesiredRate    *string `json:"desiredRate"`
}

type updateOccupationRequest struct {
	Occupation *string `json:"occupation"`
}

type updateResumeBasicRequest struct {
	ResumeName *string  `json:"resumeName"`
	Date       jsonDate `json:"date"`
	LastName   *string  `json:"lastName"`
	FirstName  *string  `json:"firstName"`
}

type careerRequest struct {
	CompanyName *string       `json:"companyName"`
	StartDate   jsonYearMonth `json:"startDate"`
	EndDate     jsonYearMonth `json:"endDate"`
	// Active は在籍中である。鍵は isActive で、active の鍵は読み飛ばす。
	Active *bool `json:"isActive"`
	// ContractType は就業形態である。この項目を知らない、読み込み済みの古い画面は送らないので、無くても受け付ける。
	ContractType *string `json:"contractType"`
}

type projectRequest struct {
	CompanyName *string       `json:"companyName"`
	StartDate   jsonYearMonth `json:"startDate"`
	EndDate     jsonYearMonth `json:"endDate"`
	// Active は継続中である。鍵は isActive で、active の鍵は読み飛ばす。
	Active      *bool   `json:"isActive"`
	Name        *string `json:"name"`
	Overview    *string `json:"overview"`
	TeamComp    *string `json:"teamComp"`
	Role        *string `json:"role"`
	Achievement *string `json:"achievement"`

	// 次の3つは、この項目を知らない、読み込み済みの古い画面は送らないので、無くても受け付ける。
	URL                 *string  `json:"url"`
	Scale               *string  `json:"scale"`
	AdditionalProcesses []string `json:"additionalProcesses"`

	Requirements    *bool `json:"requirements"`
	BasicDesign     *bool `json:"basicDesign"`
	DetailedDesign  *bool `json:"detailedDesign"`
	Implementation  *bool `json:"implementation"`
	IntegrationTest *bool `json:"integrationTest"`
	SystemTest      *bool `json:"systemTest"`
	Maintenance     *bool `json:"maintenance"`

	FrontendLanguages       []*string `json:"frontendLanguages"`
	FrontendFrameworks      []*string `json:"frontendFrameworks"`
	FrontendLibraries       []*string `json:"frontendLibraries"`
	FrontendBuildTools      []*string `json:"frontendBuildTools"`
	FrontendPackageManagers []*string `json:"frontendPackageManagers"`
	FrontendLinters         []*string `json:"frontendLinters"`
	FrontendFormatters      []*string `json:"frontendFormatters"`
	FrontendTestingTools    []*string `json:"frontendTestingTools"`

	BackendLanguages       []*string `json:"backendLanguages"`
	BackendFrameworks      []*string `json:"backendFrameworks"`
	BackendLibraries       []*string `json:"backendLibraries"`
	BackendBuildTools      []*string `json:"backendBuildTools"`
	BackendPackageManagers []*string `json:"backendPackageManagers"`
	BackendLinters         []*string `json:"backendLinters"`
	BackendFormatters      []*string `json:"backendFormatters"`
	BackendTestingTools    []*string `json:"backendTestingTools"`
	OrmTools               []*string `json:"ormTools"`
	Auth                   []*string `json:"auth"`

	MobileLanguages        []*string `json:"mobileLanguages"`
	MobileFrameworks       []*string `json:"mobileFrameworks"`
	MobileDevelopmentTools []*string `json:"mobileDevelopmentTools"`

	// 次の3つと、InfrastructureLanguages、SecurityTools、DataAILanguages、BusinessSystems は、
	// この項目を知らない、読み込み済みの古い画面は送らないので、無くても受け付ける。
	EmbeddedLanguages        []*string `json:"embeddedLanguages"`
	EmbeddedOperatingSystems []*string `json:"embeddedOperatingSystems"`
	EmbeddedDevelopmentTools []*string `json:"embeddedDevelopmentTools"`

	InfrastructureLanguages []*string `json:"infrastructureLanguages"`
	Clouds                  []*string `json:"clouds"`
	OperatingSystems        []*string `json:"operatingSystems"`
	VirtualizationTools     []*string `json:"virtualizationTools"`
	Containers              []*string `json:"containers"`
	Databases               []*string `json:"databases"`
	WebServers              []*string `json:"webServers"`
	NetworkDevices          []*string `json:"networkDevices"`
	CiCdTools               []*string `json:"ciCdTools"`
	IacTools                []*string `json:"iacTools"`
	MonitoringTools         []*string `json:"monitoringTools"`
	LoggingTools            []*string `json:"loggingTools"`
	SecurityTools           []*string `json:"securityTools"`

	DataAILanguages      []*string `json:"dataAiLanguages"`
	DataPlatforms        []*string `json:"dataPlatforms"`
	BITools              []*string `json:"biTools"`
	EtlTools             []*string `json:"etlTools"`
	MachineLearningTools []*string `json:"machineLearningTools"`
	GenerativeAITools    []*string `json:"generativeAiTools"`

	SourceControls          []*string `json:"sourceControls"`
	ProjectManagements      []*string `json:"projectManagements"`
	CommunicationTools      []*string `json:"communicationTools"`
	DocumentationTools      []*string `json:"documentationTools"`
	APIDevelopmentTools     []*string `json:"apiDevelopmentTools"`
	TestManagementTools     []*string `json:"testManagementTools"`
	DesignTools             []*string `json:"designTools"`
	Editors                 []*string `json:"editors"`
	AITools                 []*string `json:"aiTools"`
	BusinessSystems         []*string `json:"businessSystems"`
	DevelopmentEnvironments []*string `json:"developmentEnvironments"`
}

type certificationRequest struct {
	Name *string       `json:"name"`
	Date jsonYearMonth `json:"date"`
}

type portfolioRequest struct {
	Name      *string `json:"name"`
	Overview  *string `json:"overview"`
	TechStack *string `json:"techStack"`
	Link      *string `json:"link"`
}

type snsPlatformRequest struct {
	Name *string `json:"name"`
	Link *string `json:"link"`
}

type selfPromotionRequest struct {
	Title   *string `json:"title"`
	Content *string `json:"content"`
}
