package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/testcontainers/testcontainers-go"
	"github.com/testcontainers/testcontainers-go/modules/postgres"

	"github.com/DogisRiki/KeirekiPro/backend"
	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/middleware"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/migrate"
	"github.com/DogisRiki/KeirekiPro/backend/internal/resume"
)

// jst は、Service が Now から作る日本の時刻の時間帯の代わりである。テストの環境に時間帯のデータが無くても動くように、
// 固定の時差で作る。
var jst = time.FixedZone("JST", 9*60*60)

const testResumeID = "00000000-0000-4000-8000-000000000301"

func itemID(n int) uuid.UUID {
	return uuid.MustParse(fmt.Sprintf("00000000-0000-4000-8000-%012d", n))
}

func strp(s string) *string { return &s }

// fullResume は、6つの欄のすべてに項目がある経歴書である。作成の日時はナノ秒まで値のある日本の時刻で、更新の日時は
// データベースから読んだ値と同じく UTC の時間帯に置いた壁時計の時刻である。
func fullResume() resume.Resume {
	end := resume.YearMonth{Year: 2021, Month: time.January}
	careerEnd := resume.YearMonth{Year: 2019, Month: time.December}
	var stack resume.TechStack
	stack.Frontend.Languages = []*string{strp("TypeScript"), nil}
	stack.Frontend.Frameworks = []*string{}
	stack.Tools.DevelopmentEnvironments = []*string{strp("VS Code")}
	return resume.Resume{
		ID:         uuid.MustParse(testResumeID),
		UserID:     handlerUserID,
		Name:       "職務経歴書<&>",
		Date:       resume.Date{Year: 2026, Month: time.November, Day: 14},
		LastName:   strp("山田"),
		FirstName:  strp("太郎"),
		Summary:    strp("要約\n2行目"),
		Occupation: "infrastructure",
		WorkingConditions: resume.WorkingConditions{
			AvailableDays: strp("週3日"), AvailableFrom: strp("即日"), WorkStyle: strp("リモート"), NearestStation: strp("渋谷駅"),
		},
		CreatedAt: time.Date(2026, 11, 14, 10, 23, 45, 341237480, jst),
		UpdatedAt: time.Date(2026, 11, 14, 10, 23, 46, 500000000, time.UTC),
		Careers: []resume.Career{
			{ID: itemID(401), CompanyName: "A社", ContractType: resume.ContractFreelance, Period: resume.Period{
				StartDate: resume.YearMonth{Year: 2020, Month: time.January}, Active: true,
			}},
			{ID: itemID(402), CompanyName: "B社", ContractType: resume.ContractEmployee, Period: resume.Period{
				StartDate: resume.YearMonth{Year: 2018, Month: time.April}, EndDate: &careerEnd,
			}},
		},
		Projects: []resume.Project{{
			ID: itemID(501), CompanyName: "A社",
			Period: resume.Period{StartDate: resume.YearMonth{Year: 2020, Month: time.January}, EndDate: &end},
			Name:   "案件", Overview: "概要", TeamComp: "5人", Role: "開発", Achievement: "成果",
			Process: resume.Process{
				Requirements: true, DetailedDesign: true, IntegrationTest: true, SystemTest: true,
			},
			URL: strp("https://example.com/service"), Scale: strp("サーバー200台"),
			AdditionalProcesses: []string{"construction", "monitoring"},
			TechStack:           stack,
		}},
		Certifications: []resume.Certification{
			{ID: itemID(601), Name: "基本情報技術者試験", Date: resume.YearMonth{Year: 2019, Month: time.October}},
		},
		Portfolios: []resume.Portfolio{
			{ID: itemID(701), Name: "作品", Overview: "作品の概要", Link: "https://example.com/a?b=1&c=2"},
			{ID: itemID(702), Name: "作品2", Overview: "", TechStack: strp("Go"), Link: "https://example.com/b"},
		},
		SnsPlatforms: []resume.SnsPlatform{
			{ID: itemID(801), Name: "GitHub", Link: "https://github.com/example"},
		},
		SelfPromotions: []resume.SelfPromotion{
			{ID: itemID(901), Title: "強み", Content: "改行\nを含む"},
		},
	}
}

// fullResumeJSON は、fullResume を resumeBody の項目の順で書いた本文である。プロジェクトの工程は、
// 鍵ごとにその工程の値を書く。技術スタックの中の並びは、nil を null、空を [] のまま書く。
const fullResumeJSON = `{"id":"00000000-0000-4000-8000-000000000301","resumeName":"職務経歴書\u003c\u0026\u003e","date":"2026-11-14",` +
	`"lastName":"山田","firstName":"太郎","summary":"要約\n2行目",` +
	`"occupation":"infrastructure","workingConditions":{"availableDays":"週3日","availableFrom":"即日","workStyle":"リモート","nearestStation":"渋谷駅"},"createdAt":"2026-11-14T10:23:45.34123748","updatedAt":"2026-11-14T10:23:46.5",` +
	`"careers":[` +
	`{"id":"00000000-0000-4000-8000-000000000401","companyName":"A社","startDate":"2020-01","endDate":null,"active":true,"contractType":"freelance"},` +
	`{"id":"00000000-0000-4000-8000-000000000402","companyName":"B社","startDate":"2018-04","endDate":"2019-12","active":false,"contractType":"employee"}],` +
	`"projects":[{"id":"00000000-0000-4000-8000-000000000501","companyName":"A社","startDate":"2020-01",` +
	`"endDate":"2021-01","active":false,"name":"案件","overview":"概要","url":"https://example.com/service","teamComp":"5人","scale":"サーバー200台","role":"開発","achievement":"成果",` +
	`"process":{"requirements":true,"basicDesign":false,"detailedDesign":true,"implementation":false,` +
	`"integrationTest":true,"maintenance":false,"systemTest":true},"additionalProcesses":["construction","monitoring"],` +
	`"techStack":{"frontend":{"languages":["TypeScript",null],"frameworks":[],"libraries":null,"buildTools":null,` +
	`"packageManagers":null,"linters":null,"formatters":null,"testingTools":null},` +
	`"backend":{"languages":null,"frameworks":null,"libraries":null,"buildTools":null,"packageManagers":null,` +
	`"linters":null,"formatters":null,"testingTools":null,"ormTools":null,"auth":null},` +
	`"mobile":{"languages":null,"frameworks":null,"developmentTools":null},` +
	`"embedded":{"languages":null,"operatingSystems":null,"developmentTools":null},` +
	`"infrastructure":{"languages":null,"clouds":null,"operatingSystems":null,"virtualizationTools":null,"containers":null,"databases":null,"webServers":null,` +
	`"networkDevices":null,"ciCdTools":null,"iacTools":null,"monitoringTools":null,"loggingTools":null,"securityTools":null},` +
	`"dataAi":{"languages":null,"dataPlatforms":null,"biTools":null,"etlTools":null,"machineLearningTools":null,"generativeAiTools":null},` +
	`"tools":{"sourceControls":null,"projectManagements":null,"communicationTools":null,"documentationTools":null,` +
	`"apiDevelopmentTools":null,"testManagementTools":null,"designTools":null,"editors":null,"aiTools":null,"businessSystems":null,"developmentEnvironments":["VS Code"]}}}],` +
	`"certifications":[{"id":"00000000-0000-4000-8000-000000000601","name":"基本情報技術者試験","date":"2019-10"}],` +
	`"portfolios":[{"id":"00000000-0000-4000-8000-000000000701","name":"作品","overview":"作品の概要","techStack":null,` +
	`"link":"https://example.com/a?b=1\u0026c=2"},` +
	`{"id":"00000000-0000-4000-8000-000000000702","name":"作品2","overview":"","techStack":"Go","link":"https://example.com/b"}],` +
	`"snsPlatforms":[{"id":"00000000-0000-4000-8000-000000000801","name":"GitHub","link":"https://github.com/example"}],` +
	`"selfPromotions":[{"id":"00000000-0000-4000-8000-000000000901","title":"強み","content":"改行\nを含む"}]}`

// Service は、名前の無い小分類も空の並びにして返す。
func fullMaster() resume.TechStackMaster {
	var m resume.TechStackMaster
	m.Frontend = resume.FrontendStacks[string]{
		Languages: []string{"TypeScript", "JavaScript"}, Frameworks: []string{"React"}, Libraries: []string{},
		BuildTools: []string{}, PackageManagers: []string{}, Linters: []string{}, Formatters: []string{},
		TestingTools: []string{},
	}
	m.Backend = resume.BackendStacks[string]{
		Languages: []string{"Go"}, Frameworks: []string{}, Libraries: []string{}, BuildTools: []string{},
		PackageManagers: []string{}, Linters: []string{}, Formatters: []string{}, TestingTools: []string{},
		OrmTools: []string{}, Auth: []string{},
	}
	m.Mobile = resume.MobileStacks[string]{Languages: []string{}, Frameworks: []string{}, DevelopmentTools: []string{}}
	m.Embedded = resume.EmbeddedStacks[string]{Languages: []string{}, OperatingSystems: []string{}, DevelopmentTools: []string{}}
	m.DataAI = resume.DataAIStacks[string]{
		Languages:     []string{},
		DataPlatforms: []string{}, BITools: []string{}, EtlTools: []string{}, MachineLearningTools: []string{},
		GenerativeAITools: []string{},
	}
	m.Infrastructure = resume.InfrastructureStacks[string]{
		Clouds: []string{"AWS"}, OperatingSystems: []string{}, Containers: []string{}, Databases: []string{},
		WebServers: []string{}, CiCdTools: []string{}, IacTools: []string{}, MonitoringTools: []string{},
		LoggingTools: []string{}, VirtualizationTools: []string{}, NetworkDevices: []string{},
		Languages: []string{}, SecurityTools: []string{},
	}
	m.Tools = resume.ToolStacks[string]{
		SourceControls: []string{"Git"}, ProjectManagements: []string{}, CommunicationTools: []string{},
		DocumentationTools: []string{}, APIDevelopmentTools: []string{}, DesignTools: []string{}, Editors: []string{},
		DevelopmentEnvironments: []string{}, TestManagementTools: []string{}, AITools: []string{}, BusinessSystems: []string{},
	}
	return m
}

