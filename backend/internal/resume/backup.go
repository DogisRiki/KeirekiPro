package resume

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
)

// backupVersion は、バックアップのファイルの版である。復元は、この版のファイルだけを読む。
// 利用者が手元に持っているファイルを読めるように、値は変えない。
const backupVersion = "1.0"

// contentTypeBackup は、書き出しの結果の Content-Type である。charset は付けない。
const contentTypeBackup = "application/json"

const backupFileSuffix = "_backup.json"

// errBackupDate は、経歴書に、年が 1 から 9999 の外の日付か年月があるときの誤りである。
// この範囲の外の年は、YYYY-MM-DD と YYYY-MM の4桁の年の形で書けないので、書き出さずに 500 で答える。
// 画面の保存の決まりで、この範囲の外の年は入らない。
var errBackupDate = errors.New("resume: 年が 1 から 9999 の外の日付か年月があるので、バックアップのファイルに書けない")

// bkFile は、バックアップのファイルである。欄は version、exportedAt、resume の順に書く。
// 利用者が手元に持っているファイルを復元で読めるように、欄の名前は変えない。
type bkFile struct {
	Version    string   `json:"version"`
	ExportedAt string   `json:"exportedAt"`
	Resume     bkResume `json:"resume"`
}

type bkResume struct {
	ResumeName     string            `json:"resumeName"`
	Date           string            `json:"date"`
	LastName       *string           `json:"lastName,omitempty"`
	FirstName      *string           `json:"firstName,omitempty"`
	Summary        *string           `json:"summary,omitempty"`
	Occupation     Occupation        `json:"occupation,omitempty"`
	Conditions     bkConditions      `json:"workingConditions,omitzero"`
	PDFSettings    *PDFSettings      `json:"pdfSettings,omitempty"`
	Careers        []bkCareer        `json:"careers,omitempty"`
	Projects       []bkProject       `json:"projects,omitempty"`
	Certifications []bkCertification `json:"certifications,omitempty"`
	Portfolios     []bkPortfolio     `json:"portfolios,omitempty"`
	SnsPlatforms   []bkSnsPlatform   `json:"snsPlatforms,omitempty"`
	SelfPromotions []bkSelfPromotion `json:"selfPromotions,omitempty"`
}

// 欄は WorkingConditions と同じ並びなので、WorkingConditions から型の変換で作る。
type bkConditions struct {
	AvailableDays  *string `json:"availableDays,omitempty"`
	AvailableFrom  *string `json:"availableFrom,omitempty"`
	WorkStyle      *string `json:"workStyle,omitempty"`
	NearestStation *string `json:"nearestStation,omitempty"`
	DesiredRate    *string `json:"desiredRate,omitempty"`
}

// ContractType は、就業形態を追加する前のファイルと形をそろえるために、会社員の職歴では書かない。
type bkCareer struct {
	CompanyName  string       `json:"companyName"`
	StartDate    string       `json:"startDate"`
	EndDate      *string      `json:"endDate,omitempty"`
	Active       bool         `json:"active"`
	ContractType ContractType `json:"contractType,omitempty"`
}

type bkProject struct {
	CompanyName string      `json:"companyName"`
	StartDate   string      `json:"startDate"`
	EndDate     *string     `json:"endDate,omitempty"`
	Active      bool        `json:"active"`
	Name        string      `json:"name"`
	Overview    string      `json:"overview"`
	URL         *string     `json:"url,omitempty"`
	TeamComp    string      `json:"teamComp"`
	Scale       *string     `json:"scale,omitempty"`
	Role        string      `json:"role"`
	Achievement string      `json:"achievement"`
	Process     bkProcess   `json:"process"`
	Additional  []string    `json:"additionalProcesses,omitempty"`
	TechStack   bkTechStack `json:"techStack"`
}

// 欄は Process と同じ並びなので、Process から型の変換で作る。
type bkProcess struct {
	Requirements    bool `json:"requirements"`
	BasicDesign     bool `json:"basicDesign"`
	DetailedDesign  bool `json:"detailedDesign"`
	Implementation  bool `json:"implementation"`
	IntegrationTest bool `json:"integrationTest"`
	SystemTest      bool `json:"systemTest"`
	Maintenance     bool `json:"maintenance"`
}

// Mobile と Embedded と DataAI は、この3つを追加する前のファイルと形をそろえるために、小分類がすべて無ければ書かない。
type bkTechStack struct {
	Frontend       bkFrontend       `json:"frontend"`
	Backend        bkBackend        `json:"backend"`
	Mobile         bkMobile         `json:"mobile,omitzero"`
	Embedded       bkEmbedded       `json:"embedded,omitzero"`
	Infrastructure bkInfrastructure `json:"infrastructure"`
	DataAI         bkDataAI         `json:"dataAi,omitzero"`
	Tools          bkTools          `json:"tools"`
}

