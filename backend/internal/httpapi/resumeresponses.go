package httpapi

import (
	"fmt"
	"net/http"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/resume"
)

// 経歴書の35の操作の答えも、認証と利用者の操作と同じ authResponse で書く。誤りの答えを、認証と利用者の操作と同じ
// 形で書くためである。
var (
	_ gen.ListCertificationNamesResponseObject        = authResponse{}
	_ gen.ListSnsPlatformNamesResponseObject          = authResponse{}
	_ gen.ListTechStacksResponseObject                = authResponse{}
	_ gen.ListResumesResponseObject                   = authResponse{}
	_ gen.CreateResumeResponseObject                  = authResponse{}
	_ gen.GetResumeResponseObject                     = authResponse{}
	_ gen.DeleteResumeResponseObject                  = authResponse{}
	_ gen.UpdateResumeBasicResponseObject             = authResponse{}
	_ gen.UpdateResumeSummaryResponseObject           = authResponse{}
	_ gen.UpdateResumeOccupationResponseObject        = authResponse{}
	_ gen.UpdateResumeWorkingConditionsResponseObject = authResponse{}
	_ gen.GetResumePdfSettingsResponseObject          = authResponse{}
	_ gen.UpdateResumePdfSettingsResponseObject       = authResponse{}
	_ gen.CreateCareerResponseObject                  = authResponse{}
	_ gen.UpdateCareerResponseObject                  = authResponse{}
	_ gen.DeleteCareerResponseObject                  = authResponse{}
	_ gen.CreateProjectResponseObject                 = authResponse{}
	_ gen.UpdateProjectResponseObject                 = authResponse{}
	_ gen.DeleteProjectResponseObject                 = authResponse{}
	_ gen.CreateCertificationResponseObject           = authResponse{}
	_ gen.UpdateCertificationResponseObject           = authResponse{}
	_ gen.DeleteCertificationResponseObject           = authResponse{}
	_ gen.CreatePortfolioResponseObject               = authResponse{}
	_ gen.UpdatePortfolioResponseObject               = authResponse{}
	_ gen.DeletePortfolioResponseObject               = authResponse{}
	_ gen.CreateSnsPlatformResponseObject             = authResponse{}
	_ gen.UpdateSnsPlatformResponseObject             = authResponse{}
	_ gen.DeleteSnsPlatformResponseObject             = authResponse{}
	_ gen.CreateSelfPromotionResponseObject           = authResponse{}
	_ gen.UpdateSelfPromotionResponseObject           = authResponse{}
	_ gen.DeleteSelfPromotionResponseObject           = authResponse{}
	_ gen.ExportResumeResponseObject                  = authResponse{}
	_ gen.ExportResumeWithSettingsResponseObject      = authResponse{}
	_ gen.BackupResumeResponseObject                  = authResponse{}
	_ gen.RestoreResumeResponseObject                 = authResponse{}
)

// localDateTime は、t を、時差を付けない yyyy-MM-ddTHH:mm:ss の形で書く。秒は 0 でも書き、秒より細かい
// 部分は末尾の 0 を落として書き、0 なら書かない。時間帯は変えず、t の壁時計の時刻を書く。Service が返した丸める前の
// 値はナノ秒まで、データベースから読んだ値はマイクロ秒までの値を持つので、それぞれの細かさで書かれる。
func localDateTime(t time.Time) string {
	return t.Format("2006-01-02T15:04:05.999999999")
}

func yearMonth(ym resume.YearMonth) string {
	return fmt.Sprintf("%04d-%02d", ym.Year, int(ym.Month))
}

func optionalYearMonth(ym *resume.YearMonth) *string {
	if ym == nil {
		return nil
	}
	s := yearMonth(*ym)
	return &s
}

type namesBody struct {
	Names []string `json:"names"`
}

type resumeListBody struct {
	Resumes []resumeListItemBody `json:"resumes"`
}

type resumeListItemBody struct {
	ID                     string `json:"id"`
	ResumeName             string `json:"resumeName"`
	CreatedAt              string `json:"createdAt"`
	UpdatedAt              string `json:"updatedAt"`
	MissingExportItemCount int    `json:"missingExportItemCount"`
}

// 一覧が空でも、null でなく空の並びで書く。
func newResumeListBody(list []resume.ListedResume) resumeListBody {
	items := make([]resumeListItemBody, 0, len(list))
	for _, r := range list {
		items = append(items, resumeListItemBody{
			ID:                     r.ID.String(),
			ResumeName:             r.Name,
			CreatedAt:              localDateTime(r.CreatedAt),
			UpdatedAt:              localDateTime(r.UpdatedAt),
			MissingExportItemCount: r.MissingExportItems,
		})
	}
	return resumeListBody{Resumes: items}
}