const fullMasterJSON = `{"frontend":{"languages":["TypeScript","JavaScript"],"frameworks":["React"],"libraries":[],` +
	`"buildTools":[],"packageManagers":[],"linters":[],"formatters":[],"testingTools":[]},` +
	`"backend":{"languages":["Go"],"frameworks":[],"libraries":[],"buildTools":[],"packageManagers":[],"linters":[],` +
	`"formatters":[],"testingTools":[],"ormTools":[],"auth":[]},` +
	`"mobile":{"languages":[],"frameworks":[],"developmentTools":[]},` +
	`"embedded":{"languages":[],"operatingSystems":[],"developmentTools":[]},` +
	`"infrastructure":{"languages":[],"clouds":["AWS"],"operatingSystems":[],"virtualizationTools":[],"containers":[],"databases":[],"webServers":[],` +
	`"networkDevices":[],"ciCdTools":[],"iacTools":[],"monitoringTools":[],"loggingTools":[],"securityTools":[]},` +
	`"dataAi":{"languages":[],"dataPlatforms":[],"biTools":[],"etlTools":[],"machineLearningTools":[],"generativeAiTools":[]},` +
	`"tools":{"sourceControls":["Git"],"projectManagements":[],"communicationTools":[],"documentationTools":[],` +
	`"apiDevelopmentTools":[],"testManagementTools":[],"designTools":[],"editors":[],"aiTools":[],"businessSystems":[],"developmentEnvironments":[]}}`

// 一覧の経歴書は6つの欄の項目を持たない。
func listedResumes() []resume.ListedResume {
	return []resume.ListedResume{
		{Resume: resume.Resume{
			ID: uuid.MustParse(testResumeID), UserID: handlerUserID, Name: "一つ目",
			CreatedAt: time.Date(2026, 11, 1, 9, 0, 0, 0, time.UTC),
			UpdatedAt: time.Date(2026, 11, 2, 9, 30, 15, 123400000, time.UTC),
		}},
		{MissingExportItems: 4, Resume: resume.Resume{
			ID: itemID(302), UserID: handlerUserID, Name: "二つ目<&>", LastName: strp("山田"),
			CreatedAt: time.Date(2026, 11, 3, 0, 0, 1, 1000, time.UTC),
			UpdatedAt: time.Date(2026, 11, 3, 0, 0, 1, 1000, time.UTC),
		}},
	}
}

const listedResumesJSON = `{"resumes":[` +
	`{"id":"00000000-0000-4000-8000-000000000301","resumeName":"一つ目","createdAt":"2026-11-01T09:00:00",` +
	`"updatedAt":"2026-11-02T09:30:15.1234","missingExportItemCount":0},` +
	`{"id":"00000000-0000-4000-8000-000000000302","resumeName":"二つ目\u003c\u0026\u003e","createdAt":"2026-11-03T00:00:01.000001",` +
	`"updatedAt":"2026-11-03T00:00:01.000001","missingExportItemCount":4}]}`

// 呼ばれた操作と引数を calls に記録し、errs に操作の名前で決めた誤りを返す。経歴書を返す操作は resume を、
// 一覧は list を、マスタは names と master を返す。出力の操作は export を返す。
type fakeResumes struct {
	calls  []string
	resume resume.Resume
	list   []resume.ListedResume
	names  []string
	master resume.TechStackMaster
	export resume.Export
	errs   map[string]error
}

func (f *fakeResumes) record(op string, args ...string) error {
	f.calls = append(f.calls, op+"("+strings.Join(args, ", ")+")")
	return f.errs[op]
}

func (f *fakeResumes) answer(op string, args ...string) (resume.Resume, error) {
	if err := f.record(op, args...); err != nil {
		return resume.Resume{}, err
	}
	return f.resume, nil
}

func (f *fakeResumes) exportAnswer(op string, args ...string) (resume.Export, error) {
	if err := f.record(op, args...); err != nil {
		return resume.Export{}, err
	}
	return f.export, nil
}

func (f *fakeResumes) ListCertificationNames(context.Context) ([]string, error) {
	if err := f.record("ListCertificationNames"); err != nil {
		return nil, err
	}
	return f.names, nil
}

func (f *fakeResumes) ListSnsPlatformNames(context.Context) ([]string, error) {
	if err := f.record("ListSnsPlatformNames"); err != nil {
		return nil, err
	}
	return f.names, nil
}

func (f *fakeResumes) ListTechStacks(context.Context) (resume.TechStackMaster, error) {
	if err := f.record("ListTechStacks"); err != nil {
		return resume.TechStackMaster{}, err
	}
	return f.master, nil
}

func (f *fakeResumes) ListResumes(_ context.Context, userID uuid.UUID) ([]resume.ListedResume, error) {
	if err := f.record("ListResumes", userID.String()); err != nil {
		return nil, err
	}
	return f.list, nil
}

func (f *fakeResumes) GetResume(_ context.Context, userID uuid.UUID, resumeID string) (resume.Resume, error) {
	return f.answer("GetResume", userID.String(), resumeID)
}

func (f *fakeResumes) DeleteResume(_ context.Context, userID uuid.UUID, resumeID string) error {
	return f.record("DeleteResume", userID.String(), resumeID)
}

func (f *fakeResumes) CreateResume(_ context.Context, userID uuid.UUID, body []byte) (resume.Resume, error) {
	return f.answer("CreateResume", userID.String(), string(body))
}