// 欄は FrontendStacks と同じ並びなので、FrontendStacks から型の変換で作る。
type bkFrontend struct {
	Languages       []*string `json:"languages,omitempty"`
	Frameworks      []*string `json:"frameworks,omitempty"`
	Libraries       []*string `json:"libraries,omitempty"`
	BuildTools      []*string `json:"buildTools,omitempty"`
	PackageManagers []*string `json:"packageManagers,omitempty"`
	Linters         []*string `json:"linters,omitempty"`
	Formatters      []*string `json:"formatters,omitempty"`
	TestingTools    []*string `json:"testingTools,omitempty"`
}

type bkBackend struct {
	Languages       []*string `json:"languages,omitempty"`
	Frameworks      []*string `json:"frameworks,omitempty"`
	Libraries       []*string `json:"libraries,omitempty"`
	BuildTools      []*string `json:"buildTools,omitempty"`
	PackageManagers []*string `json:"packageManagers,omitempty"`
	Linters         []*string `json:"linters,omitempty"`
	Formatters      []*string `json:"formatters,omitempty"`
	TestingTools    []*string `json:"testingTools,omitempty"`
	OrmTools        []*string `json:"ormTools,omitempty"`
	Auth            []*string `json:"auth,omitempty"`
}

type bkMobile struct {
	Languages        []*string `json:"languages,omitempty"`
	Frameworks       []*string `json:"frameworks,omitempty"`
	DevelopmentTools []*string `json:"developmentTools,omitempty"`
}

type bkEmbedded struct {
	Languages        []*string `json:"languages,omitempty"`
	OperatingSystems []*string `json:"operatingSystems,omitempty"`
	DevelopmentTools []*string `json:"developmentTools,omitempty"`
}

type bkInfrastructure struct {
	Languages           []*string `json:"languages,omitempty"`
	Clouds              []*string `json:"clouds,omitempty"`
	OperatingSystems    []*string `json:"operatingSystems,omitempty"`
	VirtualizationTools []*string `json:"virtualizationTools,omitempty"`
	Containers          []*string `json:"containers,omitempty"`
	Databases           []*string `json:"databases,omitempty"`
	WebServers          []*string `json:"webServers,omitempty"`
	NetworkDevices      []*string `json:"networkDevices,omitempty"`
	CiCdTools           []*string `json:"ciCdTools,omitempty"`
	IacTools            []*string `json:"iacTools,omitempty"`
	MonitoringTools     []*string `json:"monitoringTools,omitempty"`
	LoggingTools        []*string `json:"loggingTools,omitempty"`
	SecurityTools       []*string `json:"securityTools,omitempty"`
}

type bkDataAI struct {
	Languages            []*string `json:"languages,omitempty"`
	DataPlatforms        []*string `json:"dataPlatforms,omitempty"`
	BITools              []*string `json:"biTools,omitempty"`
	EtlTools             []*string `json:"etlTools,omitempty"`
	MachineLearningTools []*string `json:"machineLearningTools,omitempty"`
	GenerativeAITools    []*string `json:"generativeAiTools,omitempty"`
}

type bkTools struct {
	SourceControls          []*string `json:"sourceControls,omitempty"`
	ProjectManagements      []*string `json:"projectManagements,omitempty"`
	CommunicationTools      []*string `json:"communicationTools,omitempty"`
	DocumentationTools      []*string `json:"documentationTools,omitempty"`
	APIDevelopmentTools     []*string `json:"apiDevelopmentTools,omitempty"`
	TestManagementTools     []*string `json:"testManagementTools,omitempty"`
	DesignTools             []*string `json:"designTools,omitempty"`
	Editors                 []*string `json:"editors,omitempty"`
	AITools                 []*string `json:"aiTools,omitempty"`
	BusinessSystems         []*string `json:"businessSystems,omitempty"`
	DevelopmentEnvironments []*string `json:"developmentEnvironments,omitempty"`
}

// 取得の年月は YYYY-MM で書く。
type bkCertification struct {
	Name string `json:"name"`
	Date string `json:"date"`
}

type bkPortfolio struct {
	Name      string  `json:"name"`
	Overview  string  `json:"overview"`
	TechStack *string `json:"techStack,omitempty"`
	Link      string  `json:"link"`
}

type bkSnsPlatform struct {
	Name string `json:"name"`
	Link string `json:"link"`
}

type bkSelfPromotion struct {
	Title   string `json:"title"`
	Content string `json:"content"`
}

// BackupResume は、利用者の経歴書1件を、バックアップのファイルにして返す。
// 経歴書は GetResume で読むので、経歴書の ID が読めないとき、経歴書が無いとき、ほかの利用者の経歴書のときは、
// どれも無い経歴書の誤りになり、項目は GetResume と同じ順に並ぶ。データベースには書かない。
func (s *Service) BackupResume(ctx context.Context, userID uuid.UUID, resumeID string) (Export, error) {
	r, err := s.GetResume(ctx, userID, resumeID)
	if err != nil {
		return Export{}, err
	}
	return buildBackup(r, s.deps.Now())
}