type resumeBody struct {
	ID             string              `json:"id"`
	ResumeName     string              `json:"resumeName"`
	Date           string              `json:"date"`
	LastName       *string             `json:"lastName,omitempty"`
	FirstName      *string             `json:"firstName,omitempty"`
	Summary        *string             `json:"summary,omitempty"`
	Occupation     resume.Occupation   `json:"occupation,omitempty"`
	Conditions     conditionsBody      `json:"workingConditions,omitzero"`
	CreatedAt      string              `json:"createdAt"`
	UpdatedAt      string              `json:"updatedAt"`
	Careers        []careerBody        `json:"careers,omitempty"`
	Projects       []projectBody       `json:"projects,omitempty"`
	Certifications []certificationBody `json:"certifications,omitempty"`
	Portfolios     []portfolioBody     `json:"portfolios,omitempty"`
	SnsPlatforms   []snsPlatformBody   `json:"snsPlatforms,omitempty"`
	SelfPromotions []selfPromotionBody `json:"selfPromotions,omitempty"`
}

// 欄は resume.WorkingConditions と同じ並びなので、resume.WorkingConditions から型の変換で作る。
type conditionsBody struct {
	AvailableDays  *string `json:"availableDays,omitempty"`
	AvailableFrom  *string `json:"availableFrom,omitempty"`
	WorkStyle      *string `json:"workStyle,omitempty"`
	NearestStation *string `json:"nearestStation,omitempty"`
	DesiredRate    *string `json:"desiredRate,omitempty"`
}

type careerBody struct {
	ID           string              `json:"id"`
	CompanyName  string              `json:"companyName"`
	StartDate    string              `json:"startDate"`
	EndDate      *string             `json:"endDate"`
	Active       bool                `json:"active"`
	ContractType resume.ContractType `json:"contractType"`
}

type projectBody struct {
	ID          string           `json:"id"`
	CompanyName string           `json:"companyName"`
	StartDate   string           `json:"startDate"`
	EndDate     *string          `json:"endDate"`
	Active      bool             `json:"active"`
	Name        string           `json:"name"`
	Overview    string           `json:"overview"`
	URL         *string          `json:"url,omitempty"`
	TeamComp    string           `json:"teamComp"`
	Scale       *string          `json:"scale,omitempty"`
	Role        string           `json:"role"`
	Achievement string           `json:"achievement"`
	Process     processBody      `json:"process"`
	Additional  []string         `json:"additionalProcesses,omitempty"`
	TechStack   resume.TechStack `json:"techStack"`
}

// processBody は、プロジェクトの工程の答えである。鍵の順は、maintenance を systemTest の前にする。
// 鍵ごとにその工程の値を入れて答える。maintenance の鍵には Maintenance の値を、systemTest の鍵には SystemTest の値を
// 入れるので、画面は総合テストと運用・保守のチェックを取り違えずに出せる。
type processBody struct {
	Requirements    bool `json:"requirements"`
	BasicDesign     bool `json:"basicDesign"`
	DetailedDesign  bool `json:"detailedDesign"`
	Implementation  bool `json:"implementation"`
	IntegrationTest bool `json:"integrationTest"`
	Maintenance     bool `json:"maintenance"`
	SystemTest      bool `json:"systemTest"`
}

type certificationBody struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Date string `json:"date"`
}

type portfolioBody struct {
	ID        string  `json:"id"`
	Name      string  `json:"name"`
	Overview  string  `json:"overview"`
	TechStack *string `json:"techStack"`
	Link      string  `json:"link"`
}

type snsPlatformBody struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Link string `json:"link"`
}

type selfPromotionBody struct {
	ID      string `json:"id"`
	Title   string `json:"title"`
	Content string `json:"content"`
}

func newResumeBody(r resume.Resume) resumeBody {
	b := resumeBody{
		ID:         r.ID.String(),
		ResumeName: r.Name,
		Date:       fmt.Sprintf("%04d-%02d-%02d", r.Date.Year, int(r.Date.Month), r.Date.Day),
		LastName:   r.LastName,
		FirstName:  r.FirstName,
		Summary:    r.Summary,
		Occupation: r.Occupation,
		Conditions: conditionsBody(r.WorkingConditions),
		CreatedAt:  localDateTime(r.CreatedAt),
		UpdatedAt:  localDateTime(r.UpdatedAt),
	}
	for _, c := range r.Careers {
		b.Careers = append(b.Careers, careerBody{
			ID: c.ID.String(), CompanyName: c.CompanyName,
			StartDate: yearMonth(c.Period.StartDate), EndDate: optionalYearMonth(c.Period.EndDate), Active: c.Period.Active,
			ContractType: c.ContractType,
		})
	}
	for _, p := range r.Projects {
		b.Projects = append(b.Projects, projectBody{
			ID: p.ID.String(), CompanyName: p.CompanyName,
			StartDate: yearMonth(p.Period.StartDate), EndDate: optionalYearMonth(p.Period.EndDate), Active: p.Period.Active,
			Name: p.Name, Overview: p.Overview, TeamComp: p.TeamComp, Role: p.Role, Achievement: p.Achievement,
			Process: processBody{
				Requirements:    p.Process.Requirements,
				BasicDesign:     p.Process.BasicDesign,
				DetailedDesign:  p.Process.DetailedDesign,
				Implementation:  p.Process.Implementation,
				IntegrationTest: p.Process.IntegrationTest,
				Maintenance:     p.Process.Maintenance,
				SystemTest:      p.Process.SystemTest,
			},
			URL: p.URL, Scale: p.Scale, Additional: p.AdditionalProcesses,
			TechStack: p.TechStack,
		})
	}
	for _, c := range r.Certifications {
		b.Certifications = append(b.Certifications, certificationBody{ID: c.ID.String(), Name: c.Name, Date: yearMonth(c.Date)})
	}
	for _, p := range r.Portfolios {
		b.Portfolios = append(b.Portfolios, portfolioBody{
			ID: p.ID.String(), Name: p.Name, Overview: p.Overview, TechStack: p.TechStack, Link: p.Link,
		})
	}
	for _, s := range r.SnsPlatforms {
		b.SnsPlatforms = append(b.SnsPlatforms, snsPlatformBody{ID: s.ID.String(), Name: s.Name, Link: s.Link})
	}
	for _, s := range r.SelfPromotions {
		b.SelfPromotions = append(b.SelfPromotions, selfPromotionBody{ID: s.ID.String(), Title: s.Title, Content: s.Content})
	}
	return b
}