func (f *fakeResumes) UpdateOccupation(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("UpdateResumeOccupation", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateWorkingConditions(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("UpdateResumeWorkingConditions", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateSummary(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("UpdateResumeSummary", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) GetPDFSettings(_ context.Context, userID uuid.UUID, resumeID string) (resume.PDFSettings, error) {
	if err := f.record("GetResumePdfSettings", userID.String(), resumeID); err != nil {
		return resume.PDFSettings{}, err
	}
	return resume.PDFSettings{
		Layout: "simple", FontFamily: "NotoSerifJP",
		FontSizes:        resume.PDFFontSizes{Title: 16, Date: 10, FullName: 9, SectionHeading: 11.5},
		TableHeaderColor: resume.PDFColor{Hex: "0a0b0c"},
	}, nil
}

func (f *fakeResumes) UpdatePDFSettings(_ context.Context, userID uuid.UUID, resumeID string, body []byte) error {
	return f.record("UpdateResumePdfSettings", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateResumeBasic(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("UpdateResumeBasic", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) ExportResume(
	_ context.Context, userID uuid.UUID, resumeID string, format resume.ExportFormat,
) (resume.Export, error) {
	return f.exportAnswer("ExportResume", userID.String(), resumeID, string(format))
}

func (f *fakeResumes) ExportResumeWithSettings(
	_ context.Context, userID uuid.UUID, resumeID string, body []byte,
) (resume.Export, error) {
	return f.exportAnswer("ExportResumeWithSettings", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) BackupResume(_ context.Context, userID uuid.UUID, resumeID string) (resume.Export, error) {
	return f.exportAnswer("BackupResume", userID.String(), resumeID)
}

func (f *fakeResumes) RestoreResume(_ context.Context, userID uuid.UUID, body []byte) (resume.Resume, error) {
	return f.answer("RestoreResume", userID.String(), string(body))
}

func (f *fakeResumes) CreateCareer(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("CreateCareer", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateCareer(_ context.Context, userID uuid.UUID, resumeID, careerID string, body []byte) (resume.Resume, error) {
	return f.answer("UpdateCareer", userID.String(), resumeID, careerID, string(body))
}

func (f *fakeResumes) DeleteCareer(_ context.Context, userID uuid.UUID, resumeID, careerID string) error {
	return f.record("DeleteCareer", userID.String(), resumeID, careerID)
}

func (f *fakeResumes) CreateProject(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("CreateProject", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateProject(_ context.Context, userID uuid.UUID, resumeID, projectID string, body []byte) (resume.Resume, error) {
	return f.answer("UpdateProject", userID.String(), resumeID, projectID, string(body))
}

func (f *fakeResumes) DeleteProject(_ context.Context, userID uuid.UUID, resumeID, projectID string) error {
	return f.record("DeleteProject", userID.String(), resumeID, projectID)
}

func (f *fakeResumes) CreateCertification(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("CreateCertification", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateCertification(
	_ context.Context, userID uuid.UUID, resumeID, certificationID string, body []byte,
) (resume.Resume, error) {
	return f.answer("UpdateCertification", userID.String(), resumeID, certificationID, string(body))
}

func (f *fakeResumes) DeleteCertification(_ context.Context, userID uuid.UUID, resumeID, certificationID string) error {
	return f.record("DeleteCertification", userID.String(), resumeID, certificationID)
}

func (f *fakeResumes) CreatePortfolio(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("CreatePortfolio", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdatePortfolio(
	_ context.Context, userID uuid.UUID, resumeID, portfolioID string, body []byte,
) (resume.Resume, error) {
	return f.answer("UpdatePortfolio", userID.String(), resumeID, portfolioID, string(body))
}

func (f *fakeResumes) DeletePortfolio(_ context.Context, userID uuid.UUID, resumeID, portfolioID string) error {
	return f.record("DeletePortfolio", userID.String(), resumeID, portfolioID)
}

func (f *fakeResumes) CreateSnsPlatform(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("CreateSnsPlatform", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateSnsPlatform(
	_ context.Context, userID uuid.UUID, resumeID, snsPlatformID string, body []byte,
) (resume.Resume, error) {
	return f.answer("UpdateSnsPlatform", userID.String(), resumeID, snsPlatformID, string(body))
}

func (f *fakeResumes) DeleteSnsPlatform(_ context.Context, userID uuid.UUID, resumeID, snsPlatformID string) error {
	return f.record("DeleteSnsPlatform", userID.String(), resumeID, snsPlatformID)
}

func (f *fakeResumes) CreateSelfPromotion(_ context.Context, userID uuid.UUID, resumeID string, body []byte) (resume.Resume, error) {
	return f.answer("CreateSelfPromotion", userID.String(), resumeID, string(body))
}

func (f *fakeResumes) UpdateSelfPromotion(
	_ context.Context, userID uuid.UUID, resumeID, selfPromotionID string, body []byte,
) (resume.Resume, error) {
	return f.answer("UpdateSelfPromotion", userID.String(), resumeID, selfPromotionID, string(body))
}

func (f *fakeResumes) DeleteSelfPromotion(_ context.Context, userID uuid.UUID, resumeID, selfPromotionID string) error {
	return f.record("DeleteSelfPromotion", userID.String(), resumeID, selfPromotionID)
}

func bodyOf(s string) *json.RawMessage {
	b := json.RawMessage(s)
	return &b
}

// call は受け口を呼び、calls は処理の呼び出し、want は成功の応答である。
// needsLogin は、ログインした利用者の ID を処理に渡す操作かである。
type resumeOp struct {
	name       string
	call       func(ctx context.Context, h *resumeHandlers) (any, error)
	calls      []string
	want       wantResponse
	needsLogin bool
}

func jsonWant(status int, body string) wantResponse {
	return wantResponse{status: status, contentType: "application/json", body: body}
}

type itemOp struct {
	name     string
	itemID   string
	create   func(ctx context.Context, h *resumeHandlers, body string) (any, error)
	update   func(ctx context.Context, h *resumeHandlers, itemID, body string) (any, error)
	delete   func(ctx context.Context, h *resumeHandlers, itemID string) (any, error)
	notFound string
}

func itemOps() []itemOp {
	return []itemOp{
		{
			name: "Career", itemID: itemID(401).String(), notFound: resume.MessageCareerNotFound,
			create: func(ctx context.Context, h *resumeHandlers, body string) (any, error) {
				return h.CreateCareer(ctx, gen.CreateCareerRequestObject{ResumeId: testResumeID, Body: bodyOf(body)})
			},
			update: func(ctx context.Context, h *resumeHandlers, id, body string) (any, error) {
				return h.UpdateCareer(ctx, gen.UpdateCareerRequestObject{ResumeId: testResumeID, CareerId: id, Body: bodyOf(body)})
			},
			delete: func(ctx context.Context, h *resumeHandlers, id string) (any, error) {
				return h.DeleteCareer(ctx, gen.DeleteCareerRequestObject{ResumeId: testResumeID, CareerId: id})
			},
		},
		{
			name: "Project", itemID: itemID(501).String(), notFound: resume.MessageProjectNotFound,
			create: func(ctx context.Context, h *resumeHandlers, body string) (any, error) {
				return h.CreateProject(ctx, gen.CreateProjectRequestObject{ResumeId: testResumeID, Body: bodyOf(body)})
			},
			update: func(ctx context.Context, h *resumeHandlers, id, body string) (any, error) {
				return h.UpdateProject(ctx, gen.UpdateProjectRequestObject{ResumeId: testResumeID, ProjectId: id, Body: bodyOf(body)})
			},
			delete: func(ctx context.Context, h *resumeHandlers, id string) (any, error) {
				return h.DeleteProject(ctx, gen.DeleteProjectRequestObject{ResumeId: testResumeID, ProjectId: id})
			},
		},
		{
			name: "Certification", itemID: itemID(601).String(), notFound: resume.MessageCertificationNotFound,
			create: func(ctx context.Context, h *resumeHandlers, body string) (any, error) {
				return h.CreateCertification(ctx, gen.CreateCertificationRequestObject{ResumeId: testResumeID, Body: bodyOf(body)})
			},
			update: func(ctx context.Context, h *resumeHandlers, id, body string) (any, error) {
				return h.UpdateCertification(ctx, gen.UpdateCertificationRequestObject{
					ResumeId: testResumeID, CertificationId: id, Body: bodyOf(body),
				})
			},
			delete: func(ctx context.Context, h *resumeHandlers, id string) (any, error) {
				return h.DeleteCertification(ctx, gen.DeleteCertificationRequestObject{ResumeId: testResumeID, CertificationId: id})
			},
		},
		{
			name: "Portfolio", itemID: itemID(701).String(), notFound: resume.MessagePortfolioNotFound,
			create: func(ctx context.Context, h *resumeHandlers, body string) (any, error) {
				return h.CreatePortfolio(ctx, gen.CreatePortfolioRequestObject{ResumeId: testResumeID, Body: bodyOf(body)})
			},
			update: func(ctx context.Context, h *resumeHandlers, id, body string) (any, error) {
				return h.UpdatePortfolio(ctx, gen.UpdatePortfolioRequestObject{
					ResumeId: testResumeID, PortfolioId: id, Body: bodyOf(body),
				})
			},
			delete: func(ctx context.Context, h *resumeHandlers, id string) (any, error) {
				return h.DeletePortfolio(ctx, gen.DeletePortfolioRequestObject{ResumeId: testResumeID, PortfolioId: id})
			},
		},
		{
			name: "SnsPlatform", itemID: itemID(801).String(), notFound: resume.MessageSnsPlatformNotFound,
			create: func(ctx context.Context, h *resumeHandlers, body string) (any, error) {
				return h.CreateSnsPlatform(ctx, gen.CreateSnsPlatformRequestObject{ResumeId: testResumeID, Body: bodyOf(body)})
			},
			update: func(ctx context.Context, h *resumeHandlers, id, body string) (any, error) {
				return h.UpdateSnsPlatform(ctx, gen.UpdateSnsPlatformRequestObject{
					ResumeId: testResumeID, SnsPlatformId: id, Body: bodyOf(body),
				})
			},
			delete: func(ctx context.Context, h *resumeHandlers, id string) (any, error) {
				return h.DeleteSnsPlatform(ctx, gen.DeleteSnsPlatformRequestObject{ResumeId: testResumeID, SnsPlatformId: id})
			},
		},
		{
			name: "SelfPromotion", itemID: itemID(901).String(), notFound: resume.MessageSelfPromotionNotFound,
			create: func(ctx context.Context, h *resumeHandlers, body string) (any, error) {
				return h.CreateSelfPromotion(ctx, gen.CreateSelfPromotionRequestObject{ResumeId: testResumeID, Body: bodyOf(body)})
			},
			update: func(ctx context.Context, h *resumeHandlers, id, body string) (any, error) {
				return h.UpdateSelfPromotion(ctx, gen.UpdateSelfPromotionRequestObject{
					ResumeId: testResumeID, SelfPromotionId: id, Body: bodyOf(body),
				})
			},
			delete: func(ctx context.Context, h *resumeHandlers, id string) (any, error) {
				return h.DeleteSelfPromotion(ctx, gen.DeleteSelfPromotionRequestObject{ResumeId: testResumeID, SelfPromotionId: id})
			},
		},
	}
}

// 本文は、受け口が読まずに処理へ渡すことを確かめるため、JSON として誤った文字も含めて、操作ごとに違う文字にする。
func resumeOps() []resumeOp {
	user := handlerUserID.String()
	resumeWant := jsonWant(http.StatusOK, fullResumeJSON)
	createdWant := jsonWant(http.StatusCreated, fullResumeJSON)
	noContent := wantResponse{status: http.StatusNoContent}
	exportWant := wantResponse{status: http.StatusOK, contentType: "application/pdf", body: fakeExportBody}
	ops := []resumeOp{
		{
			name: "ListCertificationNames",
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.ListCertificationNames(ctx, gen.ListCertificationNamesRequestObject{})
			},
			calls: []string{"ListCertificationNames()"},
			want:  jsonWant(http.StatusOK, `{"names":["基本情報技術者試験","\u003c応用\u0026\u003e"]}`),
		},
		{
			name: "ListSnsPlatformNames",
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.ListSnsPlatformNames(ctx, gen.ListSnsPlatformNamesRequestObject{})
			},
			calls: []string{"ListSnsPlatformNames()"},
			want:  jsonWant(http.StatusOK, `{"names":["基本情報技術者試験","\u003c応用\u0026\u003e"]}`),
		},
		{
			name: "ListTechStacks",
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.ListTechStacks(ctx, gen.ListTechStacksRequestObject{})
			},
			calls: []string{"ListTechStacks()"},
			want:  jsonWant(http.StatusOK, fullMasterJSON),
		},
		{
			name: "ListResumes", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.ListResumes(ctx, gen.ListResumesRequestObject{})
			},
			calls: []string{"ListResumes(" + user + ")"},
			want:  jsonWant(http.StatusOK, listedResumesJSON),
		},
		{
			name: "CreateResume", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.CreateResume(ctx, gen.CreateResumeRequestObject{Body: bodyOf(`{"resumeName":"作成"}`)})
			},
			calls: []string{"CreateResume(" + user + `, {"resumeName":"作成"})`},
			want:  createdWant,
		},
		{
			name: "GetResume", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.GetResume(ctx, gen.GetResumeRequestObject{ResumeId: testResumeID})
			},
			calls: []string{"GetResume(" + user + ", " + testResumeID + ")"},
			want:  resumeWant,
		},
		{
			name: "DeleteResume", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.DeleteResume(ctx, gen.DeleteResumeRequestObject{ResumeId: testResumeID})
			},
			calls: []string{"DeleteResume(" + user + ", " + testResumeID + ")"},
			want:  noContent,
		},
		{
			name: "UpdateResumeBasic", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.UpdateResumeBasic(ctx, gen.UpdateResumeBasicRequestObject{
					ResumeId: testResumeID, Body: bodyOf(`{"date":"2026-11-14"} 余り`),
				})
			},
			calls: []string{"UpdateResumeBasic(" + user + ", " + testResumeID + `, {"date":"2026-11-14"} 余り)`},
			want:  resumeWant,
		},
		{
			name: "UpdateResumeSummary", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.UpdateResumeSummary(ctx, gen.UpdateResumeSummaryRequestObject{
					ResumeId: testResumeID, Body: bodyOf(`{"summary":"要約"} 余り`),
				})
			},
			calls: []string{"UpdateResumeSummary(" + user + ", " + testResumeID + `, {"summary":"要約"} 余り)`},
			want:  resumeWant,
		},
		{
			name: "UpdateResumeOccupation", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.UpdateResumeOccupation(ctx, gen.UpdateResumeOccupationRequestObject{
					ResumeId: testResumeID, Body: bodyOf(`{"occupation":"qa"} 余り`),
				})
			},
			calls: []string{"UpdateResumeOccupation(" + user + ", " + testResumeID + `, {"occupation":"qa"} 余り)`},
			want:  resumeWant,
		},
		{
			name: "UpdateResumeWorkingConditions", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.UpdateResumeWorkingConditions(ctx, gen.UpdateResumeWorkingConditionsRequestObject{
					ResumeId: testResumeID, Body: bodyOf(`{"availableDays":"週3日"} 余り`),
				})
			},
			calls: []string{"UpdateResumeWorkingConditions(" + user + ", " + testResumeID + `, {"availableDays":"週3日"} 余り)`},
			want:  resumeWant,
		},
		{
			name: "GetResumePdfSettings", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.GetResumePdfSettings(ctx, gen.GetResumePdfSettingsRequestObject{ResumeId: testResumeID})
			},
			calls: []string{"GetResumePdfSettings(" + user + ", " + testResumeID + ")"},
			want: jsonWant(http.StatusOK, `{"layout":"simple","companyPageBreak":false,"fontFamily":"NotoSerifJP",`+
				`"fontSizes":{"title":16,"date":10,"fullName":9,"sectionHeading":11.5},"tableHeaderColor":{"hex":"0a0b0c"}}`),
		},
		{
			name: "UpdateResumePdfSettings", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.UpdateResumePdfSettings(ctx, gen.UpdateResumePdfSettingsRequestObject{
					ResumeId: testResumeID, Body: bodyOf(`{"layout":"compact"} 余り`),
				})
			},
			calls: []string{"UpdateResumePdfSettings(" + user + ", " + testResumeID + `, {"layout":"compact"} 余り)`},
			want:  noContent,
		},
		{
			name: "ExportResume", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.ExportResume(withAccept(ctx, screenMarkdownAccept), gen.ExportResumeRequestObject{ResumeId: testResumeID})
			},
			calls: []string{"ExportResume(" + user + ", " + testResumeID + ", markdown)"},
			want:  exportWant,
		},
		{
			name: "ExportResumeWithSettings", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.ExportResumeWithSettings(ctx, gen.ExportResumeWithSettingsRequestObject{
					ResumeId: testResumeID, Body: bodyOf(`{"format":"pdf"} 余り`),
				})
			},
			calls: []string{"ExportResumeWithSettings(" + user + ", " + testResumeID + `, {"format":"pdf"} 余り)`},
			want:  exportWant,
		},
		{
			name: "BackupResume", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.BackupResume(ctx, gen.BackupResumeRequestObject{ResumeId: testResumeID})
			},
			calls: []string{"BackupResume(" + user + ", " + testResumeID + ")"},
			want:  exportWant,
		},
		{
			name: "RestoreResume", needsLogin: true,
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.RestoreResume(ctx, gen.RestoreResumeRequestObject{Body: bodyOf(`{"version":"1.0"} 余り`)})
			},
			calls: []string{"RestoreResume(" + user + `, {"version":"1.0"} 余り)`},
			want:  createdWant,
		},
	}
	for _, it := range itemOps() {
		createBody := `{"create":"` + it.name + `"}`
		updateBody := `{"update":"` + it.name + `"}`
		ops = append(ops,
			resumeOp{
				name: "Create" + it.name, needsLogin: true,
				call: func(ctx context.Context, h *resumeHandlers) (any, error) {
					return it.create(ctx, h, createBody)
				},
				calls: []string{"Create" + it.name + "(" + user + ", " + testResumeID + ", " + createBody + ")"},
				want:  createdWant,
			},
			resumeOp{
				name: "Update" + it.name, needsLogin: true,
				call: func(ctx context.Context, h *resumeHandlers) (any, error) {
					return it.update(ctx, h, it.itemID, updateBody)
				},
				calls: []string{"Update" + it.name + "(" + user + ", " + testResumeID + ", " + it.itemID + ", " + updateBody + ")"},
				want:  resumeWant,
			},
			resumeOp{
				name: "Delete" + it.name, needsLogin: true,
				call: func(ctx context.Context, h *resumeHandlers) (any, error) {
					return it.delete(ctx, h, it.itemID)
				},
				calls: []string{"Delete" + it.name + "(" + user + ", " + testResumeID + ", " + it.itemID + ")"},
				want:  noContent,
			},
		)
	}
	return ops
}

func newFakeResumes() *fakeResumes {
	return &fakeResumes{
		resume: fullResume(),
		list:   listedResumes(),
		names:  []string{"基本情報技術者試験", "<応用&>"},
		master: fullMaster(),
		export: resume.Export{Body: []byte(fakeExportBody), ContentType: "application/pdf", FileName: "職務経歴書<&>.pdf"},
	}
}

func checkResumeCalls(t *testing.T, name string, f *fakeResumes, want ...string) {
	t.Helper()
	if len(f.calls) == 0 && len(want) == 0 {
		return
	}
	if !reflect.DeepEqual(f.calls, want) {
		t.Errorf("%s の処理の呼び出し = %q, want %q", name, f.calls, want)
	}
}

// TestResumeHandlers_SuccessResponses は、経歴書の受け口の35の操作が、受け口の節の表のとおりの状態の番号と本文で答える
// ことを確かめる。マスタは 200 と名前の並びか6つの大分類、一覧は 200 と id と名前と日時の並び、
// 作成と項目の作成は 201 と経歴書、取得と更新は 200 と経歴書、削除は 204 と空の本文で答える。受け口は、ログインした
// 利用者の ID と、経路の値と、本文を読まずにそのまま処理に渡す。処理が *auth.Error を返せば、authErrorResponse の
// 形で答え、ほかの誤りは、生成したコードの誤りの処理に渡す。ログインした利用者の ID が
// context に無いときは、処理を呼ばずに errNoLoginUser を返す。
func TestResumeHandlers_SuccessResponses(t *testing.T) {
	ops := resumeOps()
	if len(ops) != 35 {
		t.Fatalf("操作の数 = %d, want 35", len(ops))
	}
	business := auth.ErrBusiness("業務の誤りの文言")
	for _, op := range ops {
		for _, secure := range []bool{false, true} {
			name := fmt.Sprintf("%s(secure=%v)", op.name, secure)
			f := newFakeResumes()
			resp, err := op.call(loggedIn(), newResumeHandlers(f, secure))
			checkResponse(t, name+" の成功", handled(t, resp, err), op.want)
			checkResumeCalls(t, name+" の成功", f, op.calls...)

			f = newFakeResumes()
			f.errs = map[string]error{op.name: business}
			resp, err = op.call(loggedIn(), newResumeHandlers(f, secure))
			checkResponse(t, name+" の *auth.Error", handled(t, resp, err), errorWant(t, business, secure))
			checkResumeCalls(t, name+" の *auth.Error", f, op.calls...)

			f = newFakeResumes()
			f.errs = map[string]error{op.name: fmt.Errorf("包む: %w", errTestBoom)}
			if _, err = op.call(loggedIn(), newResumeHandlers(f, secure)); !errors.Is(err, errTestBoom) {
				t.Errorf("%s のほかの誤り = %v, want %v を包んだ誤り", name, err, errTestBoom)
			}
		}
		if !op.needsLogin {
			continue
		}
		f := newFakeResumes()
		if _, err := op.call(context.Background(), newResumeHandlers(f, false)); !errors.Is(err, errNoLoginUser) {
			t.Errorf("%s のログインした利用者の無い context の誤り = %v, want %v", op.name, err, errNoLoginUser)
		}
		checkResumeCalls(t, op.name+" のログインした利用者の無い context", f)
	}
}

// TestResumeHandlers_EmptyLists は、マスタの名前と一覧が空のときに、null でなく空の並びで答えることを確かめる。
func TestResumeHandlers_EmptyLists(t *testing.T) {
	for _, op := range resumeOps()[:4] {
		if op.name == "ListTechStacks" {
			continue
		}
		f := newFakeResumes()
		f.names, f.list = nil, nil
		resp, err := op.call(loggedIn(), newResumeHandlers(f, false))
		want := jsonWant(http.StatusOK, `{"names":[]}`)
		if op.name == "ListResumes" {
			want = jsonWant(http.StatusOK, `{"resumes":[]}`)
		}
		checkResponse(t, op.name+" の空の結果", handled(t, resp, err), want)
	}
}

// 空の文字の姓と名は、値があるので書く。
func TestResumeHandlers_OmitEmpty(t *testing.T) {
	r := resume.Resume{
		ID: uuid.MustParse(testResumeID), Name: "空", Date: resume.Date{Year: 2026, Month: time.January, Day: 2},
		CreatedAt: time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC), UpdatedAt: time.Date(2026, 1, 2, 3, 4, 6, 0, time.UTC),
		Careers: []resume.Career{}, Certifications: []resume.Certification{}, SnsPlatforms: []resume.SnsPlatform{},
	}
	f := newFakeResumes()
	f.resume = r
	resp, err := newResumeHandlers(f, false).GetResume(loggedIn(), gen.GetResumeRequestObject{ResumeId: testResumeID})
	checkResponse(t, "値の無い姓と名と項目の無い欄", handled(t, resp, err), jsonWant(http.StatusOK,
		`{"id":"00000000-0000-4000-8000-000000000301","resumeName":"空","date":"2026-01-02",`+
			`"createdAt":"2026-01-02T03:04:05","updatedAt":"2026-01-02T03:04:06"}`))

	r.LastName, r.FirstName = strp(""), strp("名")
	f.resume = r
	resp, err = newResumeHandlers(f, false).GetResume(loggedIn(), gen.GetResumeRequestObject{ResumeId: testResumeID})
	checkResponse(t, "空の文字の姓", handled(t, resp, err), jsonWant(http.StatusOK,
		`{"id":"00000000-0000-4000-8000-000000000301","resumeName":"空","date":"2026-01-02","lastName":"","firstName":"名",`+
			`"createdAt":"2026-01-02T03:04:05","updatedAt":"2026-01-02T03:04:06"}`))
}

// systemTest と maintenance の値を入れ替えると、画面が総合テストと運用・保守のチェックを入れ替えて出す。
func TestResumeHandlers_Process(t *testing.T) {
	cases := []struct {
		process resume.Process
		want    string
	}{
		{
			process: resume.Process{SystemTest: true},
			want: `{"requirements":false,"basicDesign":false,"detailedDesign":false,"implementation":false,` +
				`"integrationTest":false,"maintenance":false,"systemTest":true}`,
		},
		{
			process: resume.Process{Maintenance: true},
			want: `{"requirements":false,"basicDesign":false,"detailedDesign":false,"implementation":false,` +
				`"integrationTest":false,"maintenance":true,"systemTest":false}`,
		},
		{
			process: resume.Process{Requirements: true, BasicDesign: true, DetailedDesign: true, Implementation: true, IntegrationTest: true},
			want: `{"requirements":true,"basicDesign":true,"detailedDesign":true,"implementation":true,` +
				`"integrationTest":true,"maintenance":false,"systemTest":false}`,
		},
	}
	for _, c := range cases {
		r := fullResume()
		r.Projects[0].Process = c.process
		f := newFakeResumes()
		f.resume = r
		resp, err := newResumeHandlers(f, false).GetResume(loggedIn(), gen.GetResumeRequestObject{ResumeId: testResumeID})
		got := handled(t, resp, err)
		var body struct {
			Projects []struct {
				Process json.RawMessage `json:"process"`
			} `json:"projects"`
		}
		if err := json.Unmarshal([]byte(got.body), &body); err != nil || len(body.Projects) != 1 {
			t.Fatalf("答えの本文を読めない: %v %s", err, got.body)
		}
		if string(body.Projects[0].Process) != c.want {
			t.Errorf("工程 %+v の答え = %s, want %s", c.process, body.Projects[0].Process, c.want)
		}
	}
}

// 秒は 0 でも書き、秒より細かい部分は末尾の 0 を落とし、0 なら書かない。
// Service が返した丸める前の値はナノ秒まで、データベースから読んだ値はマイクロ秒まで書く。時間帯は変えず、値の
// 壁時計の時刻を書く。
func TestResumeHandlers_DateTimeFormat(t *testing.T) {
	type stamps struct{ created, updated time.Time }
	cases := []struct {
		name  string
		at    stamps
		call  func(ctx context.Context, h *resumeHandlers) (any, error)
		wantC string
		wantU string
	}{
		{
			name: "経歴書の作成(丸める前の値)",
			at: stamps{
				time.Date(2026, 11, 14, 10, 23, 45, 123456500, jst),
				time.Date(2026, 11, 14, 10, 23, 45, 123456500, jst),
			},
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.CreateResume(ctx, gen.CreateResumeRequestObject{Body: bodyOf(`{}`)})
			},
			wantC: "2026-11-14T10:23:45.1234565", wantU: "2026-11-14T10:23:45.1234565",
		},
		{
			name: "職歴の更新(作成はデータベースの値、更新は丸める前の値)",
			at: stamps{
				time.Date(2026, 11, 1, 0, 0, 0, 123457000, time.UTC),
				time.Date(2026, 11, 14, 23, 59, 59, 999999999, jst),
			},
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.UpdateCareer(ctx, gen.UpdateCareerRequestObject{
					ResumeId: testResumeID, CareerId: itemID(401).String(), Body: bodyOf(`{}`),
				})
			},
			wantC: "2026-11-01T00:00:00.123457", wantU: "2026-11-14T23:59:59.999999999",
		},
		{
			name: "経歴書1件の取得(データベースの値)",
			at: stamps{
				time.Date(2026, 11, 2, 9, 5, 0, 0, time.UTC),
				time.Date(2026, 11, 3, 9, 5, 7, 100000000, time.UTC),
			},
			call: func(ctx context.Context, h *resumeHandlers) (any, error) {
				return h.GetResume(ctx, gen.GetResumeRequestObject{ResumeId: testResumeID})
			},
			wantC: "2026-11-02T09:05:00", wantU: "2026-11-03T09:05:07.1",
		},
	}
	for _, c := range cases {
		r := fullResume()
		r.CreatedAt, r.UpdatedAt = c.at.created, c.at.updated
		f := newFakeResumes()
		f.resume = r
		resp, err := c.call(loggedIn(), newResumeHandlers(f, false))
		got := handled(t, resp, err)
		var body struct {
			CreatedAt string `json:"createdAt"`
			UpdatedAt string `json:"updatedAt"`
		}
		if err := json.Unmarshal([]byte(got.body), &body); err != nil {
			t.Fatalf("%s の本文を読めない: %v", c.name, err)
		}
		if body.CreatedAt != c.wantC || body.UpdatedAt != c.wantU {
			t.Errorf("%s の日時 = %q %q, want %q %q", c.name, body.CreatedAt, body.UpdatedAt, c.wantC, c.wantU)
		}
	}
}