// buildBackup は、経歴書 r から、now に書き出したバックアップのファイルの本文と Content-Type とファイル名を作る。
// 年が 1 から 9999 の外の日付か年月があれば、errBackupDate を返す。
func buildBackup(r Resume, now time.Time) (Export, error) {
	if !backupYearsInRange(r) {
		return Export{}, errBackupDate
	}
	f := bkFile{Version: backupVersion, ExportedAt: now.UTC().Format(time.RFC3339Nano), Resume: newBkResume(r)}
	body, err := backupJSON(f)
	if err != nil {
		return Export{}, err
	}
	return Export{
		Body:        body,
		ContentType: contentTypeBackup,
		FileName:    sanitizeFileName(r.Name) + backupFileSuffix,
	}, nil
}

// 経歴書の文の < > & は、そのまま書く。最後の改行は付けない。
func backupJSON(f bkFile) ([]byte, error) {
	var b bytes.Buffer
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(f); err != nil {
		return nil, fmt.Errorf("resume: バックアップのファイルを JSON にできない: %w", err)
	}
	return bytes.TrimSuffix(b.Bytes(), []byte("\n")), nil
}

func backupYearsInRange(r Resume) bool {
	years := []int{r.Date.Year}
	periods := make([]Period, 0, len(r.Careers)+len(r.Projects))
	for _, c := range r.Careers {
		periods = append(periods, c.Period)
	}
	for _, p := range r.Projects {
		periods = append(periods, p.Period)
	}
	for _, p := range periods {
		years = append(years, p.StartDate.Year)
		if p.EndDate != nil {
			years = append(years, p.EndDate.Year)
		}
	}
	for _, c := range r.Certifications {
		years = append(years, c.Date.Year)
	}
	for _, y := range years {
		if y < 1 || y > 9999 {
			return false
		}
	}
	return true
}

// 年は 1 から 9999 にあるものとする。
func newBkResume(r Resume) bkResume {
	b := bkResume{
		ResumeName:  r.Name,
		Date:        fmt.Sprintf("%04d-%02d-%02d", r.Date.Year, int(r.Date.Month), r.Date.Day),
		LastName:    r.LastName,
		FirstName:   r.FirstName,
		Summary:     r.Summary,
		Occupation:  r.Occupation,
		Conditions:  bkConditions(r.WorkingConditions),
		PDFSettings: r.PDFSettings,
	}
	for _, c := range r.Careers {
		career := bkCareer{
			CompanyName: c.CompanyName,
			StartDate:   backupYearMonth(c.Period.StartDate),
			EndDate:     backupEndDate(c.Period.EndDate),
			Active:      c.Period.Active,
		}
		if c.ContractType != ContractEmployee {
			career.ContractType = c.ContractType
		}
		b.Careers = append(b.Careers, career)
	}
	for _, p := range r.Projects {
		b.Projects = append(b.Projects, bkProject{
			CompanyName: p.CompanyName,
			StartDate:   backupYearMonth(p.Period.StartDate),
			EndDate:     backupEndDate(p.Period.EndDate),
			Active:      p.Period.Active,
			Name:        p.Name,
			Overview:    p.Overview,
			URL:         p.URL,
			TeamComp:    p.TeamComp,
			Scale:       p.Scale,
			Role:        p.Role,
			Achievement: p.Achievement,
			Process:     bkProcess(p.Process),
			Additional:  p.AdditionalProcesses,
			TechStack: bkTechStack{
				Frontend:       bkFrontend(p.TechStack.Frontend),
				Backend:        bkBackend(p.TechStack.Backend),
				Mobile:         bkMobile(p.TechStack.Mobile),
				Embedded:       bkEmbedded(p.TechStack.Embedded),
				Infrastructure: bkInfrastructure(p.TechStack.Infrastructure),
				DataAI:         bkDataAI(p.TechStack.DataAI),
				Tools:          bkTools(p.TechStack.Tools),
			},
		})
	}
	for _, c := range r.Certifications {
		b.Certifications = append(b.Certifications, bkCertification{Name: c.Name, Date: backupYearMonth(c.Date)})
	}
	for _, p := range r.Portfolios {
		b.Portfolios = append(b.Portfolios, bkPortfolio{Name: p.Name, Overview: p.Overview, TechStack: p.TechStack, Link: p.Link})
	}
	for _, s := range r.SnsPlatforms {
		b.SnsPlatforms = append(b.SnsPlatforms, bkSnsPlatform{Name: s.Name, Link: s.Link})
	}
	for _, s := range r.SelfPromotions {
		b.SelfPromotions = append(b.SelfPromotions, bkSelfPromotion{Title: s.Title, Content: s.Content})
	}
	return b
}

func backupYearMonth(v YearMonth) string {
	return fmt.Sprintf("%04d-%02d", v.Year, int(v.Month))
}

// 終わりの年月が無ければ nil を返し、ファイルに書かない。
func backupEndDate(v *YearMonth) *string {
	if v == nil {
		return nil
	}
	s := backupYearMonth(*v)
	return &s
}