// VisitListCertificationNamesResponse は、応答を書く。
func (r authResponse) VisitListCertificationNamesResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitListSnsPlatformNamesResponse は、応答を書く。
func (r authResponse) VisitListSnsPlatformNamesResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitListTechStacksResponse は、応答を書く。
func (r authResponse) VisitListTechStacksResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitListResumesResponse は、応答を書く。
func (r authResponse) VisitListResumesResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitCreateResumeResponse は、応答を書く。
func (r authResponse) VisitCreateResumeResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitGetResumeResponse は、応答を書く。
func (r authResponse) VisitGetResumeResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitDeleteResumeResponse は、応答を書く。
func (r authResponse) VisitDeleteResumeResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitUpdateResumeBasicResponse は、応答を書く。
func (r authResponse) VisitUpdateResumeBasicResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitUpdateResumeOccupationResponse は、応答を書く。
func (r authResponse) VisitUpdateResumeOccupationResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitUpdateResumeWorkingConditionsResponse は、応答を書く。
func (r authResponse) VisitUpdateResumeWorkingConditionsResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitUpdateResumeSummaryResponse は、応答を書く。
func (r authResponse) VisitUpdateResumeSummaryResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitGetResumePdfSettingsResponse は、応答を書く。
func (r authResponse) VisitGetResumePdfSettingsResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitUpdateResumePdfSettingsResponse は、応答を書く。
func (r authResponse) VisitUpdateResumePdfSettingsResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitCreateCareerResponse は、応答を書く。
func (r authResponse) VisitCreateCareerResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitUpdateCareerResponse は、応答を書く。
func (r authResponse) VisitUpdateCareerResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitDeleteCareerResponse は、応答を書く。
func (r authResponse) VisitDeleteCareerResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitCreateProjectResponse は、応答を書く。
func (r authResponse) VisitCreateProjectResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitUpdateProjectResponse は、応答を書く。
func (r authResponse) VisitUpdateProjectResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitDeleteProjectResponse は、応答を書く。
func (r authResponse) VisitDeleteProjectResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitCreateCertificationResponse は、応答を書く。
func (r authResponse) VisitCreateCertificationResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitUpdateCertificationResponse は、応答を書く。
func (r authResponse) VisitUpdateCertificationResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitDeleteCertificationResponse は、応答を書く。
func (r authResponse) VisitDeleteCertificationResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitCreatePortfolioResponse は、応答を書く。
func (r authResponse) VisitCreatePortfolioResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitUpdatePortfolioResponse は、応答を書く。
func (r authResponse) VisitUpdatePortfolioResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitDeletePortfolioResponse は、応答を書く。
func (r authResponse) VisitDeletePortfolioResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitCreateSnsPlatformResponse は、応答を書く。
func (r authResponse) VisitCreateSnsPlatformResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitUpdateSnsPlatformResponse は、応答を書く。
func (r authResponse) VisitUpdateSnsPlatformResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitDeleteSnsPlatformResponse は、応答を書く。
func (r authResponse) VisitDeleteSnsPlatformResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitCreateSelfPromotionResponse は、応答を書く。
func (r authResponse) VisitCreateSelfPromotionResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitUpdateSelfPromotionResponse は、応答を書く。
func (r authResponse) VisitUpdateSelfPromotionResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitDeleteSelfPromotionResponse は、応答を書く。
func (r authResponse) VisitDeleteSelfPromotionResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitExportResumeResponse は、応答を書く。
func (r authResponse) VisitExportResumeResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitExportResumeWithSettingsResponse は、応答を書く。
func (r authResponse) VisitExportResumeWithSettingsResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitBackupResumeResponse は、応答を書く。
func (r authResponse) VisitBackupResumeResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitRestoreResumeResponse は、応答を書く。
func (r authResponse) VisitRestoreResumeResponse(w http.ResponseWriter) error {
	return r.write(w)
}