// TestResumeHandlers_UnreadableItemID は、項目の ID が UUID として読めない項目の更新と削除の要求で、受け口が ID を読まずに
// 文字のまま処理に渡し、処理が返した無い項目の誤りを、無い項目と同じ 404 と欄ごとの文言で答えることを確かめる。
func TestResumeHandlers_UnreadableItemID(t *testing.T) {
	user := handlerUserID.String()
	for _, it := range itemOps() {
		for _, raw := range []string{"not-a-uuid", "1-2-3-4-5", ""} {
			notFound := &auth.Error{Status: http.StatusNotFound, Message: it.notFound, Errors: map[string][]string{}}
			want := jsonWant(http.StatusNotFound, `{"message":"`+it.notFound+`","errors":{}}`)

			f := newFakeResumes()
			f.errs = map[string]error{"Update" + it.name: notFound}
			resp, err := it.update(loggedIn(), newResumeHandlers(f, false), raw, `{}`)
			checkResponse(t, fmt.Sprintf("%s の更新の ID %q", it.name, raw), handled(t, resp, err), want)
			checkResumeCalls(t, fmt.Sprintf("%s の更新の ID %q", it.name, raw), f,
				"Update"+it.name+"("+user+", "+testResumeID+", "+raw+", {})")

			f = newFakeResumes()
			f.errs = map[string]error{"Delete" + it.name: notFound}
			resp, err = it.delete(loggedIn(), newResumeHandlers(f, false), raw)
			checkResponse(t, fmt.Sprintf("%s の削除の ID %q", it.name, raw), handled(t, resp, err), want)
			checkResumeCalls(t, fmt.Sprintf("%s の削除の ID %q", it.name, raw), f,
				"Delete"+it.name+"("+user+", "+testResumeID+", "+raw+")")
		}
	}
}

// TestResumeResponses_AllOperationsWrite は、経歴書の35の操作の応答のインタフェースのどのメソッドで書いても、状態の番号と、
// Content-Type と、本文を書くことを確かめる。
func TestResumeResponses_AllOperationsWrite(t *testing.T) {
	r := authJSON(http.StatusCreated, map[string]string{"a": "<&>"})
	want := wantResponse{status: http.StatusCreated, contentType: "application/json", body: `{"a":"\u003c\u0026\u003e"}`}
	visits := map[string]func(http.ResponseWriter) error{
		"ListCertificationNames":        r.VisitListCertificationNamesResponse,
		"ListSnsPlatformNames":          r.VisitListSnsPlatformNamesResponse,
		"ListTechStacks":                r.VisitListTechStacksResponse,
		"ListResumes":                   r.VisitListResumesResponse,
		"CreateResume":                  r.VisitCreateResumeResponse,
		"GetResume":                     r.VisitGetResumeResponse,
		"DeleteResume":                  r.VisitDeleteResumeResponse,
		"UpdateResumeBasic":             r.VisitUpdateResumeBasicResponse,
		"UpdateResumeSummary":           r.VisitUpdateResumeSummaryResponse,
		"UpdateResumeOccupation":        r.VisitUpdateResumeOccupationResponse,
		"UpdateResumeWorkingConditions": r.VisitUpdateResumeWorkingConditionsResponse,
		"GetResumePdfSettings":          r.VisitGetResumePdfSettingsResponse,
		"UpdateResumePdfSettings":       r.VisitUpdateResumePdfSettingsResponse,
		"CreateCareer":                  r.VisitCreateCareerResponse,
		"UpdateCareer":                  r.VisitUpdateCareerResponse,
		"DeleteCareer":                  r.VisitDeleteCareerResponse,
		"CreateProject":                 r.VisitCreateProjectResponse,
		"UpdateProject":                 r.VisitUpdateProjectResponse,
		"DeleteProject":                 r.VisitDeleteProjectResponse,
		"CreateCertification":           r.VisitCreateCertificationResponse,
		"UpdateCertification":           r.VisitUpdateCertificationResponse,
		"DeleteCertification":           r.VisitDeleteCertificationResponse,
		"CreatePortfolio":               r.VisitCreatePortfolioResponse,
		"UpdatePortfolio":               r.VisitUpdatePortfolioResponse,
		"DeletePortfolio":               r.VisitDeletePortfolioResponse,
		"CreateSnsPlatform":             r.VisitCreateSnsPlatformResponse,
		"UpdateSnsPlatform":             r.VisitUpdateSnsPlatformResponse,
		"DeleteSnsPlatform":             r.VisitDeleteSnsPlatformResponse,
		"CreateSelfPromotion":           r.VisitCreateSelfPromotionResponse,
		"UpdateSelfPromotion":           r.VisitUpdateSelfPromotionResponse,
		"DeleteSelfPromotion":           r.VisitDeleteSelfPromotionResponse,
		"ExportResume":                  r.VisitExportResumeResponse,
		"ExportResumeWithSettings":      r.VisitExportResumeWithSettingsResponse,
		"BackupResume":                  r.VisitBackupResumeResponse,
		"RestoreResume":                 r.VisitRestoreResumeResponse,
	}
	if len(visits) != 35 {
		t.Fatalf("メソッドの数 = %d, want 35", len(visits))
	}
	for name, visit := range visits {
		checkResponse(t, name, recordResponse(t, visit), want)
	}
}

const routeCSRF = "resume-route-csrf"

// 認証の処理には、つながらないデータベースを渡す。
func resumeServer(t *testing.T, svc ResumeService, userID uuid.UUID) http.Handler {
	t.Helper()
	pool, err := pgxpool.New(t.Context(), "postgres://keirekipro@127.0.0.1:1/keirekipro?connect_timeout=2")
	if err != nil {
		t.Fatalf("接続の束を作れません: %v", err)
	}
	t.Cleanup(pool.Close)
	return New(Options{
		Logger: slog.New(slog.DiscardHandler),
		Identify: func(next http.Handler) http.Handler {
			return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				next.ServeHTTP(w, r.WithContext(authctx.With(r.Context(), userID, []string{"USER"})))
			})
		},
		Auth: auth.RequireLogin(),
		AuthHandlers: auth.New(auth.Deps{
			Pool: pool, JWT: config.JWT{Secret: strings.Repeat("k", 64), AccessTokenValidity: time.Hour},
		}),
		ResumeHandlers: svc,
	})
}

// body が nil なら本文を付けない。accept の値は、1つずつ Accept の行にする。
func sendRoute(h http.Handler, method, path string, body *string, accept ...string) *httptest.ResponseRecorder {
	var reader io.Reader
	if body != nil {
		reader = strings.NewReader(*body)
	}
	req := httptest.NewRequest(method, path, reader)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Cookie", "XSRF-TOKEN="+routeCSRF)
	req.Header.Set("X-XSRF-TOKEN", routeCSRF)
	for _, a := range accept {
		req.Header.Add("Accept", a)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

type resumeRoute struct {
	name, method, path, body, call string
}

// 設定を付けない出力は、画面と同じ Accept の行を付けて送る。
func (rt resumeRoute) accept() []string {
	if rt.name == "ExportResume" {
		return []string{screenMarkdownAccept}
	}
	return nil
}

func resumeRoutes() []resumeRoute {
	user := handlerUserID.String()
	base := "/api/resumes/" + testResumeID
	routes := []resumeRoute{
		{"ListCertificationNames", http.MethodGet, "/api/certifications", "", "ListCertificationNames()"},
		{"ListSnsPlatformNames", http.MethodGet, "/api/sns-platforms", "", "ListSnsPlatformNames()"},
		{"ListTechStacks", http.MethodGet, "/api/tech-stacks", "", "ListTechStacks()"},
		{"ListResumes", http.MethodGet, "/api/resumes", "", "ListResumes(" + user + ")"},
		{
			"CreateResume", http.MethodPost, "/api/resumes", `{"resumeName":"作成"}`,
			"CreateResume(" + user + `, {"resumeName":"作成"})`,
		},
		{"GetResume", http.MethodGet, base, "", "GetResume(" + user + ", " + testResumeID + ")"},
		{"DeleteResume", http.MethodDelete, base, "", "DeleteResume(" + user + ", " + testResumeID + ")"},
		{
			"UpdateResumeBasic", http.MethodPut, base + "/basic", `{"date":"2026-11-14"}`,
			"UpdateResumeBasic(" + user + ", " + testResumeID + `, {"date":"2026-11-14"})`,
		},
		{
			"UpdateResumeSummary", http.MethodPut, base + "/summary", `{"summary":"要約"}`,
			"UpdateResumeSummary(" + user + ", " + testResumeID + `, {"summary":"要約"})`,
		},
		{
			"UpdateResumeOccupation", http.MethodPut, base + "/occupation", `{"occupation":"qa"}`,
			"UpdateResumeOccupation(" + user + ", " + testResumeID + `, {"occupation":"qa"})`,
		},
		{
			"UpdateResumeWorkingConditions", http.MethodPut, base + "/working-conditions", `{"availableDays":"週3日"}`,
			"UpdateResumeWorkingConditions(" + user + ", " + testResumeID + `, {"availableDays":"週3日"})`,
		},
		{"GetResumePdfSettings", http.MethodGet, base + "/pdf-settings", "", "GetResumePdfSettings(" + user + ", " + testResumeID + ")"},
		{
			"UpdateResumePdfSettings", http.MethodPut, base + "/pdf-settings", `{"layout":"compact"}`,
			"UpdateResumePdfSettings(" + user + ", " + testResumeID + `, {"layout":"compact"})`,
		},
		{"ExportResume", http.MethodGet, base + "/export", "", "ExportResume(" + user + ", " + testResumeID + ", markdown)"},
		{
			"ExportResumeWithSettings", http.MethodPost, base + "/export", `{"format":"pdf"}`,
			"ExportResumeWithSettings(" + user + ", " + testResumeID + `, {"format":"pdf"})`,
		},
		{"BackupResume", http.MethodGet, base + "/backup", "", "BackupResume(" + user + ", " + testResumeID + ")"},
		{
			"RestoreResume", http.MethodPost, "/api/resumes/restore", `{"version":"1.0"}`,
			"RestoreResume(" + user + `, {"version":"1.0"})`,
		},
	}
	segments := map[string]string{
		"Career": "careers", "Project": "projects", "Certification": "certifications",
		"Portfolio": "portfolios", "SnsPlatform": "sns-platforms", "SelfPromotion": "self-promotions",
	}
	for _, it := range itemOps() {
		list := base + "/" + segments[it.name]
		item := list + "/" + it.itemID
		createBody := `{"create":"` + it.name + `"}`
		updateBody := `{"update":"` + it.name + `"}`
		routes = append(routes,
			resumeRoute{
				"Create" + it.name, http.MethodPost, list, createBody,
				"Create" + it.name + "(" + user + ", " + testResumeID + ", " + createBody + ")",
			},
			resumeRoute{
				"Update" + it.name, http.MethodPut, item, updateBody,
				"Update" + it.name + "(" + user + ", " + testResumeID + ", " + it.itemID + ", " + updateBody + ")",
			},
			resumeRoute{
				"Delete" + it.name, http.MethodDelete, item, "",
				"Delete" + it.name + "(" + user + ", " + testResumeID + ", " + it.itemID + ")",
			},
		)
	}
	return routes
}

// TestResumeRoutes_Wired は、New に ResumeHandlers を渡すと、仕様書の経路への35の操作の要求が経歴書の受け口に届き、
// 受け口の答えで答えることを確かめる。
func TestResumeRoutes_Wired(t *testing.T) {
	wants := map[string]wantResponse{}
	for _, op := range resumeOps() {
		wants[op.name] = op.want
	}
	routes := resumeRoutes()
	if len(routes) != 35 || len(wants) != 35 {
		t.Fatalf("操作の数 = 経路 %d、受け口 %d, want 35", len(routes), len(wants))
	}
	for _, rt := range routes {
		t.Run(rt.name, func(t *testing.T) {
			want, ok := wants[rt.name]
			if !ok {
				t.Fatalf("操作 %s が resumeOps に無い", rt.name)
			}
			svc := newFakeResumes()
			rec := sendRoute(resumeServer(t, svc, handlerUserID), rt.method, rt.path, &rt.body, rt.accept()...)
			if rec.Code != want.status || rec.Body.String() != want.body {
				t.Errorf("応答 = %d %s, want %d %s", rec.Code, rec.Body.String(), want.status, want.body)
			}
			if want.contentType != "" && rec.Header().Get("Content-Type") != want.contentType {
				t.Errorf("Content-Type = %q, want %q", rec.Header().Get("Content-Type"), want.contentType)
			}
			checkResumeCalls(t, rt.name, svc, rt.call)
		})
	}
}

type wholeBodyRoute struct {
	name     string
	endpoint string
	obj      string
	// created は、obj を受けて作ったときの答えの本文を、maskWholeBody の置き換えの形の JSON で書いたものである。
	created string
	// db は、obj を受けて作ったときに、データベースに書く行である。表の名前ごとに、列の名前と値を持つ。
	db   map[string]map[string]any
	null string
}

var wholeBodyRoutes = []wholeBodyRoute{
	{
		name:     "resume",
		endpoint: "POST /api/resumes",
		obj:      `{"resumeName":"余り"}`,
		created:  `{"date":"<today>","id":"<resumeId>","resumeName":"余り"}`,
		db:       map[string]map[string]any{"resumes": {"name": "余り", "first_name": nil, "last_name": nil}},
		null:     `{"errors":{"resumeName":["職務経歴書名は入力必須です。"]},"message":"入力エラーがあります。"}`,
	},
	{
		name:     "career",
		endpoint: "POST /api/resumes/{resumeId}/careers",
		obj:      `{"companyName":"A社","startDate":"2020-01","endDate":null,"isActive":true}`,
		created: `{"careers":[{"active":true,"companyName":"A社","contractType":"employee","endDate":null,"id":"<itemId>","startDate":"2020-01"}],` +
			`"date":"1900-01-01","firstName":"太郎","id":"<resumeId>","lastName":"山田","resumeName":"控えの経歴書"}`,
		db: map[string]map[string]any{"careers": {
			"company_name": "A社", "end_date": nil, "is_active": true, "start_date": "2020-01-01",
		}},
		null: `{"errors":{"companyName":["会社名は入力必須です。"],"isActive":["在籍中は入力必須です。"],` +
			`"startDate":["開始年月は入力必須です。"]},"message":"入力エラーがあります。"}`,
	},
}

const wholeBodyUnreadable = `{"errors":{},"message":"入力エラーがあります。"}`

// wholeBodyShapes は、本文の全体の形である。生成したコードは、本文の最初の値を encoding/json の Decoder で読み、
// 最初の値のあとの余りを読まない。created が真の形は、obj を受けて作る。偽の形は、読めない本文として断る。
var wholeBodyShapes = []struct {
	name    string
	body    func(obj string) *string
	created bool
}{
	{"trailing-garbage", func(obj string) *string { return ptr(obj + " xyz") }, true},
	{"trailing-object", func(obj string) *string { return ptr(obj + `{"a":1}`) }, true},
	{"trailing-bracket", func(obj string) *string { return ptr(obj + " ]") }, true},
	{"trailing-comma", func(obj string) *string { return ptr(obj + ",") }, true},
	{"trailing-newlines", func(obj string) *string { return ptr(obj + "\n\n") }, true},
	{"leading-spaces", func(obj string) *string { return ptr("  \n" + obj) }, true},
	{"empty", func(string) *string { return nil }, false},
	{"blank", func(string) *string { return ptr("  \n") }, false},
	{"array", func(string) *string { return ptr("[]") }, false},
	{"array-of-object", func(obj string) *string { return ptr("[" + obj + "]") }, false},
	{"string", func(string) *string { return ptr(`"文字列"`) }, false},
	{"number", func(string) *string { return ptr("123") }, false},
	{"true", func(string) *string { return ptr("true") }, false},
	{"truncated", func(obj string) *string { return ptr(strings.TrimSuffix(obj, "}")) }, false},
	{"invalid-json", func(string) *string { return ptr(`{key:"x"}`) }, false},
	// 本文の全体が null のときは、encoding/json のとおりにすべての欄の値が無いことにして、入力の検査の誤りで答える。
	{"null", func(string) *string { return ptr("null") }, false},
}

// wholeBodyTables は、wholeBodyRoute の db に書いた表の、ログインした利用者の行を選ぶ問い合わせである。
var wholeBodyTables = map[string]string{
	"resumes": "SELECT to_jsonb(t) FROM resumes t WHERE t.user_id = $1",
	"careers": "SELECT to_jsonb(t) FROM careers t JOIN resumes r ON r.id = t.resume_id WHERE r.user_id = $1",
}

// 本文の全体の扱いは、internal/resume の本文の読み手ではなく、生成したコードが決める。
func TestResumeRoutes_WholeBody(t *testing.T) {
	pool := startResumeDB(t)
	svc := resume.New(resume.Deps{Pool: pool, Now: time.Now})
	for _, route := range wholeBodyRoutes {
		for _, shape := range wholeBodyShapes {
			t.Run(route.name+"-"+shape.name, func(t *testing.T) {
				userID, resumeID := seedWholeBody(t, pool, route.endpoint)
				method, path, _ := strings.Cut(strings.ReplaceAll(route.endpoint, "{resumeId}", resumeID), " ")
				before := time.Now().In(jst).Format(time.DateOnly)
				rec := sendRoute(resumeServer(t, svc, userID), method, path, shape.body(route.obj))
				after := time.Now().In(jst).Format(time.DateOnly)

				status, want := http.StatusBadRequest, wholeBodyUnreadable
				switch {
				case shape.created:
					status, want = http.StatusCreated, route.created
				case shape.name == "null":
					want = route.null
				}
				checkWholeBodyResponse(t, rec, status, want, resumeID, before, after)
				if !shape.created {
					return
				}
				for table, cols := range route.db {
					var row map[string]any
					if err := pool.QueryRow(t.Context(), wholeBodyTables[table], userID).Scan(&row); err != nil {
						t.Fatalf("表 %s の行を読めません: %v", table, err)
					}
					for column, v := range cols {
						if !reflect.DeepEqual(row[column], v) {
							t.Errorf("%s.%s = %v, want %v", table, column, row[column], v)
						}
					}
				}
			})
		}
	}
}

// 答えの本文は、作成と更新の日時を除き、経歴書の ID を <resumeId>、ほかの ID を <itemId>、今日の日付を <today> に
// 置き換えて比べる。
func checkWholeBodyResponse(
	t *testing.T, rec *httptest.ResponseRecorder, status int, want, resumeID, before, after string,
) {
	t.Helper()
	if rec.Code != status {
		t.Errorf("状態の番号 = %d, want %d", rec.Code, status)
	}
	var got any
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatalf("本文 %q を JSON として読めない", rec.Body.String())
	}
	if m, ok := got.(map[string]any); ok {
		delete(m, "createdAt")
		delete(m, "updatedAt")
		if id, ok := m["id"].(string); ok && resumeID == "" {
			resumeID = id
		}
	}
	got = maskWholeBody(got, resumeID, before, after)
	var wantValue any
	if err := json.Unmarshal([]byte(want), &wantValue); err != nil {
		t.Fatalf("表の答え %s が JSON でない: %v", want, err)
	}
	if !reflect.DeepEqual(got, wantValue) {
		gotJSON, _ := json.Marshal(got)
		t.Errorf("本文 = %s, want %s", gotJSON, want)
	}
}

func maskWholeBody(v any, resumeID, before, after string) any {
	switch x := v.(type) {
	case map[string]any:
		for k, e := range x {
			x[k] = maskWholeBody(e, resumeID, before, after)
		}
	case []any:
		for i, e := range x {
			x[i] = maskWholeBody(e, resumeID, before, after)
		}
	case string:
		if x == resumeID {
			return "<resumeId>"
		}
		if _, err := uuid.Parse(x); err == nil {
			return "<itemId>"
		}
		if x == before || x == after {
			return "<today>"
		}
	}
	return v
}

// 職歴の追加の本文なら、項目の無い経歴書も足し、その ID を返す。
func seedWholeBody(t *testing.T, pool *pgxpool.Pool, endpoint string) (uuid.UUID, string) {
	t.Helper()
	userID := uuid.New()
	if _, err := pool.Exec(t.Context(),
		`INSERT INTO users (id, created_at, updated_at) VALUES ($1, now(), now())`, userID); err != nil {
		t.Fatalf("利用者の行を足せません: %v", err)
	}
	if !strings.Contains(endpoint, "{resumeId}") {
		return userID, ""
	}
	resumeID := uuid.New()
	if _, err := pool.Exec(t.Context(),
		`INSERT INTO resumes (id, user_id, name, date, last_name, first_name, created_at, updated_at)
		 VALUES ($1, $2, '控えの経歴書', '1900-01-01', '山田', '太郎', now(), now())`, resumeID, userID); err != nil {
		t.Fatalf("経歴書の行を足せません: %v", err)
	}
	return userID, resumeID.String()
}

// Docker が無いときは、テストを飛ばさずに失敗させる。
func startResumeDB(t *testing.T) *pgxpool.Pool {
	t.Helper()
	ctx := t.Context()
	pg, err := postgres.Run(ctx, "postgres:17.11-alpine",
		postgres.WithDatabase("keireki_pro"),
		postgres.WithUsername("postgres"),
		postgres.WithPassword("postgres"),
		postgres.BasicWaitStrategies(),
	)
	t.Cleanup(func() {
		if err := testcontainers.TerminateContainer(pg); err != nil {
			t.Errorf("Postgres のコンテナを止められません: %v", err)
		}
	})
	if err != nil {
		t.Fatalf("Postgres のコンテナを動かせません: %v", err)
	}
	endpoint, err := pg.PortEndpoint(ctx, "5432/tcp", "")
	if err != nil {
		t.Fatalf("テストの Postgres のつなぎ先を読めません: %v", err)
	}
	host, portText, err := net.SplitHostPort(endpoint)
	if err != nil {
		t.Fatalf("つなぎ先 %s を読めません: %v", endpoint, err)
	}
	port, err := strconv.Atoi(portText)
	if err != nil {
		t.Fatalf("ポート %s を読めません: %v", portText, err)
	}
	opts := database.Options{Host: host, Port: port, Database: "keireki_pro", User: "postgres", Password: "postgres"}
	admin, err := database.Open(ctx, opts)
	if err != nil {
		t.Fatalf("Postgres につなげません: %v", err)
	}
	t.Cleanup(admin.Close)
	files, err := backend.Migrations()
	if err != nil {
		t.Fatalf("マイグレーションのファイルを読めません: %v", err)
	}
	if _, err := migrate.Run(ctx, admin, files, migrate.Apply); err != nil {
		t.Fatalf("マイグレーションを流せません: %v", err)
	}
	opts.User, opts.Password = "keirekipro_app", "keirekipro_app"
	if err := migrate.GrantApp(ctx, admin, opts.User, opts.Password); err != nil {
		t.Fatalf("アプリの利用者の権限を付けられません: %v", err)
	}
	pool, err := database.Open(ctx, opts)
	if err != nil {
		t.Fatalf("アプリの利用者で Postgres につなげません: %v", err)
	}
	t.Cleanup(pool.Close)
	return pool
}

// screenMarkdownAccept は、画面が設定を付けない出力で送る Accept の行である。
const screenMarkdownAccept = "text/markdown, application/json"

// 受け口が本文を読まずに書くことを確かめるため、UTF-8 として読めないバイトを入れる。
const fakeExportBody = "%PDF-1.7\n\x00\xff出力"

func withAccept(ctx context.Context, lines ...string) context.Context {
	return context.WithValue(ctx, authRequestKey{}, authRequestInfo{accept: lines})
}

// want が空なら 406 で答える。accept が nil なら Accept の行を付けない。
type exportAcceptCase struct {
	name   string
	accept []string
	want   resume.ExportFormat
}

// TestExportHandlers_AcceptSelectsFormat は、設定を付けない出力の受け口が、Accept の行を型の並びとして読み、型が
// application/pdf の値があれば PDF、無くて型が text/markdown の値があれば Markdown を選んで処理を呼ぶことを確かめる。どちらも無いときと、Accept の行を読めないときは、経歴書を読まずに 406 と
// 「対応していない形式が指定されました。」で答える。型は大文字と小文字を区別せずに比べ、型の
// 字の並びの一部や引数の値に書いた型では選ばない。Accept の行が2つある要求では、行をすべて読む。
func TestExportHandlers_AcceptSelectsFormat(t *testing.T) {
	cases := []exportAcceptCase{
		{"画面の Markdown", []string{screenMarkdownAccept}, resume.ExportMarkdown},
		{"PDF", []string{"application/pdf, application/json"}, resume.ExportPDF},
		{"PDF だけ", []string{"application/pdf"}, resume.ExportPDF},
		{"Markdown が先でも PDF", []string{"text/markdown, application/pdf"}, resume.ExportPDF},
		{"引数の付いた Markdown", []string{"text/markdown;charset=utf-8"}, resume.ExportMarkdown},
		{"q が0の PDF", []string{"application/pdf;q=0"}, resume.ExportPDF},
		{"前後に空白", []string{"  application/pdf  "}, resume.ExportPDF},
		{"Accept が無い", nil, ""},
		{"空の Accept", []string{""}, ""},
		{"*/*", []string{"*/*"}, ""},
		{"application/json だけ", []string{"application/json"}, ""},
		{"application/*", []string{"application/*"}, ""},
		{"text/*", []string{"text/*"}, ""},
		{"型だけの値の付いた PDF", []string{"application/pdf, application"}, resume.ExportPDF},
		{"51の型", []string{strings.Repeat("text/plain, ", 50) + "application/pdf"}, resume.ExportPDF},
		{"大文字の PDF", []string{"APPLICATION/PDF"}, resume.ExportPDF},
		{"大文字の混じる Markdown", []string{"Text/Markdown"}, resume.ExportMarkdown},
		{"application/pdf で始まる別の型", []string{"application/pdfa"}, ""},
		{"application/pdf で終わる別の型", []string{"x-application/pdf"}, ""},
		{"text/markdown で始まる別の型", []string{"text/markdown-x"}, ""},
		{"引数の値に書いた PDF", []string{`text/plain;note="application/pdf"`}, ""},
		{"読めない型の付いた Markdown", []string{"text/markdown, @"}, ""},
		{"読めない値の付いた PDF", []string{"application/pdf, /pdf"}, ""},
		{"2行目の PDF", []string{"text/plain", "application/pdf"}, resume.ExportPDF},
		{"2行目の Markdown", []string{"application/json", "text/markdown"}, resume.ExportMarkdown},
		{"2行目が読めない", []string{"application/pdf", "@"}, ""},
	}
	user := handlerUserID.String()
	notAcceptable := jsonWant(http.StatusNotAcceptable, `{"message":"対応していない形式が指定されました。","errors":{}}`)
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			f := newFakeResumes()
			resp, err := newResumeHandlers(f, false).ExportResume(
				withAccept(loggedIn(), c.accept...), gen.ExportResumeRequestObject{ResumeId: testResumeID},
			)
			got := handled(t, resp, err)
			if c.want == "" {
				checkResponse(t, c.name, got, notAcceptable)
				checkResumeCalls(t, c.name, f)
				return
			}
			checkResponse(t, c.name, got, wantResponse{status: http.StatusOK, contentType: "application/pdf", body: fakeExportBody})
			checkResumeCalls(t, c.name, f, "ExportResume("+user+", "+testResumeID+", "+string(c.want)+")")
		})
	}
}

// TestExportHandlers_SuccessHeaders は、出力の2つの受け口が、処理が返した出力を、状態の番号 200 と、出力の
// Content-Type と、出し方とファイル名から作った Content-Disposition と、出力の本文で答えることを確かめる。
func TestExportHandlers_SuccessHeaders(t *testing.T) {
	ops := map[string]func(ctx context.Context, h *resumeHandlers) (any, error){
		"ExportResume": func(ctx context.Context, h *resumeHandlers) (any, error) {
			return h.ExportResume(withAccept(ctx, "application/pdf, application/json"), gen.ExportResumeRequestObject{ResumeId: testResumeID})
		},
		"ExportResumeWithSettings": func(ctx context.Context, h *resumeHandlers) (any, error) {
			return h.ExportResumeWithSettings(ctx, gen.ExportResumeWithSettingsRequestObject{ResumeId: testResumeID, Body: bodyOf(`{}`)})
		},
	}
	exports := []resume.Export{
		{Body: []byte(fakeExportBody), ContentType: "application/pdf", FileName: `職務 "経歴" \書.pdf`, Inline: true},
		{Body: []byte(fakeExportBody), ContentType: "application/pdf", FileName: "resume.pdf"},
		{Body: []byte("# 経歴書\n"), ContentType: "text/markdown;charset=utf-8", FileName: "経歴書.md"},
	}
	kinds := map[bool]string{true: "inline;", false: "attachment;"}
	for name, call := range ops {
		for _, e := range exports {
			label := fmt.Sprintf("%s(%s, inline=%v)", name, e.FileName, e.Inline)
			f := newFakeResumes()
			f.export = e
			resp, err := call(loggedIn(), newResumeHandlers(f, false))
			if err != nil {
				t.Fatalf("%s が誤りを返した: %v", label, err)
			}
			r, ok := resp.(authResponse)
			if !ok {
				t.Fatalf("%s の答えの型 = %T, want authResponse", label, resp)
			}
			rec := httptest.NewRecorder()
			if err := r.write(rec); err != nil {
				t.Fatalf("%s の答えを書けない: %v", label, err)
			}
			if rec.Code != http.StatusOK {
				t.Errorf("%s の状態の番号 = %d, want 200", label, rec.Code)
			}
			if got := rec.Header().Values("Content-Type"); !reflect.DeepEqual(got, []string{e.ContentType}) {
				t.Errorf("%s の Content-Type = %q, want %q", label, got, e.ContentType)
			}
			want := formatContentDisposition(e.Inline, e.FileName)
			if !strings.HasPrefix(want, kinds[e.Inline]) {
				t.Fatalf("%s の期待する Content-Disposition = %q の出し方が違う", label, want)
			}
			if got := rec.Header().Values("Content-Disposition"); !reflect.DeepEqual(got, []string{want}) {
				t.Errorf("%s の Content-Disposition = %q, want %q", label, got, want)
			}
			if rec.Body.String() != string(e.Body) {
				t.Errorf("%s の本文 = %q, want %q", label, rec.Body.String(), e.Body)
			}
		}
	}
}

// 処理は本物の *resume.Service で、本文を経歴書より先に確かめるので、データベースを読まない。
func TestExportHandlers_RejectWithoutJSONAccept(t *testing.T) {
	h := resumeServer(t, resume.New(resume.Deps{}), handlerUserID)
	path := "/api/resumes/" + testResumeID + "/export"
	body := `{"format":"pdf","disposition":"inline"}`
	screen := sendRoute(h, http.MethodPost, path, &body, "application/pdf, application/json")
	if screen.Code != http.StatusBadRequest || screen.Header().Get("Content-Type") != "application/json" ||
		!strings.HasPrefix(screen.Body.String(), `{"message":"`) {
		t.Fatalf("画面と同じ Accept の答え = %d %q %s, want 400 と JSON の本文",
			screen.Code, screen.Header().Get("Content-Type"), screen.Body.String())
	}
	accepts := [][]string{{"application/pdf"}, {"text/markdown"}, {"application/pdf, text/markdown"}, {"image/*"}, nil}
	for _, accept := range accepts {
		rec := sendRoute(h, http.MethodPost, path, &body, accept...)
		if rec.Code != screen.Code || rec.Header().Get("Content-Type") != screen.Header().Get("Content-Type") ||
			rec.Body.String() != screen.Body.String() {
			t.Errorf("Accept %q の答え = %d %q %s, want %d %q %s", accept, rec.Code, rec.Header().Get("Content-Type"),
				rec.Body.String(), screen.Code, screen.Header().Get("Content-Type"), screen.Body.String())
		}
	}
}

// 受け口は Accept の行を見ないので、Accept の行に application/json が無くても、同じ答えを返す。
func TestBackupHandlers_BackupResponse(t *testing.T) {
	names := []string{"職務経歴書_backup.json", `職務 "経歴" \書<&>_backup.json`, "resume_backup.json"}
	accepts := [][]string{nil, {"application/json"}, {"text/html"}, {"application/pdf", "text/markdown"}}
	body := `{"version":"1.0","exportedAt":"2026-11-24T00:00:00Z","resume":{"resumeName":"<&>"}}`
	for _, name := range names {
		want := formatContentDisposition(false, name)
		if !strings.HasPrefix(want, "attachment;") {
			t.Fatalf("期待する Content-Disposition = %q の出し方が attachment でない", want)
		}
		for _, accept := range accepts {
			label := fmt.Sprintf("%s(Accept %q)", name, accept)
			f := newFakeResumes()
			f.export = resume.Export{Body: []byte(body), ContentType: "application/json", FileName: name}
			resp, err := newResumeHandlers(f, false).BackupResume(
				withAccept(loggedIn(), accept...), gen.BackupResumeRequestObject{ResumeId: testResumeID},
			)
			if err != nil {
				t.Fatalf("%s が誤りを返した: %v", label, err)
			}
			r, ok := resp.(authResponse)
			if !ok {
				t.Fatalf("%s の答えの型 = %T, want authResponse", label, resp)
			}
			rec := httptest.NewRecorder()
			if err := r.write(rec); err != nil {
				t.Fatalf("%s の答えを書けない: %v", label, err)
			}
			if rec.Code != http.StatusOK {
				t.Errorf("%s の状態の番号 = %d, want 200", label, rec.Code)
			}
			if got := rec.Header().Values("Content-Type"); !reflect.DeepEqual(got, []string{"application/json"}) {
				t.Errorf("%s の Content-Type = %q, want application/json", label, got)
			}
			if got := rec.Header().Values("Content-Disposition"); !reflect.DeepEqual(got, []string{want}) {
				t.Errorf("%s の Content-Disposition = %q, want %q", label, got, want)
			}
			if rec.Body.String() != body {
				t.Errorf("%s の本文 = %q, want %q", label, rec.Body.String(), body)
			}
			checkResumeCalls(t, label, f, "BackupResume("+handlerUserID.String()+", "+testResumeID+")")
		}
	}
}

// TestBackupHandlers_RestoreResponse は、戻しの受け口が、処理が戻した経歴書を、状態の番号 201 と、application/json と、
// ほかの経歴書の操作と同じ経歴書の答えの本文で答えることを確かめる。
func TestBackupHandlers_RestoreResponse(t *testing.T) {
	f := newFakeResumes()
	f.resume = fullResume()
	resp, err := newResumeHandlers(f, false).RestoreResume(
		loggedIn(), gen.RestoreResumeRequestObject{Body: bodyOf(`{"version":"1.0"}`)},
	)
	checkResponse(t, "戻し", handled(t, resp, err), jsonWant(http.StatusCreated, fullResumeJSON))
	checkResumeCalls(t, "戻し", f, "RestoreResume("+handlerUserID.String()+`, {"version":"1.0"})`)
}

// 戻しの本文を JSON として読めないとき(頭に BOM がある本文も含む)は、生成したコードが 400 と「入力エラーがあります。」で答える。
func TestBackupHandlers_IgnoreHeaders(t *testing.T) {
	send := func(t *testing.T, method, path, header, value, body string) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Cookie", "XSRF-TOKEN="+routeCSRF)
		req.Header.Set("X-XSRF-TOKEN", routeCSRF)
		if value != "" {
			req.Header.Set(header, value)
		}
		rec := httptest.NewRecorder()
		resumeServer(t, newFakeResumes(), handlerUserID).ServeHTTP(rec, req)
		return rec
	}
	for _, accept := range []string{"", "text/html", "application/xml"} {
		rec := send(t, http.MethodGet, "/api/resumes/"+testResumeID+"/backup", "Accept", accept, "")
		want := newFakeResumes().export.ContentType
		if rec.Code != http.StatusOK || rec.Header().Get("Content-Type") != want {
			t.Errorf("Accept %q の書き出しの答え = %d %q, want 200 %s", accept, rec.Code, rec.Header().Get("Content-Type"), want)
		}
	}
	for _, ct := range []string{"", "text/plain", "multipart/form-data; boundary=x"} {
		rec := send(t, http.MethodPost, "/api/resumes/restore", "Content-Type", ct, `{"version":"1.0"}`)
		if rec.Code != http.StatusCreated {
			t.Errorf("Content-Type %q の戻しの答え = %d %s, want 201", ct, rec.Code, rec.Body.String())
		}
	}
	for _, body := range []string{"", "{", "\xef\xbb\xbf{\"version\":\"1.0\"}"} {
		rec := send(t, http.MethodPost, "/api/resumes/restore", "Content-Type", "application/json", body)
		if rec.Code != http.StatusBadRequest || !strings.Contains(rec.Body.String(), middleware.MessageBadRequest) {
			t.Errorf("本文 %q の戻しの答え = %d %s, want 400 と入力エラー", body, rec.Code, rec.Body.String())
		}
	}
}
