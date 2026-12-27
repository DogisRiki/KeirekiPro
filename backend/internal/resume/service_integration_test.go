package resume

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

var errRollback = errors.New("テストのトランザクションを取り消す")

// inRollbackTx は、fn を、最後に取り消すトランザクションの中で呼ぶ。マスタの行を消した状態を、ほかのテストに見せずに作るためである。
func inRollbackTx(t *testing.T, fn func(tx pgx.Tx, s store)) {
	t.Helper()
	err := pgx.BeginFunc(t.Context(), testPool, func(tx pgx.Tx) error {
		fn(tx, store{q: sqlcgen.New(tx)})
		return errRollback
	})
	if !errors.Is(err, errRollback) {
		t.Fatalf("テストのトランザクションが失敗した: %v", err)
	}
}

func queryNames(t *testing.T, sql string, args ...any) []string {
	t.Helper()
	rows, err := testPool.Query(t.Context(), sql, args...)
	if err != nil {
		t.Fatalf("名前を読めません: %v", err)
	}
	names, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatalf("名前を読めません: %v", err)
	}
	return append(make([]string, 0, len(names)), names...)
}

// TestService_MastersListNames は、資格と SNS のマスタの名前を、表に入っている並びのまま返すことを確かめる。
func TestService_MastersListNames(t *testing.T) {
	svc := New(Deps{Pool: testPool})
	for _, c := range []struct {
		name  string
		table string
		list  func() ([]string, error)
		store func(s store) ([]string, error)
	}{
		{
			"資格", "certification_mst",
			func() ([]string, error) { return svc.ListCertificationNames(t.Context()) },
			func(s store) ([]string, error) { return s.listCertificationNames(t.Context()) },
		},
		{
			"SNS", "sns_platform_mst",
			func() ([]string, error) { return svc.ListSnsPlatformNames(t.Context()) },
			func(s store) ([]string, error) { return s.listSnsPlatformNames(t.Context()) },
		},
	} {
		t.Run(c.name+"の名前を表の並びのまま返す", func(t *testing.T) {
			got, err := c.list()
			if err != nil {
				t.Fatalf("名前を読めません: %v", err)
			}
			want := queryNames(t, "SELECT name FROM "+c.table)
			if len(want) == 0 {
				t.Fatalf("%s に行が無い", c.table)
			}
			if !reflect.DeepEqual(got, want) {
				t.Errorf("名前の並びが違う\n got: %q\nwant: %q", got, want)
			}
		})
		t.Run(c.name+"のマスタが空なら空の並びを返す", func(t *testing.T) {
			inRollbackTx(t, func(tx pgx.Tx, s store) {
				if _, err := tx.Exec(t.Context(), "DELETE FROM "+c.table); err != nil {
					t.Fatalf("マスタの行を消せません: %v", err)
				}
				got, err := c.store(s)
				if err != nil {
					t.Fatalf("名前を読めません: %v", err)
				}
				if got == nil || len(got) != 0 {
					t.Errorf("空のマスタの名前: got %#v, want 空の並び", got)
				}
			})
		})
	}
}

// techStackKeys は、技術スタックのマスタの大分類と小分類の組と、答えの小分類の並びの組である。
// store の振り分けの表を写さず、別に書く。
func techStackKeys(m *TechStackMaster) map[[2]string]*[]string {
	return map[[2]string]*[]string{
		{"frontend", "languages"}:                 &m.Frontend.Languages,
		{"frontend", "framework"}:                 &m.Frontend.Frameworks,
		{"frontend", "libraries"}:                 &m.Frontend.Libraries,
		{"frontend", "buildTool"}:                 &m.Frontend.BuildTools,
		{"frontend", "packageManager"}:            &m.Frontend.PackageManagers,
		{"frontend", "linters"}:                   &m.Frontend.Linters,
		{"frontend", "formatters"}:                &m.Frontend.Formatters,
		{"frontend", "testingTools"}:              &m.Frontend.TestingTools,
		{"backend", "languages"}:                  &m.Backend.Languages,
		{"backend", "framework"}:                  &m.Backend.Frameworks,
		{"backend", "libraries"}:                  &m.Backend.Libraries,
		{"backend", "buildTool"}:                  &m.Backend.BuildTools,
		{"backend", "packageManager"}:             &m.Backend.PackageManagers,
		{"backend", "linters"}:                    &m.Backend.Linters,
		{"backend", "formatters"}:                 &m.Backend.Formatters,
		{"backend", "testingTools"}:               &m.Backend.TestingTools,
		{"backend", "ormTools"}:                   &m.Backend.OrmTools,
		{"backend", "auth"}:                       &m.Backend.Auth,
		{"infrastructure", "clouds"}:              &m.Infrastructure.Clouds,
		{"infrastructure", "operatingSystem"}:     &m.Infrastructure.OperatingSystems,
		{"infrastructure", "containers"}:          &m.Infrastructure.Containers,
		{"infrastructure", "database"}:            &m.Infrastructure.Databases,
		{"infrastructure", "webServer"}:           &m.Infrastructure.WebServers,
		{"infrastructure", "ciCdTool"}:            &m.Infrastructure.CiCdTools,
		{"infrastructure", "iacTools"}:            &m.Infrastructure.IacTools,
		{"infrastructure", "monitoringTools"}:     &m.Infrastructure.MonitoringTools,
		{"infrastructure", "loggingTools"}:        &m.Infrastructure.LoggingTools,
		{"tools", "sourceControl"}:                &m.Tools.SourceControls,
		{"tools", "projectManagement"}:            &m.Tools.ProjectManagements,
		{"tools", "communicationTool"}:            &m.Tools.CommunicationTools,
		{"tools", "documentationTools"}:           &m.Tools.DocumentationTools,
		{"tools", "apiDevelopmentTools"}:          &m.Tools.APIDevelopmentTools,
		{"tools", "designTools"}:                  &m.Tools.DesignTools,
		{"tools", "editor"}:                       &m.Tools.Editors,
		{"tools", "developmentEnvironment"}:       &m.Tools.DevelopmentEnvironments,
		{"mobile", "languages"}:                   &m.Mobile.Languages,
		{"mobile", "frameworks"}:                  &m.Mobile.Frameworks,
		{"mobile", "developmentTools"}:            &m.Mobile.DevelopmentTools,
		{"infrastructure", "virtualizationTools"}: &m.Infrastructure.VirtualizationTools,
		{"infrastructure", "networkDevices"}:      &m.Infrastructure.NetworkDevices,
		{"dataAi", "dataPlatforms"}:               &m.DataAI.DataPlatforms,
		{"dataAi", "biTools"}:                     &m.DataAI.BITools,
		{"dataAi", "etlTools"}:                    &m.DataAI.EtlTools,
		{"dataAi", "machineLearningTools"}:        &m.DataAI.MachineLearningTools,
		{"dataAi", "generativeAiTools"}:           &m.DataAI.GenerativeAITools,
		{"tools", "testManagementTools"}:          &m.Tools.TestManagementTools,
		{"tools", "aiTools"}:                      &m.Tools.AITools,
		{"embedded", "languages"}:                 &m.Embedded.Languages,
		{"embedded", "operatingSystems"}:          &m.Embedded.OperatingSystems,
		{"embedded", "developmentTools"}:          &m.Embedded.DevelopmentTools,
		{"infrastructure", "languages"}:           &m.Infrastructure.Languages,
		{"infrastructure", "securityTools"}:       &m.Infrastructure.SecurityTools,
		{"dataAi", "languages"}:                   &m.DataAI.Languages,
		{"tools", "businessSystems"}:              &m.Tools.BusinessSystems,
	}
}

// TestService_MastersTechStacks は、技術スタックのマスタの名前を、大分類と小分類の組ごとに答えの小分類に振り分け、
// 対応の無い小分類と大分類の行を捨てることを確かめる。
// 54の組のそれぞれと、対応の無い2つの組に、テストの名前を1つずつ足してから読む。足した行は、テストの終わりに消す。
func TestService_MastersTechStacks(t *testing.T) {
	keys := techStackKeys(&TechStackMaster{})
	if len(keys) != 54 {
		t.Fatalf("小分類の組の数: got %d, want 54", len(keys))
	}
	type extra struct{ main, sub, name string }
	extras := []extra{
		{"frontend", "unknownSub", "テスト:対応の無い小分類"},
		{"unknownMain", "languages", "テスト:対応の無い大分類"},
	}
	for k := range keys {
		extras = append(extras, extra{k[0], k[1], "テスト:" + k[0] + "/" + k[1]})
	}
	t.Cleanup(func() {
		ctx := context.Background()
		for _, sql := range []string{
			`DELETE FROM tech_stack_mst WHERE id >= 900000`,
			`DELETE FROM tech_stack_category_mst WHERE code LIKE 'test:%'`,
		} {
			if _, err := testPool.Exec(ctx, sql); err != nil {
				t.Errorf("テストで足したマスタの行を消せません: %v", err)
			}
		}
	})
	for i, e := range extras {
		code := "test:" + e.main + "/" + e.sub
		if _, err := testPool.Exec(t.Context(),
			`INSERT INTO tech_stack_category_mst (code, main_category, sub_category) VALUES ($1, $2, $3)`,
			code, e.main, e.sub); err != nil {
			t.Fatalf("小分類の行を足せません: %v", err)
		}
		if _, err := testPool.Exec(t.Context(),
			`INSERT INTO tech_stack_mst (id, name, category_code) VALUES ($1, $2, $3)`,
			900000+i, e.name, code); err != nil {
			t.Fatalf("技術スタックの行を足せません: %v", err)
		}
	}

	got, err := New(Deps{Pool: testPool}).ListTechStacks(t.Context())
	if err != nil {
		t.Fatalf("技術スタックのマスタを読めません: %v", err)
	}
	total := 0
	for k, field := range techStackKeys(&got) {
		want := queryNames(t, `SELECT m.name FROM tech_stack_category_mst c JOIN tech_stack_mst m ON m.category_code = c.code
			WHERE c.main_category = $1 AND c.sub_category = $2 ORDER BY m.id`, k[0], k[1])
		if !reflect.DeepEqual(*field, want) {
			t.Errorf("%s/%s の名前が違う\n got: %q\nwant: %q", k[0], k[1], *field, want)
		}
		if n := len(*field); n == 0 || (*field)[n-1] != "テスト:"+k[0]+"/"+k[1] {
			t.Errorf("%s/%s の最後に、足したテストの名前が無い: %q", k[0], k[1], *field)
		}
		total += len(*field)
	}
	all := len(queryNames(t, `SELECT name FROM tech_stack_mst`))
	if total != all-2 {
		t.Errorf("振り分けた名前の数: got %d, want %d(対応の無い2つの行を除くすべての行)", total, all-2)
	}

	t.Run("マスタが空なら54の小分類のすべてを空の並びで返す", func(t *testing.T) {
		inRollbackTx(t, func(tx pgx.Tx, s store) {
			if _, err := tx.Exec(t.Context(), `DELETE FROM tech_stack_mst`); err != nil {
				t.Fatalf("マスタの行を消せません: %v", err)
			}
			empty, err := s.listTechStacks(t.Context())
			if err != nil {
				t.Fatalf("技術スタックのマスタを読めません: %v", err)
			}
			for k, field := range techStackKeys(&empty) {
				if *field == nil || len(*field) != 0 {
					t.Errorf("%s/%s: got %#v, want 空の並び", k[0], k[1], *field)
				}
			}
		})
	})
}

// 小分類を追加するマイグレーションで、候補の追加漏れと、分類のコードの書き間違いを検出する。
func TestService_MastersHaveCandidates(t *testing.T) {
	svc := New(Deps{Pool: testPool})
	master, err := svc.ListTechStacks(t.Context())
	if err != nil {
		t.Fatalf("技術スタックのマスタを読めません: %v", err)
	}
	for k, names := range techStackKeys(&master) {
		if len(*names) == 0 {
			t.Errorf("%s/%s に候補が無い", k[0], k[1])
		}
	}
	certifications, err := svc.ListCertificationNames(t.Context())
	if err != nil {
		t.Fatalf("資格のマスタを読めません: %v", err)
	}
	for _, c := range []struct {
		names []string
		want  string
	}{
		{master.Tools.AITools, "GitHub Copilot"},
		{master.Tools.TestManagementTools, "TestRail"},
		{master.Tools.TestManagementTools, "Selenium"},
		{master.Tools.DesignTools, "Adobe After Effects"},
		{master.Mobile.Frameworks, "Flutter"},
		{master.Infrastructure.NetworkDevices, "FortiGate"},
		{master.Infrastructure.VirtualizationTools, "Hyper-V"},
		{master.DataAI.DataPlatforms, "BigQuery"},
		{master.Embedded.OperatingSystems, "FreeRTOS"},
		{master.Infrastructure.SecurityTools, "Burp Suite"},
		{master.Infrastructure.SecurityTools, "Wireshark"},
		{master.Infrastructure.SecurityTools, "CrowdStrike Falcon"},
		{master.DataAI.Languages, "SQL"},
		{master.Tools.ProjectManagements, "Microsoft Project"},
		{master.DataAI.BITools, "Google Analytics"},
		{master.Tools.BusinessSystems, "SAP S/4HANA"},
		{master.Tools.DocumentationTools, "Microsoft PowerPoint"},
		{master.Infrastructure.SecurityTools, "Active Directory"},
		{master.Tools.BusinessSystems, "kintone"},
		{master.Infrastructure.OperatingSystems, "Linux"},
		{master.Infrastructure.MonitoringTools, "JP1"},
		{master.Tools.BusinessSystems, "ServiceNow"},
		{master.Tools.BusinessSystems, "WordPress"},
		{master.Tools.DesignTools, "ProtoPie"},
		{master.Embedded.Languages, "C"},
		{master.Embedded.Languages, "C++"},
		{master.Embedded.Languages, "MATLAB"},
		{certifications, "ウェブデザイン技能検定2級"},
		{certifications, "JSTQB認定テスト技術者資格 Foundation Level"},
		{certifications, "CCNA"},
	} {
		if !slices.Contains(c.names, c.want) {
			t.Errorf("候補に %s が無い: %q", c.want, c.names)
		}
	}
}

// frontend の occupations.test.ts が、職種ごとの記入例の技術と資格が、このファイルと同じであることを確認している。
func TestService_MastersHaveExampleCandidates(t *testing.T) {
	b, err := os.ReadFile("testdata/export/html/example_candidates.json")
	if err != nil {
		t.Fatal(err)
	}
	var examples struct {
		TechStacks     []string `json:"techStacks"`
		Certifications []string `json:"certifications"`
	}
	if err := json.Unmarshal(b, &examples); err != nil {
		t.Fatal(err)
	}
	if len(examples.TechStacks) == 0 || len(examples.Certifications) == 0 {
		t.Fatalf("記入例の技術 %d 件、資格 %d 件。want どちらも1件以上", len(examples.TechStacks), len(examples.Certifications))
	}

	svc := New(Deps{Pool: testPool})
	master, err := svc.ListTechStacks(t.Context())
	if err != nil {
		t.Fatalf("技術スタックのマスタを読めません: %v", err)
	}
	var techStacks []string
	for _, names := range techStackKeys(&master) {
		techStacks = append(techStacks, *names...)
	}
	for _, name := range examples.TechStacks {
		if !slices.Contains(techStacks, name) {
			t.Errorf("記入例の技術「%s」が、入力の候補に無い", name)
		}
	}
	certifications, err := svc.ListCertificationNames(t.Context())
	if err != nil {
		t.Fatalf("資格のマスタを読めません: %v", err)
	}
	for _, name := range examples.Certifications {
		if !slices.Contains(certifications, name) {
			t.Errorf("記入例の資格「%s」が、入力の候補に無い", name)
		}
	}
}

func saveResume(t *testing.T, r Resume) {
	t.Helper()
	if err := inTx(t.Context(), testPool, func(s store) error { return s.insertResume(t.Context(), r) }); err != nil {
		t.Fatalf("経歴書を書けません: %v", err)
	}
}

func countRows(t *testing.T, r Resume) int {
	t.Helper()
	projectIDs := make([]string, 0, len(r.Projects))
	for _, p := range r.Projects {
		projectIDs = append(projectIDs, p.ID.String())
	}
	var n int
	if err := testPool.QueryRow(t.Context(), `
		SELECT (SELECT count(*) FROM resumes WHERE id = $1::uuid)
		     + (SELECT count(*) FROM careers WHERE resume_id = $1::uuid)
		     + (SELECT count(*) FROM projects WHERE resume_id = $1::uuid)
		     + (SELECT count(*) FROM project_tech_stacks WHERE project_id = ANY($2::uuid[]))
		     + (SELECT count(*) FROM certifications WHERE resume_id = $1::uuid)
		     + (SELECT count(*) FROM portfolios WHERE resume_id = $1::uuid)
		     + (SELECT count(*) FROM sns_platforms WHERE resume_id = $1::uuid)
		     + (SELECT count(*) FROM self_promotions WHERE resume_id = $1::uuid)`,
		r.ID.String(), projectIDs).Scan(&n); err != nil {
		t.Fatalf("経歴書の行を数えられません: %v", err)
	}
	return n
}

// 経歴書の1行、6つの欄の2行ずつ、技術スタックの2行である。
const fullRows = 1 + 6*2 + 2

func assertResumeNotFound(t *testing.T, err error) {
	t.Helper()
	if !reflect.DeepEqual(err, error(errResumeNotFound())) {
		t.Errorf("誤り: got %#v, want 無い経歴書の誤り %#v", err, errResumeNotFound())
	}
}

var unreadableIDs = []string{"", "abc", "00000000-0000-0000-0000-00000000000g", "00000000-0000-0000-0000-0000000000001"}

// TestService_ListResumes は、利用者の経歴書だけを作成の日時の順に返し、項目を読まないことを確かめる。
func TestService_ListResumes(t *testing.T) {
	userID := insertTestUser(t)
	svc := New(Deps{Pool: testPool})

	got, err := svc.ListResumes(t.Context(), userID)
	if err != nil {
		t.Fatalf("経歴書の一覧を読めません: %v", err)
	}
	if got == nil || len(got) != 0 {
		t.Errorf("経歴書の無い利用者の一覧: got %#v, want 空の並び", got)
	}

	newer := fullResume(userID)
	newer.Name = "新しい経歴書"
	newer.CreatedAt = japanTime(2026, time.March, 2, 9, 0, 0, 0)
	newer.UpdatedAt = japanTime(2026, time.March, 3, 9, 0, 0, 0)
	older := fullResume(userID)
	older.Name = "古い経歴書"
	older.CreatedAt = japanTime(2026, time.March, 1, 9, 0, 0, 0)
	older.UpdatedAt = japanTime(2026, time.March, 4, 9, 0, 0, 0)
	other := fullResume(insertTestUser(t))
	for _, r := range []Resume{newer, other, older} {
		saveResume(t, r)
	}

	got, err = svc.ListResumes(t.Context(), userID)
	if err != nil {
		t.Fatalf("経歴書の一覧を読めません: %v", err)
	}
	if len(got) != 2 {
		t.Fatalf("経歴書の数: got %d, want 2: %+v", len(got), got)
	}
	for i, want := range []Resume{older, newer} {
		g := got[i]
		if g.ID != want.ID || g.UserID != userID || g.Name != want.Name ||
			!g.CreatedAt.Equal(want.CreatedAt) || !g.UpdatedAt.Equal(want.UpdatedAt) {
			t.Errorf("%d 番目の経歴書: got %+v, want ID=%s 名前=%s 作成=%v 更新=%v",
				i, g, want.ID, want.Name, want.CreatedAt, want.UpdatedAt)
		}
		if len(g.Careers)+len(g.Projects)+len(g.Certifications)+len(g.Portfolios)+len(g.SnsPlatforms)+len(g.SelfPromotions) != 0 {
			t.Errorf("%d 番目の経歴書が項目を持つ: %+v", i, g)
		}
	}
}

// TestService_ListResumesDeletedUser は、退会してすでに居ない利用者の経歴書の一覧が、誤りでなく空の並びになることを確かめる。
func TestService_ListResumesDeletedUser(t *testing.T) {
	got, err := New(Deps{Pool: testPool}).ListResumes(t.Context(), uuid.New())
	if err != nil {
		t.Fatalf("居ない利用者の経歴書の一覧: %v", err)
	}
	if got == nil || len(got) != 0 {
		t.Errorf("居ない利用者の経歴書の一覧: got %#v, want 空の並び", got)
	}
}

// TestService_GetResume は、利用者の経歴書1件を6つの欄の項目と一緒に sortEntries の順で返し、
// 無い経歴書と読めない ID に無い経歴書の誤りを返すことを確かめる。
func TestService_GetResume(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})

	for _, id := range []string{r.ID.String(), strings.ToUpper(r.ID.String())} {
		got, err := svc.GetResume(t.Context(), userID, id)
		if err != nil {
			t.Fatalf("経歴書 %s を読めません: %v", id, err)
		}
		assertResume(t, got, sorted(r))
	}
	for _, id := range append([]string{uuid.NewString()}, unreadableIDs...) {
		_, err := svc.GetResume(t.Context(), userID, id)
		assertResumeNotFound(t, err)
	}
}

// TestService_GetResumeOtherUser は、ほかの利用者の経歴書を返さず、無い経歴書と同じ誤りを返し、経歴書の行が残ることを確かめる。
func TestService_GetResumeOtherUser(t *testing.T) {
	owner := insertTestUser(t)
	r := fullResume(owner)
	saveResume(t, r)

	_, err := New(Deps{Pool: testPool}).GetResume(t.Context(), insertTestUser(t), r.ID.String())
	assertResumeNotFound(t, err)
	if n := countRows(t, r); n != fullRows {
		t.Errorf("経歴書の行の数: got %d, want %d", n, fullRows)
	}
}

// TestService_DeleteResume は、利用者の経歴書を6つの欄の項目と技術スタックの行と一緒に消し、
// 無い経歴書と読めない ID に無い経歴書の誤りを返すことを確かめる。
func TestService_DeleteResume(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	kept := fullResume(userID)
	kept.Name = "残す経歴書"
	saveResume(t, r)
	saveResume(t, kept)
	svc := New(Deps{Pool: testPool})

	for _, id := range append([]string{uuid.NewString()}, unreadableIDs...) {
		assertResumeNotFound(t, svc.DeleteResume(t.Context(), userID, id))
	}
	if err := svc.DeleteResume(t.Context(), userID, r.ID.String()); err != nil {
		t.Fatalf("経歴書を消せません: %v", err)
	}
	if n := countRows(t, r); n != 0 {
		t.Errorf("消した経歴書の行が %d 行残っている", n)
	}
	if n := countRows(t, kept); n != fullRows {
		t.Errorf("消していない経歴書の行の数: got %d, want %d", n, fullRows)
	}
	assertResumeNotFound(t, svc.DeleteResume(t.Context(), userID, r.ID.String()))
}

// TestService_DeleteResumeOtherUser は、ほかの利用者の経歴書を消さず、無い経歴書と同じ誤りを返すことを確かめる。
func TestService_DeleteResumeOtherUser(t *testing.T) {
	owner := insertTestUser(t)
	r := fullResume(owner)
	saveResume(t, r)

	assertResumeNotFound(t, New(Deps{Pool: testPool}).DeleteResume(t.Context(), insertTestUser(t), r.ID.String()))
	if n := countRows(t, r); n != fullRows {
		t.Errorf("経歴書の行の数: got %d, want %d", n, fullRows)
	}
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

func fixedNow(t time.Time) func() time.Time {
	return func() time.Time { return t }
}

func jsonBody(t *testing.T, v map[string]any) []byte {
	t.Helper()
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatalf("本文を書けません: %v", err)
	}
	return b
}

func assertError(t *testing.T, name string, got error, want *auth.Error) {
	t.Helper()
	if !reflect.DeepEqual(got, error(want)) {
		t.Errorf("%s: 誤り: got %#v, want %#v", name, got, want)
	}
}

func fieldError(field, message string) *auth.Error {
	return auth.ErrInvalidInput(map[string][]string{field: {message}})
}

func countUserResumes(t *testing.T, userID uuid.UUID) int {
	t.Helper()
	var n int
	if err := testPool.QueryRow(t.Context(), `SELECT count(*) FROM resumes WHERE user_id = $1::uuid`, userID.String()).Scan(&n); err != nil {
		t.Fatalf("経歴書の行を数えられません: %v", err)
	}
	return n
}

func storedTimes(t *testing.T, resumeID uuid.UUID) (created, updated, date string) {
	t.Helper()
	if err := testPool.QueryRow(t.Context(), `
		SELECT to_char(created_at, 'YYYY-MM-DD HH24:MI:SS.US'), to_char(updated_at, 'YYYY-MM-DD HH24:MI:SS.US'), to_char(date, 'YYYY-MM-DD')
		FROM resumes WHERE id = $1::uuid`, resumeID.String()).Scan(&created, &updated, &date); err != nil {
		t.Fatalf("経歴書の日時を読めません: %v", err)
	}
	return created, updated, date
}

func emptyResume(userID uuid.UUID, name string) Resume {
	return Resume{
		ID: uuid.New(), UserID: userID, Name: name, Date: Date{Year: 2026, Month: time.November, Day: 1},
		CreatedAt: japanTime(2026, time.November, 1, 9, 0, 0, 0), UpdatedAt: japanTime(2026, time.November, 1, 9, 0, 0, 0),
	}
}

// TestService_CreateResume は、写さない作成が、名前と日本の今日の日付と空の項目の経歴書を作ることと、本文と入力欄と名前の決まりの
// 誤りを返して何も書かないことを確かめる。
func TestService_CreateResume(t *testing.T) {
	userID := insertTestUser(t)
	now := japanTime(2026, time.November, 14, 10, 23, 45, 0)
	svc := New(Deps{Pool: testPool, Now: fixedNow(now)})

	for _, c := range []struct {
		name string
		body []byte
		want *auth.Error
	}{
		{"読めない本文", []byte(`{`), errUnreadableInput()},
		{"本文が並び", []byte(`[]`), errUnreadableInput()},
		{"読めない resumeId", []byte(`{"resumeName":"経歴書","resumeId":"abc"}`), errUnreadableInput()},
		{"名前が無い", []byte(`{}`), fieldError("resumeName", MessageResumeNameRequired)},
		{"使えない文字", jsonBody(t, map[string]any{"resumeName": "経歴書/1"}), fieldError("resumeName", MessageResumeNameInvalidChars)},
		{"先頭の点", jsonBody(t, map[string]any{"resumeName": ".経歴書"}), fieldError("resumeName", MessageResumeNameDotEdge)},
	} {
		_, err := svc.CreateResume(t.Context(), userID, c.body)
		assertError(t, c.name, err, c.want)
	}
	if n := countUserResumes(t, userID); n != 0 {
		t.Fatalf("誤りの要求で経歴書が %d 件書かれた", n)
	}

	for _, b := range [][]byte{
		jsonBody(t, map[string]any{"resumeName": "経歴書"}),
		jsonBody(t, map[string]any{"resumeName": "経歴書2", "resumeId": ""}),
		jsonBody(t, map[string]any{"resumeName": "経歴書3", "resumeId": nil}),
	} {
		got, err := svc.CreateResume(t.Context(), userID, b)
		if err != nil {
			t.Fatalf("経歴書を作れません(%s): %v", b, err)
		}
		if got.ID == uuid.Nil || got.UserID != userID || got.Date != (Date{Year: 2026, Month: time.November, Day: 14}) ||
			got.LastName != nil || got.FirstName != nil {
			t.Errorf("作った経歴書(%s): %+v", b, got)
		}
		assertResume(t, mustFind(t, userID, got.ID), got)
	}
	if n := countUserResumes(t, userID); n != 3 {
		t.Errorf("経歴書の数: got %d, want 3", n)
	}
}

// 経歴書の作成は、上限、名前の重なり、名前の決まりの順に確かめる。
func TestService_CreateResumeLimitBeforeDuplicate(t *testing.T) {
	userID := insertTestUser(t)
	other := insertTestUser(t)
	saveResume(t, emptyResume(other, "他人の経歴書"))
	for i := range 49 {
		saveResume(t, emptyResume(userID, fmt.Sprintf("経歴書%d", i)))
	}
	svc := New(Deps{Pool: testPool, Now: fixedNow(japanTime(2026, time.November, 14, 10, 0, 0, 0))})
	create := func(name string) error {
		_, err := svc.CreateResume(t.Context(), userID, jsonBody(t, map[string]any{"resumeName": name}))
		return err
	}

	assertError(t, "49件で重なる名前", create("経歴書0"), errResumeNameDuplicated())
	assertError(t, "49件で使えない文字", create("経歴書/0"), fieldError("resumeName", MessageResumeNameInvalidChars))
	if err := create("他人の経歴書"); err != nil {
		t.Fatalf("ほかの利用者の経歴書と同じ名前で作れません: %v", err)
	}

	limit := errLimitReached(MessageResumeLimitFormat, 50, 50)
	assertError(t, "50件で重なる名前", create("経歴書0"), limit)
	assertError(t, "50件で使えない文字", create("経歴書/0"), limit)
	assertError(t, "50件で新しい名前", create("新しい経歴書"), limit)
	if n := countUserResumes(t, userID); n != 50 {
		t.Errorf("経歴書の数: got %d, want 50", n)
	}
}

// コピー元が無いときは、名前の決まりより先に無い経歴書の誤りを返す。
func TestService_CreateResumeCopy(t *testing.T) {
	userID := insertTestUser(t)
	src := fullResume(userID)
	src.FirstName = ptr("太郎")
	saveResume(t, src)
	// UTC ではまだ前の日の時刻にし、日付が日本の日付になることも確かめる。
	now := japanTime(2026, time.December, 1, 8, 0, 0, 0)
	today := Date{Year: 2026, Month: time.December, Day: 1}
	if src.Date == today {
		t.Fatal("コピー元の日付が作る日と同じなので、日付を写さないことを確かめられない")
	}
	svc := New(Deps{Pool: testPool, Now: fixedNow(now)})

	for _, name := range []string{"写し", "写し/1"} {
		_, err := svc.CreateResume(t.Context(), userID, jsonBody(t, map[string]any{"resumeName": name, "resumeId": uuid.NewString()}))
		assertError(t, "無いコピー元("+name+")", err, errResumeNotFound())
	}
	_, err := svc.CreateResume(t.Context(), userID, jsonBody(t, map[string]any{"resumeName": "写し/1", "resumeId": src.ID.String()}))
	assertError(t, "使えない文字", err, fieldError("resumeName", MessageResumeNameInvalidChars))

	got, err := svc.CreateResume(t.Context(), userID, jsonBody(t, map[string]any{"resumeName": "写し", "resumeId": strings.ToUpper(src.ID.String())}))
	if err != nil {
		t.Fatalf("経歴書を写して作れません: %v", err)
	}
	if got.ID == src.ID || got.Name != "写し" || got.UserID != userID || got.Date != today ||
		!reflect.DeepEqual(got.LastName, src.LastName) || !reflect.DeepEqual(got.FirstName, src.FirstName) ||
		!got.CreatedAt.Equal(now) || !got.UpdatedAt.Equal(now) {
		t.Errorf("写した経歴書: %+v", got)
	}

	srcIDs := map[uuid.UUID]bool{src.ID: true}
	for _, id := range entryIDs(src) {
		srcIDs[id] = true
	}
	gotIDs := entryIDs(got)
	if len(gotIDs) != len(entryIDs(src)) {
		t.Fatalf("写した項目の数: got %d, want %d", len(gotIDs), len(entryIDs(src)))
	}
	seen := map[uuid.UUID]bool{}
	for _, id := range gotIDs {
		if srcIDs[id] || seen[id] || id == uuid.Nil {
			t.Errorf("写した項目の ID %s が新しくない", id)
		}
		seen[id] = true
	}

	stored := mustFind(t, userID, got.ID)
	assertResume(t, stored, got)
	want := sorted(src)
	stripIDs(&want)
	stripIDs(&stored)
	want.ID, want.Name, want.Date, want.CreatedAt, want.UpdatedAt = stored.ID, "写し", today, stored.CreatedAt, stored.UpdatedAt
	if !reflect.DeepEqual(stored, want) {
		t.Errorf("写した経歴書の中身がコピー元と違う\n got: %+v\nwant: %+v", stored, want)
	}
	assertResume(t, mustFind(t, userID, src.ID), sorted(src))
}

// 一覧の足りないものの数は、その経歴書を出力しようとしたときの誤りに並ぶものの数と同じである。
func TestService_ListResumesMissingExportItems(t *testing.T) {
	userID := insertTestUser(t)
	complete := func(name string) Resume {
		r := fullResume(userID)
		r.Name, r.LastName, r.FirstName = name, ptr("山田"), ptr("太郎")
		return r
	}
	noCareers, noProjects, noSelfPromotions, blankName := complete("職歴なし"), complete("プロジェクトなし"), complete("自己PRなし"), complete("空白の姓")
	noSummary := complete("職務要約なし")
	noSummary.Summary = nil
	noCareers.Careers = nil
	noProjects.Projects = nil
	noSelfPromotions.SelfPromotions = nil
	blankName.LastName = ptr("　")
	want := map[string]int{"すべて入力済み": 0, "職歴なし": 1, "プロジェクトなし": 1, "自己PRなし": 1, "空白の姓": 1, "職務要約なし": 1, "空": 6}
	for _, r := range []Resume{complete("すべて入力済み"), noCareers, noProjects, noSelfPromotions, blankName, noSummary, emptyResume(userID, "空")} {
		saveResume(t, r)
	}

	list, err := New(Deps{Pool: testPool}).ListResumes(t.Context(), userID)
	if err != nil {
		t.Fatalf("一覧を読めません: %v", err)
	}
	if len(list) != len(want) {
		t.Fatalf("一覧の件数: got %d, want %d", len(list), len(want))
	}
	for _, l := range list {
		if l.MissingExportItems != want[l.Name] {
			t.Errorf("%s の足りないものの数: got %d, want %d", l.Name, l.MissingExportItems, want[l.Name])
		}
		r := mustFind(t, userID, l.ID)
		if got := len(exportRuleTargetOf(&r).missing()); got != l.MissingExportItems {
			t.Errorf("%s は、出力の前提では %d 個足りず、一覧では %d 個足りない", l.Name, got, l.MissingExportItems)
		}
	}
}

func entryIDs(r Resume) []uuid.UUID {
	var ids []uuid.UUID
	for _, c := range r.Careers {
		ids = append(ids, c.ID)
	}
	for _, p := range r.Projects {
		ids = append(ids, p.ID)
	}
	for _, c := range r.Certifications {
		ids = append(ids, c.ID)
	}
	for _, p := range r.Portfolios {
		ids = append(ids, p.ID)
	}
	for _, p := range r.SnsPlatforms {
		ids = append(ids, p.ID)
	}
	for _, p := range r.SelfPromotions {
		ids = append(ids, p.ID)
	}
	return ids
}

// stripIDs は、経歴書の6つの欄の項目の ID を消し、項目を ID によらない順に並べ直す。
// ID が同じ順の決め手になる項目どうしも、中身で比べられるようにするためである。
func stripIDs(r *Resume) {
	for i := range r.Careers {
		r.Careers[i].ID = uuid.Nil
	}
	for i := range r.Projects {
		r.Projects[i].ID = uuid.Nil
	}
	for i := range r.Certifications {
		r.Certifications[i].ID = uuid.Nil
	}
	for i := range r.Portfolios {
		r.Portfolios[i].ID = uuid.Nil
	}
	for i := range r.SnsPlatforms {
		r.SnsPlatforms[i].ID = uuid.Nil
	}
	for i := range r.SelfPromotions {
		r.SelfPromotions[i].ID = uuid.Nil
	}
	sortEntries(r)
}

// TestService_CreateResumeCopyOverLimit は、技術スタックの名前の数が上限を超えるコピー元を写せず、項目 resumeId の誤りを返し、
// 何も書かないことと、上限ちょうどのコピー元は写せることを確かめる。
func TestService_CreateResumeCopyOverLimit(t *testing.T) {
	svc := New(Deps{Pool: testPool})
	for n, want := range map[int]int{techStackMaxNames: 2, techStackMaxNames + 1: 1} {
		userID := insertTestUser(t)
		src := fullResume(userID)
		src.Projects[0].TechStack = stackOf(n, "Go")
		saveResume(t, src)

		_, err := svc.CreateResume(t.Context(), userID, jsonBody(t, map[string]any{"resumeName": "写し", "resumeId": src.ID.String()}))
		if want == 2 {
			if err != nil {
				t.Errorf("技術スタックの名前が %d 個のコピー元を写せない: %v", n, err)
			}
		} else {
			assertError(t, "上限を超えるコピー元", err, fieldError("resumeId", MessageCopySourceOverLimit))
		}
		if got := countUserResumes(t, userID); got != want {
			t.Errorf("技術スタックの名前が %d 個のコピー元を写したあとの経歴書の数 = %d。want %d", n, got, want)
		}
	}
}

// TestService_CreateResumeCopyOtherUser は、ほかの利用者の経歴書を写せず、無い経歴書と同じ誤りを返し、何も書かないことを確かめる。
func TestService_CreateResumeCopyOtherUser(t *testing.T) {
	owner := insertTestUser(t)
	src := fullResume(owner)
	saveResume(t, src)
	userID := insertTestUser(t)

	_, err := New(Deps{Pool: testPool}).CreateResume(t.Context(), userID,
		jsonBody(t, map[string]any{"resumeName": "写し", "resumeId": src.ID.String()}))
	assertResumeNotFound(t, err)
	if n := countUserResumes(t, userID); n != 0 {
		t.Errorf("ほかの利用者の経歴書を写した経歴書が %d 件ある", n)
	}
	if n := countRows(t, src); n != fullRows {
		t.Errorf("コピー元の行の数: got %d, want %d", n, fullRows)
	}
}

// TestService_CreateResumeDeletedUser は、退会してすでに居ない利用者の経歴書の作成が、無い経歴書と同じ誤りを返し、行を残さないことを確かめる。
func TestService_CreateResumeDeletedUser(t *testing.T) {
	userID := uuid.New()
	svc := New(Deps{Pool: testPool})
	for _, b := range [][]byte{
		jsonBody(t, map[string]any{"resumeName": "経歴書"}),
		jsonBody(t, map[string]any{"resumeName": "経歴書", "resumeId": uuid.NewString()}),
	} {
		_, err := svc.CreateResume(t.Context(), userID, b)
		assertResumeNotFound(t, err)
	}
	if n := countUserResumes(t, userID); n != 0 {
		t.Errorf("居ない利用者の経歴書が %d 件書かれた", n)
	}
}

// TestService_CreateResumeJapanTime は、日本の時間帯でない時刻を返す Now を渡しても、作成と更新の日時を日本の時刻で書き、
// 経歴書の日付を日本の日付で書くことを確かめる。
func TestService_CreateResumeJapanTime(t *testing.T) {
	userID := insertTestUser(t)
	now := time.Date(2026, time.November, 14, 15, 30, 0, 0, time.UTC)
	got, err := New(Deps{Pool: testPool, Now: fixedNow(now)}).CreateResume(t.Context(), userID,
		jsonBody(t, map[string]any{"resumeName": "経歴書"}))
	if err != nil {
		t.Fatalf("経歴書を作れません: %v", err)
	}
	if got.Date != (Date{Year: 2026, Month: time.November, Day: 15}) || got.CreatedAt.Location() != japanZone || got.UpdatedAt.Location() != japanZone {
		t.Errorf("作った経歴書の日付と日時: %+v", got)
	}
	created, updated, date := storedTimes(t, got.ID)
	if created != "2026-11-15 00:30:00.000000" || updated != created || date != "2026-11-15" {
		t.Errorf("表の値: 作成=%s 更新=%s 日付=%s, want 2026-11-15 00:30:00.000000 と 2026-11-15", created, updated, date)
	}
}

// 作成の答えの作成と更新の日時は、丸める前の値である。データベースにはマイクロ秒に丸めた値を書く。
func TestService_CreateResumeReturnsUnroundedTime(t *testing.T) {
	userID := insertTestUser(t)
	now := japanTime(2026, time.November, 14, 10, 23, 45, 123456500)
	src := emptyResume(userID, "コピー元")
	saveResume(t, src)
	svc := New(Deps{Pool: testPool, Now: fixedNow(now)})

	for _, b := range [][]byte{
		jsonBody(t, map[string]any{"resumeName": "経歴書"}),
		jsonBody(t, map[string]any{"resumeName": "写し", "resumeId": src.ID.String()}),
	} {
		got, err := svc.CreateResume(t.Context(), userID, b)
		if err != nil {
			t.Fatalf("経歴書を作れません(%s): %v", b, err)
		}
		if !got.CreatedAt.Equal(now) || !got.UpdatedAt.Equal(now) {
			t.Errorf("答えの日時(%s): 作成=%v 更新=%v, want %v", b, got.CreatedAt, got.UpdatedAt, now)
		}
		created, updated, _ := storedTimes(t, got.ID)
		if created != "2026-11-14 10:23:45.123457" || updated != created {
			t.Errorf("表の日時(%s): 作成=%s 更新=%s, want 2026-11-14 10:23:45.123457", b, created, updated)
		}
	}
}

func basicBody(t *testing.T, name, date, lastName, firstName string) []byte {
	return jsonBody(t, map[string]any{"resumeName": name, "date": date, "lastName": lastName, "firstName": firstName})
}

// 本文の読み、入力欄の検査、経歴書があること、名前の重なり、値の決まりの順に誤りを返す。
func TestService_UpdateResumeBasic(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	saveResume(t, emptyResume(userID, "別の経歴書"))
	saveResume(t, emptyResume(insertTestUser(t), "他人の経歴書"))
	svc := New(Deps{Pool: testPool, Now: fixedNow(japanTime(2026, time.December, 2, 9, 0, 0, 0))})
	id := r.ID.String()

	for _, c := range []struct {
		name     string
		resumeID string
		body     []byte
		want     *auth.Error
	}{
		{"読めない本文", id, []byte(`{`), errUnreadableInput()},
		{"読めない本文と読めない ID", "abc", []byte(`{`), errUnreadableInput()},
		{"入力欄の誤りと無い経歴書", uuid.NewString(), []byte(`{}`), auth.ErrInvalidInput(map[string][]string{
			"resumeName": {MessageResumeNameRequired}, "date": {MessageDateRequired},
			"lastName": {MessageLastNameRequired}, "firstName": {MessageFirstNameRequired},
		})},
		{
			"入力欄の誤りと読めない ID", "abc", jsonBody(t, map[string]any{"resumeName": "経歴書", "date": "2026-12-01", "lastName": "山田"}),
			fieldError("firstName", MessageFirstNameRequired),
		},
		{"読めない ID", "abc", basicBody(t, "経歴書", "2026-12-01", "山田", "花子"), errResumeNotFound()},
		{"無い経歴書", uuid.NewString(), basicBody(t, "経歴書", "2026-12-01", "山田", "花子"), errResumeNotFound()},
		{"重なる名前と使えない姓", id, basicBody(t, "別の経歴書", "2026-12-01", "山田1", "花子"), errResumeNameDuplicated()},
		{"名前と姓と名の決まり", id, basicBody(t, "経歴書.", "2026-12-01", "山田1", "花子2"), auth.ErrInvalidInput(map[string][]string{
			"resumeName": {MessageResumeNameDotEdge},
			"lastName":   {MessageLastNameInvalidChars}, "firstName": {MessageFirstNameInvalidChars},
		})},
	} {
		_, err := svc.UpdateResumeBasic(t.Context(), userID, c.resumeID, c.body)
		assertError(t, c.name, err, c.want)
	}
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))

	for _, name := range []string{r.Name, "他人の経歴書"} {
		got, err := svc.UpdateResumeBasic(t.Context(), userID, strings.ToUpper(id), basicBody(t, name, "2026-12-01", "山田", "花子"))
		if err != nil {
			t.Fatalf("基本の情報を %q に更新できません: %v", name, err)
		}
		want := sorted(r)
		want.Name, want.Date, want.LastName, want.FirstName = name, Date{Year: 2026, Month: time.December, Day: 1}, ptr("山田"), ptr("花子")
		want.UpdatedAt = japanTime(2026, time.December, 2, 9, 0, 0, 0)
		assertResume(t, got, want)
		assertResume(t, mustFind(t, userID, r.ID), want)
	}
}

// TestService_UpdateResumeBasicOtherUser は、ほかの利用者の経歴書の基本の情報を書き換えず、無い経歴書と同じ誤りを返すことを確かめる。
func TestService_UpdateResumeBasicOtherUser(t *testing.T) {
	owner := insertTestUser(t)
	r := fullResume(owner)
	saveResume(t, r)

	_, err := New(Deps{Pool: testPool}).UpdateResumeBasic(t.Context(), insertTestUser(t), r.ID.String(),
		basicBody(t, "書き換え", "2026-12-01", "山田", "花子"))
	assertResumeNotFound(t, err)
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

// 基本の情報の更新の答えの更新の日時は、丸める前の値であり、作成の日時は、データベースの値である。
func TestService_UpdateResumeBasicReturnsUnroundedUpdatedAt(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	r.CreatedAt = japanTime(2026, time.November, 1, 9, 0, 0, 654321000)
	saveResume(t, r)
	now := japanTime(2026, time.November, 14, 10, 23, 45, 123456500)

	got, err := New(Deps{Pool: testPool, Now: fixedNow(now)}).UpdateResumeBasic(t.Context(), userID, r.ID.String(),
		basicBody(t, "経歴書", "2026-12-01", "山田", "花子"))
	if err != nil {
		t.Fatalf("基本の情報を更新できません: %v", err)
	}
	if !got.UpdatedAt.Equal(now) || got.UpdatedAt.Location() != japanZone {
		t.Errorf("答えの更新の日時: got %v, want %v", got.UpdatedAt, now)
	}
	if stored := mustFind(t, userID, r.ID); !got.CreatedAt.Equal(stored.CreatedAt) || !got.CreatedAt.Equal(r.CreatedAt) {
		t.Errorf("答えの作成の日時: got %v, want データベースの値 %v", got.CreatedAt, stored.CreatedAt)
	}
	created, updated, _ := storedTimes(t, r.ID)
	if created != "2026-11-01 09:00:00.654321" || updated != "2026-11-14 10:23:45.123457" {
		t.Errorf("表の日時: 作成=%s 更新=%s", created, updated)
	}
}

// 職務要約の更新は、基本の情報の必須の欄が空の経歴書でもできる。
func TestService_UpdateSummary(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	now := japanTime(2026, time.December, 2, 9, 0, 0, 0)
	svc := New(Deps{Pool: testPool, Now: fixedNow(now)})
	id := r.ID.String()
	ok := []byte(`{"summary":"要約"}`)

	for _, c := range []struct {
		name     string
		userID   uuid.UUID
		resumeID string
		body     []byte
		want     *auth.Error
	}{
		{"読めない本文と読めない ID", userID, "abc", []byte(`{`), errUnreadableInput()},
		{"職務要約の無い本文と無い経歴書", userID, uuid.NewString(), []byte(`{}`), fieldError("summary", MessageSummaryRequired)},
		{"401文字", userID, id, jsonBody(t, map[string]any{"summary": strings.Repeat("あ", 401)}), fieldError("summary", MessageSummaryTooLong)},
		{"読めない ID", userID, "abc", ok, errResumeNotFound()},
		{"無い経歴書", userID, uuid.NewString(), ok, errResumeNotFound()},
		{"ほかの利用者", insertTestUser(t), id, ok, errResumeNotFound()},
	} {
		_, err := svc.UpdateSummary(t.Context(), c.userID, c.resumeID, c.body)
		assertError(t, c.name, err, c.want)
	}
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))

	summary := strings.Repeat("あ", 200) + "\n" + strings.Repeat("い", 199)
	got, err := svc.UpdateSummary(t.Context(), userID, id, jsonBody(t, map[string]any{"summary": summary}))
	if err != nil {
		t.Fatalf("職務要約を更新できません: %v", err)
	}
	want := sorted(r)
	want.Summary, want.UpdatedAt = &summary, now
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)
}

func TestService_PDFSettings(t *testing.T) {
	userID, other := insertTestUser(t), insertTestUser(t)
	r, untouched := emptyResume(userID, "経歴書"), emptyResume(userID, "別の経歴書")
	saveResume(t, r)
	saveResume(t, untouched)
	svc := New(Deps{Pool: testPool, Now: fixedNow(japanTime(2026, time.December, 2, 9, 0, 0, 0))})
	id := r.ID.String()
	defaults := PDFSettings{
		Layout: "standard", CompanyPageBreak: true, FontFamily: "NotoSansJP",
		FontSizes:        PDFFontSizes{Title: 16, Date: 10, FullName: 10, SectionHeading: 11.5},
		TableHeaderColor: PDFColor{Hex: "d9d9d9"},
	}
	assertSettings := func(resumeID string, want PDFSettings) {
		t.Helper()
		got, err := svc.GetPDFSettings(t.Context(), userID, resumeID)
		if err != nil || got != want {
			t.Errorf("PDF の設定 = %+v、誤り = %v。want %+v", got, err, want)
		}
	}
	assertSettings(id, defaults)

	const body = `{"layout":"compact","companyPageBreak":false,"fontFamily":"NotoSerifJP",` +
		`"fontSizes":{"title":20.4,"date":9,"fullName":13,"sectionHeading":14.5},"tableHeaderColor":{"hex":"B4C7E7"}}`
	for _, c := range []struct {
		name     string
		userID   uuid.UUID
		resumeID string
		body     string
		want     *auth.Error
	}{
		{"読めない本文と読めない ID", userID, "abc", `{`, errUnreadableInput()},
		{"知らないレイアウト", userID, id, strings.Replace(body, "compact", "wide", 1), fieldError("pdfSettings.layout", MessageExportLayoutInvalid)},
		{"読めない ID", userID, "abc", body, errResumeNotFound()},
		{"無い経歴書", userID, uuid.NewString(), body, errResumeNotFound()},
		{"ほかの利用者", other, id, body, errResumeNotFound()},
	} {
		assertError(t, c.name, svc.UpdatePDFSettings(t.Context(), c.userID, c.resumeID, []byte(c.body)), c.want)
	}
	for _, resumeID := range []string{"abc", uuid.NewString()} {
		_, err := svc.GetPDFSettings(t.Context(), userID, resumeID)
		assertResumeNotFound(t, err)
	}
	_, err := svc.GetPDFSettings(t.Context(), other, id)
	assertResumeNotFound(t, err)
	assertSettings(id, defaults)

	if err := svc.UpdatePDFSettings(t.Context(), userID, id, []byte(body)); err != nil {
		t.Fatalf("PDF の設定を保存できません: %v", err)
	}
	saved := PDFSettings{
		Layout: "compact", CompanyPageBreak: false, FontFamily: "NotoSerifJP",
		FontSizes:        PDFFontSizes{Title: 20.5, Date: 9, FullName: 13, SectionHeading: 14.5},
		TableHeaderColor: PDFColor{Hex: "b4c7e7"},
	}
	assertSettings(id, saved)
	assertSettings(untouched.ID.String(), defaults)
	want := sorted(r)
	want.PDFSettings = &saved
	assertResume(t, mustFind(t, userID, r.ID), want)
}

// コピー元の ID の順のままだと、8つの項目が新しい ID の順に並ぶことはほぼ無い。
func TestService_CreateResumeCopyOrdersByNewIDs(t *testing.T) {
	userID := insertTestUser(t)
	src := emptyResume(userID, "コピー元")
	for i := range 8 {
		src.Certifications = append(src.Certifications, Certification{ID: uuid.New(), Name: fmt.Sprintf("資格%d", i), Date: YearMonth{2020, time.April}})
	}
	saveResume(t, src)

	got, err := New(Deps{Pool: testPool, Now: fixedNow(japanTime(2026, time.December, 1, 8, 0, 0, 0))}).CreateResume(t.Context(), userID,
		jsonBody(t, map[string]any{"resumeName": "写し", "resumeId": src.ID.String()}))
	if err != nil {
		t.Fatalf("経歴書を写して作れません: %v", err)
	}
	if !slices.IsSortedFunc(got.Certifications, func(a, b Certification) int { return compareID(a.ID, b.ID) }) {
		t.Errorf("写した資格が新しい ID の順に並んでいない: %+v", got.Certifications)
	}
	if len(got.Certifications) != len(src.Certifications) {
		t.Errorf("写した資格の数: got %d, want %d", len(got.Certifications), len(src.Certifications))
	}
	assertResume(t, mustFind(t, userID, got.ID), got)
}

type testClock struct{ now time.Time }

// Now は、テストが決めた今の時刻を返す。
func (c *testClock) Now() time.Time { return c.now }

// end が空なら、終了の年月の鍵を書かない。
func careerBody(t *testing.T, company, start, end string, active bool) []byte {
	t.Helper()
	m := map[string]any{"companyName": company, "startDate": start, "isActive": active}
	if end != "" {
		m["endDate"] = end
	}
	return jsonBody(t, m)
}

// 技術スタックは、null の要素を持つ並びと、空の並びと、1つの名前の並びを持ち、ほかの小分類の鍵を書かない。
// end が空なら、終了の年月の鍵を書かない。
func projectFields(name, start, end string, active bool) map[string]any {
	m := map[string]any{
		"companyName": "株式会社P", "startDate": start, "isActive": active,
		"name": name, "overview": "概要P", "teamComp": "4名", "role": "開発", "achievement": "成果P",
		"requirements": true, "basicDesign": false, "detailedDesign": true, "implementation": true,
		"integrationTest": false, "systemTest": false, "maintenance": true,
		"frontendLanguages": []any{"TypeScript", nil}, "backendFrameworks": []any{}, "editors": []any{"Vim"},
	}
	if end != "" {
		m["endDate"] = end
	}
	return m
}

func projectBody(t *testing.T, name, start, end string, active bool) []byte {
	t.Helper()
	return jsonBody(t, projectFields(name, start, end, active))
}

func fieldsProject(id uuid.UUID, name string, period Period) Project {
	tech := TechStack{}
	tech.Frontend.Languages = []*string{ptr("TypeScript"), nil}
	tech.Backend.Frameworks = []*string{}
	tech.Tools.Editors = []*string{ptr("Vim")}
	return Project{
		ID: id, CompanyName: "株式会社P", Period: period,
		Name: name, Overview: "概要P", TeamComp: "4名", Role: "開発", Achievement: "成果P",
		Process:   Process{Requirements: true, DetailedDesign: true, Implementation: true, Maintenance: true},
		TechStack: tech,
	}
}

func addedID[E any](t *testing.T, got, old []E, id func(E) uuid.UUID) uuid.UUID {
	t.Helper()
	var added []uuid.UUID
	for _, e := range got {
		if !slices.ContainsFunc(old, func(o E) bool { return id(o) == id(e) }) {
			added = append(added, id(e))
		}
	}
	if len(added) != 1 {
		t.Fatalf("足した項目の ID: got %v, want 1つ", added)
	}
	return added[0]
}

func replaceEntry[E any](entries []E, e E, id func(E) uuid.UUID) []E {
	out := slicesClone(entries)
	for i := range out {
		if id(out[i]) == id(e) {
			out[i] = e
		}
	}
	return out
}

// manyCareers は、期間が重ならない n 個の職歴を作る。
func manyCareers(n int) []Career {
	cs := make([]Career, n)
	for i := range cs {
		cs[i] = Career{
			ID: uuid.New(), CompanyName: fmt.Sprintf("会社%d", i),
			Period: Period{StartDate: YearMonth{1980 + i, time.January}, EndDate: yearMonth(1980+i, time.June)}, ContractType: ContractEmployee,
		}
	}
	return cs
}

func manyProjects(n int) []Project {
	ps := make([]Project, n)
	for i := range ps {
		ps[i] = Project{
			ID: uuid.New(), CompanyName: "会社", Period: Period{StartDate: YearMonth{2000, time.January}, Active: true},
			Name: fmt.Sprintf("案件%d", i), Overview: "概要", TeamComp: "1名", Role: "開発", Achievement: "成果",
		}
	}
	return ps
}

func countTechStackRows(t *testing.T, projectID uuid.UUID) int {
	t.Helper()
	var n int
	if err := testPool.QueryRow(t.Context(), `SELECT count(*) FROM project_tech_stacks WHERE project_id = $1::uuid`,
		projectID.String()).Scan(&n); err != nil {
		t.Fatalf("技術スタックの行を数えられません: %v", err)
	}
	return n
}

// 更新では、直す職歴の今の期間とは重なりを比べない。終了の月と開始の月が同じ職歴は重ならない。
func TestService_CareerCreateUpdateDelete(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	clock := &testClock{now: japanTime(2026, time.December, 1, 9, 0, 0, 0)}
	svc := New(Deps{Pool: testPool, Now: clock.Now})
	ctx := t.Context()

	got, err := svc.CreateCareer(ctx, userID, strings.ToUpper(r.ID.String()), careerBody(t, "株式会社C", "2010-04", "2015-03", false))
	if err != nil {
		t.Fatalf("職歴を足せません: %v", err)
	}
	id := addedID(t, got.Careers, r.Careers, careerIDOf)
	want := r
	want.Careers = append(slicesClone(r.Careers), Career{
		ID: id, CompanyName: "株式会社C", Period: Period{StartDate: YearMonth{2010, time.April}, EndDate: yearMonth(2015, time.March)}, ContractType: ContractEmployee,
	})
	want = sorted(want)
	want.UpdatedAt = clock.now
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)

	clock.now = japanTime(2026, time.December, 2, 9, 0, 0, 0)
	got, err = svc.UpdateCareer(ctx, userID, r.ID.String(), strings.ToUpper(id.String()), careerBody(t, "株式会社D", "2009-10", "2015-04", false))
	if err != nil {
		t.Fatalf("職歴を更新できません: %v", err)
	}
	want.Careers = replaceEntry(want.Careers, Career{
		ID: id, CompanyName: "株式会社D", Period: Period{StartDate: YearMonth{2009, time.October}, EndDate: yearMonth(2015, time.April)}, ContractType: ContractEmployee,
	}, careerIDOf)
	want = sorted(want)
	want.UpdatedAt = clock.now
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)

	clock.now = japanTime(2026, time.December, 3, 9, 0, 0, 0)
	if err := svc.DeleteCareer(ctx, userID, r.ID.String(), id.String()); err != nil {
		t.Fatalf("職歴を消せません: %v", err)
	}
	want = sorted(r)
	want.UpdatedAt = clock.now
	assertResume(t, mustFind(t, userID, r.ID), want)
}

func companyPeriods(r Resume) map[string]string {
	out := map[string]string{}
	for _, s := range buildExportModel(r).CompanySections {
		out[s.CompanyLabel] = s.CompanyPeriodLabel
	}
	return out
}

// 会社名を変更した職歴のプロジェクトだけを書き換え、ほかの会社のプロジェクトと、同じ会社名を持つ別の経歴書を書き換えない。
func TestService_CareerRenameUpdatesProjects(t *testing.T) {
	userID := insertTestUser(t)
	r, other := fullResume(userID), fullResume(userID)
	other.Name = "別の経歴書"
	saveResume(t, r)
	saveResume(t, other)
	clock := &testClock{now: japanTime(2026, time.December, 1, 9, 0, 0, 0)}
	svc := New(Deps{Pool: testPool, Now: clock.Now})

	got, err := svc.UpdateCareer(t.Context(), userID, r.ID.String(), r.Careers[0].ID.String(), careerBody(t, "株式会社A2", "2020-04", "", true))
	if err != nil {
		t.Fatalf("職歴を更新できません: %v", err)
	}
	want := sorted(r)
	want.UpdatedAt = clock.now
	for i := range want.Careers {
		if want.Careers[i].CompanyName == "株式会社A" {
			want.Careers[i].CompanyName = "株式会社A2"
		}
	}
	for i := range want.Projects {
		if want.Projects[i].CompanyName == "株式会社A" {
			want.Projects[i].CompanyName = "株式会社A2"
		}
	}
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)
	assertResume(t, mustFind(t, userID, other.ID), sorted(other))
	wantPeriods := map[string]string{"株式会社A2": "2020年4月 〜 現在", "株式会社B": "2015年4月 〜 2020年3月"}
	if periods := companyPeriods(got); !maps.Equal(periods, wantPeriods) {
		t.Errorf("勤務先ごとの勤務期間: got %v, want %v", periods, wantPeriods)
	}
}

// 同じ会社名の職歴がほかに残る間はプロジェクトを書き換えず、最後の1つの会社名を変更したときに書き換える。
func TestService_CareerRenameWithSameCompany(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	r.Careers[1].CompanyName = "株式会社A"
	r.Projects[1].CompanyName = "株式会社A"
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})

	for _, c := range []struct {
		career     int
		start, end string
		active     bool
		want       map[string]string
	}{
		{1, "2015-04", "2020-03", false, map[string]string{"株式会社A": "2020年4月 〜 現在"}},
		{0, "2020-04", "", true, map[string]string{"株式会社A2": "2020年4月 〜 現在"}},
	} {
		got, err := svc.UpdateCareer(t.Context(), userID, r.ID.String(), r.Careers[c.career].ID.String(), careerBody(t, "株式会社A2", c.start, c.end, c.active))
		if err != nil {
			t.Fatalf("職歴を更新できません: %v", err)
		}
		if periods := companyPeriods(got); !maps.Equal(periods, c.want) {
			t.Errorf("勤務先ごとの勤務期間: got %v, want %v", periods, c.want)
		}
	}
}

// 本文、入力欄、経歴書、上限、職歴、期間の順に誤りを確かめる。
func TestService_CareerErrors(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id, item, missing := r.ID.String(), r.Careers[1].ID.String(), uuid.NewString()
	valid := careerBody(t, "株式会社C", "2010-04", "2015-03", false)
	create := func(resumeID string, body []byte) error {
		_, err := svc.CreateCareer(ctx, userID, resumeID, body)
		return err
	}
	update := func(resumeID, careerID string, body []byte) error {
		_, err := svc.UpdateCareer(ctx, userID, resumeID, careerID, body)
		return err
	}
	fieldsErr := auth.ErrInvalidInput(map[string][]string{
		"companyName": {MessageCompanyNameRequired}, "startDate": {MessageStartDateRequired}, "isActive": {MessageCareerActiveRequired},
	})
	careerMissing := errNotFound(MessageCareerNotFound)

	for _, c := range []struct {
		name string
		err  error
		want *auth.Error
	}{
		{"追加: 読めない本文と読めない ID", create("abc", []byte(`{`)), errUnreadableInput()},
		{"追加: 入力欄の誤りと読めない ID", create("abc", []byte(`{}`)), fieldsErr},
		{"追加: 読めない ID", create("abc", valid), errResumeNotFound()},
		{"追加: 無い経歴書", create(missing, valid), errResumeNotFound()},
		{"追加: 終了の年月が無い", create(id, careerBody(t, "株式会社C", "2010-04", "", false)), fieldError("endDate", MessageEndDateRequired)},
		{"追加: 終了が開始より前", create(id, careerBody(t, "株式会社C", "2010-04", "2010-03", false)), fieldError("endDate", MessageEndDateBeforeStart)},
		{"追加: 在籍中で終了の年月がある", create(id, careerBody(t, "株式会社C", "2010-04", "2011-03", true)), fieldError("endDate", MessageEndDateWhileOngoing)},
		{"更新: 読めない本文", update("abc", "abc", []byte(`{`)), errUnreadableInput()},
		{"更新: 入力欄の誤りと無い職歴", update(id, missing, []byte(`{}`)), fieldsErr},
		{"更新: 無い経歴書", update(missing, item, valid), errResumeNotFound()},
		{"更新: 無い職歴", update(id, missing, valid), careerMissing},
		{"更新: 無い職歴と期間の誤り", update(id, missing, careerBody(t, "株式会社C", "2010-04", "", false)), careerMissing},
		{"更新: プロジェクトの ID", update(id, r.Projects[0].ID.String(), valid), careerMissing},
		{"更新: 期間の誤り", update(id, item, careerBody(t, "株式会社B", "2015-04", "", false)), fieldError("endDate", MessageEndDateRequired)},
		{"削除: 無い経歴書", svc.DeleteCareer(ctx, userID, missing, item), errResumeNotFound()},
		{"削除: 無い職歴", svc.DeleteCareer(ctx, userID, id, missing), careerMissing},
		{"削除: プロジェクトの ID", svc.DeleteCareer(ctx, userID, id, r.Projects[0].ID.String()), careerMissing},
	} {
		assertError(t, c.name, c.err, c.want)
	}
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))
}

// 文言には、重なる職歴の会社名を経歴書の並びの順に並べる。
func TestService_CareerOverlap(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id := r.ID.String()

	_, err := svc.CreateCareer(ctx, userID, id, careerBody(t, "株式会社C", "2019-01", "2021-01", false))
	assertError(t, "追加", err, errCareerPeriodOverlap("株式会社C", []string{"株式会社A", "株式会社B"}))
	_, err = svc.UpdateCareer(ctx, userID, id, r.Careers[1].ID.String(), careerBody(t, "株式会社B2", "2015-04", "2020-05", false))
	assertError(t, "更新", err, errCareerPeriodOverlap("株式会社B2", []string{"株式会社A"}))
	_, err = svc.CreateCareer(ctx, userID, id, careerBody(t, "株式会社C", "2022-01", "", true))
	assertError(t, "在籍中どうし", err, errCareerPeriodOverlap("株式会社C", []string{"株式会社A"}))
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))
}

func TestService_CareerContractType(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id := r.ID.String()
	body := func(contractType string) []byte {
		return jsonBody(t, map[string]any{"companyName": "取引先", "startDate": "2019-01", "isActive": true, "contractType": contractType})
	}

	got, err := svc.CreateCareer(ctx, userID, id, body("freelance"))
	if err != nil {
		t.Fatalf("期間が重なる業務委託の職歴を足せません: %v", err)
	}
	careerID := addedID(t, got.Careers, r.Careers, careerIDOf)
	want := r
	want.Careers = append(slicesClone(r.Careers), Career{
		ID: careerID, CompanyName: "取引先", Period: Period{StartDate: YearMonth{2019, time.January}, Active: true}, ContractType: ContractFreelance,
	})
	want = sorted(want)
	want.UpdatedAt = got.UpdatedAt
	assertResume(t, got, want)

	got, err = svc.UpdateCareer(ctx, userID, id, careerID.String(), careerBody(t, "取引先", "2019-01", "", true))
	if err != nil {
		t.Fatalf("就業形態を送らずに業務委託の職歴を更新できません: %v", err)
	}
	want.UpdatedAt = got.UpdatedAt
	assertResume(t, got, want)

	_, err = svc.UpdateCareer(ctx, userID, id, careerID.String(), body("employee"))
	assertError(t, "会社員への変更", err, errCareerPeriodOverlap("取引先", []string{"株式会社A", "株式会社B"}))
}

func TestService_UpdateOccupation(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	now := japanTime(2026, time.December, 2, 9, 0, 0, 0)
	svc := New(Deps{Pool: testPool, Now: fixedNow(now)})
	id := r.ID.String()

	for _, c := range []struct {
		name     string
		userID   uuid.UUID
		resumeID string
		body     string
		want     *auth.Error
	}{
		{"読めない本文", userID, id, `{`, errUnreadableInput()},
		{"決まった値でない", userID, id, `{"occupation":"x"}`, fieldError("occupation", MessageOccupationInvalid)},
		{"無い経歴書", userID, uuid.NewString(), `{}`, errResumeNotFound()},
		{"ほかの利用者", insertTestUser(t), id, `{}`, errResumeNotFound()},
	} {
		_, err := svc.UpdateOccupation(t.Context(), c.userID, c.resumeID, []byte(c.body))
		assertError(t, c.name, err, c.want)
	}
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))

	want := sorted(r)
	want.UpdatedAt = now
	for _, c := range []struct {
		body       string
		occupation Occupation
	}{{`{"occupation":"qa"}`, "qa"}, {`{"occupation":null}`, ""}} {
		got, err := svc.UpdateOccupation(t.Context(), userID, id, []byte(c.body))
		if err != nil {
			t.Fatalf("職種を更新できません: %v", err)
		}
		want.Occupation = c.occupation
		assertResume(t, got, want)
		assertResume(t, mustFind(t, userID, r.ID), want)
	}
}

func TestService_ProjectDetails(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id := r.ID.String()

	fields := projectFields("案件", "2021-02", "", true)
	fields["url"], fields["scale"], fields["additionalProcesses"] = "https://example.com", "200台", []string{"monitoring", "construction"}
	got, err := svc.CreateProject(ctx, userID, id, jsonBody(t, fields))
	if err != nil {
		t.Fatalf("プロジェクトを足せません: %v", err)
	}
	pid := got.Projects[0].ID
	want := fieldsProject(pid, "案件", Period{StartDate: YearMonth{2021, time.February}, Active: true})
	want.URL, want.Scale, want.AdditionalProcesses = ptr("https://example.com"), ptr("200台"), []string{"construction", "monitoring"}
	check := func(name string, got Resume, err error) {
		t.Helper()
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		for _, ps := range [][]Project{got.Projects, mustFind(t, userID, r.ID).Projects} {
			if len(ps) != 1 || !reflect.DeepEqual(ps[0], want) {
				t.Errorf("%s:\n got: %+v\nwant: %+v", name, ps, want)
			}
		}
	}
	check("追加", got, nil)

	got, err = svc.UpdateProject(ctx, userID, id, pid.String(), projectBody(t, "案件", "2021-02", "", true))
	check("項目を送らない更新", got, err)

	fields["url"], fields["scale"], fields["additionalProcesses"] = "", " 　", []string{}
	want.URL, want.Scale, want.AdditionalProcesses = nil, nil, nil
	got, err = svc.UpdateProject(ctx, userID, id, pid.String(), jsonBody(t, fields))
	check("空にする更新", got, err)
}

// 読み込み済みの古い画面は、あとから追加した小分類を送らない。その画面から更新しても、保存済みの技術が残ることを確かめる。
func TestService_ProjectKeepsUnsentTechStack(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id := r.ID.String()

	keys := []string{
		"embeddedLanguages", "embeddedOperatingSystems", "embeddedDevelopmentTools", "infrastructureLanguages",
		"securityTools", "dataAiLanguages", "businessSystems",
	}
	fieldsOf := func(tech *TechStack) []*[]*string {
		return []*[]*string{
			&tech.Embedded.Languages, &tech.Embedded.OperatingSystems, &tech.Embedded.DevelopmentTools, &tech.Infrastructure.Languages,
			&tech.Infrastructure.SecurityTools, &tech.DataAI.Languages, &tech.Tools.BusinessSystems,
		}
	}
	filled := projectFields("案件", "2021-02", "", true)
	cleared := projectFields("案件", "2021-02", "", true)
	for _, k := range keys {
		filled[k], cleared[k] = []any{k}, []any{}
	}
	got, err := svc.CreateProject(ctx, userID, id, jsonBody(t, filled))
	if err != nil {
		t.Fatalf("プロジェクトを足せません: %v", err)
	}
	pid := got.Projects[0].ID

	for _, c := range []struct {
		name string
		body []byte
		want func(key string) []*string
	}{
		{"小分類を送らない更新", projectBody(t, "案件", "2021-02", "", true), func(key string) []*string { return []*string{&key} }},
		{"空にする更新", jsonBody(t, cleared), func(string) []*string { return []*string{} }},
	} {
		want := fieldsProject(pid, "案件", Period{StartDate: YearMonth{2021, time.February}, Active: true})
		for i, field := range fieldsOf(&want.TechStack) {
			*field = c.want(keys[i])
		}
		if _, err := svc.UpdateProject(ctx, userID, id, pid.String(), c.body); err != nil {
			t.Fatalf("%s: %v", c.name, err)
		}
		if ps := mustFind(t, userID, r.ID).Projects; len(ps) != 1 || !reflect.DeepEqual(ps[0], want) {
			t.Errorf("%s:\n got: %+v\nwant: %+v", c.name, ps, want)
		}
	}
}

// 要求に無いために残した技術も、技術の数の上限に含める。
func TestService_ProjectTechStackLimitCountsUnsent(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	names := func(n int) []any {
		list := make([]any, n)
		for i := range list {
			list[i] = "技術"
		}
		return list
	}
	fields := projectFields("案件", "2021-02", "", true)
	delete(fields, "frontendLanguages")
	delete(fields, "editors")
	fields["embeddedLanguages"] = names(10)
	got, err := svc.CreateProject(t.Context(), userID, r.ID.String(), jsonBody(t, fields))
	if err != nil {
		t.Fatalf("プロジェクトを足せません: %v", err)
	}
	delete(fields, "embeddedLanguages")
	for _, c := range []struct {
		name string
		sent int
		want *auth.Error
	}{
		{"合わせて101個", 91, fieldError("techStack", MessageProjectTechStackTooMany)},
		{"合わせて100個", 90, nil},
	} {
		fields["editors"] = names(c.sent)
		_, err := svc.UpdateProject(t.Context(), userID, r.ID.String(), got.Projects[0].ID.String(), jsonBody(t, fields))
		if c.want == nil {
			if err != nil {
				t.Errorf("%s: %v", c.name, err)
			}
			continue
		}
		assertError(t, c.name, err, c.want)
	}
}

// 追加した工程の列を書かないバージョンのアプリが足したプロジェクトも読める。
func TestService_ProjectWithoutAdditionalProcessesColumn(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	if _, err := testPool.Exec(t.Context(), `INSERT INTO projects (id, resume_id, company_name, start_date, is_active, name, overview, team_comp, role, achievement,
		requirements, basic_design, detailed_design, implementation, integration_test, system_test, maintenance)
		VALUES ($1, $2, '会社', '2020-01-01', true, '案件', '概要', '5名', '開発', '成果', true, false, false, false, false, false, false)`, uuid.New(), r.ID); err != nil {
		t.Fatal(err)
	}
	if p := mustFind(t, userID, r.ID).Projects; len(p) != 1 || p[0].AdditionalProcesses != nil || p[0].URL != nil || p[0].Scale != nil {
		t.Errorf("プロジェクト = %+v", p)
	}
}

// 就業形態の列を書かないバージョンのアプリが足した職歴は、会社員の職歴として読む。
func TestService_CareerContractTypeDefault(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	if _, err := testPool.Exec(t.Context(), "INSERT INTO careers (id, resume_id, company_name, start_date, is_active) VALUES ($1, $2, '会社', '2020-01-01', true)", uuid.New(), r.ID); err != nil {
		t.Fatal(err)
	}
	if c := mustFind(t, userID, r.ID).Careers; len(c) != 1 || c[0].ContractType != ContractEmployee {
		t.Errorf("職歴 = %+v。want 会社員", c)
	}
}

func TestService_UpdateWorkingConditions(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	saveResume(t, r)
	now := japanTime(2026, time.December, 2, 9, 0, 0, 0)
	svc := New(Deps{Pool: testPool, Now: fixedNow(now)})
	id := r.ID.String()

	for _, c := range []struct {
		name     string
		userID   uuid.UUID
		resumeID string
		body     []byte
		want     *auth.Error
	}{
		{"読めない本文", userID, id, []byte(`{`), errUnreadableInput()},
		{"51文字", userID, id, jsonBody(t, map[string]any{"desiredRate": strings.Repeat("あ", 51)}), fieldError("desiredRate", MessageDesiredRateTooLong)},
		{"無い経歴書", userID, uuid.NewString(), []byte(`{}`), errResumeNotFound()},
		{"ほかの利用者", insertTestUser(t), id, []byte(`{}`), errResumeNotFound()},
	} {
		_, err := svc.UpdateWorkingConditions(t.Context(), c.userID, c.resumeID, c.body)
		assertError(t, c.name, err, c.want)
	}
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))

	want := sorted(r)
	want.UpdatedAt = now
	for _, c := range []struct {
		body string
		want WorkingConditions
	}{
		{
			`{"availableDays":"週3日","availableFrom":"即日","workStyle":"リモート","nearestStation":"渋谷駅","desiredRate":"60万円"}`,
			WorkingConditions{AvailableDays: ptr("週3日"), AvailableFrom: ptr("即日"), WorkStyle: ptr("リモート"), NearestStation: ptr("渋谷駅"), DesiredRate: ptr("60万円")},
		},
		{`{"availableDays":"","availableFrom":" 　","workStyle":null,"desiredRate":"70万円"}`, WorkingConditions{DesiredRate: ptr("70万円")}},
	} {
		got, err := svc.UpdateWorkingConditions(t.Context(), userID, id, []byte(c.body))
		if err != nil {
			t.Fatalf("稼働条件を更新できません: %v", err)
		}
		want.WorkingConditions = c.want
		assertResume(t, got, want)
		assertResume(t, mustFind(t, userID, r.ID), want)
	}
}

// TestService_CareerOtherUser は、ほかの利用者の経歴書の職歴を足しも書き換えも消しもせず、無い経歴書と同じ誤りを返すことを確かめる。
func TestService_CareerOtherUser(t *testing.T) {
	owner := insertTestUser(t)
	r := fullResume(owner)
	saveResume(t, r)
	other := insertTestUser(t)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id, item := r.ID.String(), r.Careers[1].ID.String()
	body := careerBody(t, "株式会社C", "2010-04", "2015-03", false)

	_, err := svc.CreateCareer(ctx, other, id, body)
	assertResumeNotFound(t, err)
	_, err = svc.UpdateCareer(ctx, other, id, item, body)
	assertResumeNotFound(t, err)
	assertResumeNotFound(t, svc.DeleteCareer(ctx, other, id, item))
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

// TestService_CareerOfOtherResume は、経路の経歴書と別の経歴書の職歴を書き換えも消しもせず、無い職歴と同じ誤りを返すことを確かめる。
func TestService_CareerOfOtherResume(t *testing.T) {
	userID := insertTestUser(t)
	r1, r2 := fullResume(userID), fullResume(userID)
	r2.Name = "経歴書2"
	saveResume(t, r1)
	saveResume(t, r2)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	item := r1.Careers[1].ID.String()

	_, err := svc.UpdateCareer(ctx, userID, r2.ID.String(), item, careerBody(t, "株式会社C", "2010-04", "2015-03", false))
	assertError(t, "更新", err, errNotFound(MessageCareerNotFound))
	assertError(t, "削除", svc.DeleteCareer(ctx, userID, r2.ID.String(), item), errNotFound(MessageCareerNotFound))
	assertResume(t, mustFind(t, userID, r1.ID), sorted(r1))
	assertResume(t, mustFind(t, userID, r2.ID), sorted(r2))
}

// TestService_CareerCreateOtherUserAtLimit は、ほかの利用者の上限に達した経歴書への職歴の追加に、上限の誤りではなく無い経歴書の誤りを返し、
// 持ち主の追加には上限の誤りを返すことを確かめる。
func TestService_CareerCreateOtherUserAtLimit(t *testing.T) {
	owner := insertTestUser(t)
	r := emptyResume(owner, "経歴書")
	r.Careers = manyCareers(careerLimit.limit)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	// 本文の期間は決まりに外れる。経歴書と上限の誤りは、期間の誤りより先に返る。
	body := careerBody(t, "株式会社C", "2010-04", "", false)

	_, err := svc.CreateCareer(t.Context(), insertTestUser(t), r.ID.String(), body)
	assertResumeNotFound(t, err)
	_, err = svc.CreateCareer(t.Context(), owner, r.ID.String(), body)
	assertError(t, "持ち主の追加", err, errLimitReached(MessageCareerLimitFormat, 30, 30))
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

// 経歴書の ID も読めなければ、無い経歴書の誤りを返す。
func TestService_CareerUnreadableItemID(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	body := careerBody(t, "株式会社C", "2010-04", "2015-03", false)

	for _, item := range unreadableIDs {
		_, err := svc.UpdateCareer(ctx, userID, r.ID.String(), item, body)
		assertError(t, "更新 "+item, err, errNotFound(MessageCareerNotFound))
		assertError(t, "削除 "+item, svc.DeleteCareer(ctx, userID, r.ID.String(), item), errNotFound(MessageCareerNotFound))
	}
	_, err := svc.UpdateCareer(ctx, userID, "abc", "abc", body)
	assertResumeNotFound(t, err)
	assertResumeNotFound(t, svc.DeleteCareer(ctx, userID, "abc", "abc"))
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))
}

// 4つの追加を確実に重ねるため、別のトランザクションが経歴書の行に鍵をかけておき、4つの追加がすべて鍵を待ってから鍵を外す。
// 追加が経歴書の行に鍵をかけずに職歴を数えると、4つとも鍵を待つ前に29件を数えるので、4つとも通る。
func TestService_EditResumeConcurrentLimit(t *testing.T) {
	ctx := t.Context()
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	r.Careers = manyCareers(careerLimit.limit - 1)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})

	const n = 4
	bodies := make([][]byte, n)
	for i := range bodies {
		bodies[i] = careerBody(t, fmt.Sprintf("並行%d", i), fmt.Sprintf("201%d-01", i), fmt.Sprintf("201%d-06", i), false)
	}
	holder, err := testPool.Begin(ctx)
	if err != nil {
		t.Fatalf("鍵をかけるトランザクションを始められない: %v", err)
	}
	t.Cleanup(func() {
		if err := holder.Rollback(context.Background()); err != nil && !errors.Is(err, pgx.ErrTxClosed) {
			t.Errorf("鍵をかけたトランザクションを閉じられない: %v", err)
		}
	})
	if _, err := holder.Exec(ctx, `SELECT id FROM resumes WHERE id = $1::uuid FOR UPDATE`, r.ID.String()); err != nil {
		t.Fatalf("経歴書の行に鍵をかけられない: %v", err)
	}
	errs := make([]error, n)
	var wg sync.WaitGroup
	for i := range n {
		wg.Go(func() {
			_, errs[i] = svc.CreateCareer(ctx, userID, r.ID.String(), bodies[i])
		})
	}
	waitForLockWaiters(t, n)
	if err := holder.Commit(ctx); err != nil {
		t.Errorf("経歴書の行の鍵を外せない: %v", err)
	}
	wg.Wait()

	ok := 0
	for i, err := range errs {
		if err == nil {
			ok++
			continue
		}
		assertError(t, fmt.Sprintf("追加%d", i), err, errLimitReached(MessageCareerLimitFormat, 30, 30))
	}
	if ok != 1 {
		t.Errorf("通った追加の数: got %d, want 1", ok)
	}
	if got := len(mustFind(t, userID, r.ID).Careers); got != careerLimit.limit {
		t.Errorf("職歴の数: got %d, want %d", got, careerLimit.limit)
	}
}

// 項目の追加と更新の答えの更新の日時は、丸める前の値であり、作成の日時は、データベースの値である。
func TestService_EditResumeReturnsUnroundedUpdatedAt(t *testing.T) {
	userID := insertTestUser(t)
	r := emptyResume(userID, "経歴書")
	r.CreatedAt = japanTime(2026, time.November, 1, 9, 0, 0, 654321000)
	saveResume(t, r)
	now := japanTime(2026, time.November, 14, 10, 23, 45, 123456500)
	svc := New(Deps{Pool: testPool, Now: fixedNow(now)})
	ctx := t.Context()
	id := r.ID.String()

	check := func(name string, got Resume, err error) {
		t.Helper()
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if !got.UpdatedAt.Equal(now) || got.UpdatedAt.Location() != japanZone {
			t.Errorf("%s: 答えの更新の日時: got %v, want %v", name, got.UpdatedAt, now)
		}
		if !got.CreatedAt.Equal(r.CreatedAt) || got.CreatedAt.Location() != japanZone {
			t.Errorf("%s: 答えの作成の日時: got %v, want データベースの値 %v", name, got.CreatedAt, r.CreatedAt)
		}
		created, updated, _ := storedTimes(t, r.ID)
		if created != "2026-11-01 09:00:00.654321" || updated != "2026-11-14 10:23:45.123457" {
			t.Errorf("%s: 表の日時: 作成=%s 更新=%s", name, created, updated)
		}
	}
	got, err := svc.CreateCareer(ctx, userID, id, careerBody(t, "株式会社C", "2010-04", "2015-03", false))
	check("職歴の追加", got, err)
	got, err = svc.UpdateCareer(ctx, userID, id, got.Careers[0].ID.String(), careerBody(t, "株式会社D", "2010-04", "2015-03", false))
	check("職歴の更新", got, err)
	got, err = svc.CreateProject(ctx, userID, id, projectBody(t, "案件", "2010-04", "", true))
	check("プロジェクトの追加", got, err)
	got, err = svc.UpdateProject(ctx, userID, id, got.Projects[0].ID.String(), projectBody(t, "案件2", "2010-04", "", true))
	check("プロジェクトの更新", got, err)
}

// プロジェクトどうしの期間は重なってよい。
func TestService_ProjectCreateUpdateDelete(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	clock := &testClock{now: japanTime(2026, time.December, 1, 9, 0, 0, 0)}
	svc := New(Deps{Pool: testPool, Now: clock.Now})
	ctx := t.Context()

	got, err := svc.CreateProject(ctx, userID, strings.ToUpper(r.ID.String()), projectBody(t, "新案件", "2021-02", "", true))
	if err != nil {
		t.Fatalf("プロジェクトを足せません: %v", err)
	}
	id := addedID(t, got.Projects, r.Projects, projectIDOf)
	want := r
	want.Projects = append(slicesClone(r.Projects), fieldsProject(id, "新案件", Period{StartDate: YearMonth{2021, time.February}, Active: true}))
	want = sorted(want)
	want.UpdatedAt = clock.now
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)

	clock.now = japanTime(2026, time.December, 2, 9, 0, 0, 0)
	got, err = svc.UpdateProject(ctx, userID, r.ID.String(), strings.ToUpper(id.String()), projectBody(t, "新案件2", "2016-06", "2019-12", false))
	if err != nil {
		t.Fatalf("プロジェクトを更新できません: %v", err)
	}
	want.Projects = replaceEntry(want.Projects, fieldsProject(id, "新案件2", Period{StartDate: YearMonth{2016, time.June}, EndDate: yearMonth(2019, time.December)}), projectIDOf)
	want = sorted(want)
	want.UpdatedAt = clock.now
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)

	clock.now = japanTime(2026, time.December, 3, 9, 0, 0, 0)
	if err := svc.DeleteProject(ctx, userID, r.ID.String(), id.String()); err != nil {
		t.Fatalf("プロジェクトを消せません: %v", err)
	}
	want = sorted(r)
	want.UpdatedAt = clock.now
	assertResume(t, mustFind(t, userID, r.ID), want)
	if n := countTechStackRows(t, id); n != 0 {
		t.Errorf("消したプロジェクトの技術スタックの行: got %d, want 0", n)
	}
}

// 本文、入力欄、経歴書、上限、プロジェクト、期間の順に誤りを確かめる。
func TestService_ProjectErrors(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id, item, missing := r.ID.String(), r.Projects[1].ID.String(), uuid.NewString()
	valid := projectBody(t, "新案件", "2021-02", "", true)
	create := func(resumeID string, body []byte) error {
		_, err := svc.CreateProject(ctx, userID, resumeID, body)
		return err
	}
	update := func(resumeID, projectID string, body []byte) error {
		_, err := svc.UpdateProject(ctx, userID, resumeID, projectID, body)
		return err
	}
	noMaintenance := projectFields("新案件", "2021-02", "", true)
	delete(noMaintenance, "maintenance")
	projectMissing := errNotFound(MessageProjectNotFound)

	for _, c := range []struct {
		name string
		err  error
		want *auth.Error
	}{
		{"追加: 読めない本文と読めない ID", create("abc", []byte(`{`)), errUnreadableInput()},
		{"追加: 入力欄の誤りと読めない ID", create("abc", jsonBody(t, noMaintenance)), fieldError("maintenance", MessageNotNull)},
		{"追加: 読めない ID", create("abc", valid), errResumeNotFound()},
		{"追加: 無い経歴書", create(missing, valid), errResumeNotFound()},
		{"追加: 終了が開始より前", create(id, projectBody(t, "新案件", "2021-02", "2021-01", false)), fieldError("endDate", MessageEndDateBeforeStart)},
		{"更新: 読めない本文", update("abc", "abc", []byte(`{`)), errUnreadableInput()},
		{"更新: 入力欄の誤りと無いプロジェクト", update(id, missing, jsonBody(t, noMaintenance)), fieldError("maintenance", MessageNotNull)},
		{"更新: 無い経歴書", update(missing, item, valid), errResumeNotFound()},
		{"更新: 無いプロジェクト", update(id, missing, valid), projectMissing},
		{"更新: 無いプロジェクトと期間の誤り", update(id, missing, projectBody(t, "新案件", "2021-02", "", false)), projectMissing},
		{"更新: 職歴の ID", update(id, r.Careers[0].ID.String(), valid), projectMissing},
		{"更新: 期間の誤り", update(id, item, projectBody(t, "新案件", "2021-02", "2022-01", true)), fieldError("endDate", MessageEndDateWhileOngoing)},
		{"削除: 無い経歴書", svc.DeleteProject(ctx, userID, missing, item), errResumeNotFound()},
		{"削除: 無いプロジェクト", svc.DeleteProject(ctx, userID, id, missing), projectMissing},
		{"削除: 職歴の ID", svc.DeleteProject(ctx, userID, id, r.Careers[0].ID.String()), projectMissing},
	} {
		assertError(t, c.name, c.err, c.want)
	}
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))
}

// TestService_ProjectOtherUser は、ほかの利用者の経歴書のプロジェクトを足しも書き換えも消しもせず、無い経歴書と同じ誤りを返すことを確かめる。
func TestService_ProjectOtherUser(t *testing.T) {
	owner := insertTestUser(t)
	r := fullResume(owner)
	saveResume(t, r)
	other := insertTestUser(t)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id, item := r.ID.String(), r.Projects[1].ID.String()
	body := projectBody(t, "新案件", "2021-02", "", true)

	_, err := svc.CreateProject(ctx, other, id, body)
	assertResumeNotFound(t, err)
	_, err = svc.UpdateProject(ctx, other, id, item, body)
	assertResumeNotFound(t, err)
	assertResumeNotFound(t, svc.DeleteProject(ctx, other, id, item))
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

// TestService_ProjectOfOtherResume は、経路の経歴書と別の経歴書のプロジェクトを書き換えも消しもせず、無いプロジェクトと同じ誤りを返すことを確かめる。
func TestService_ProjectOfOtherResume(t *testing.T) {
	userID := insertTestUser(t)
	r1, r2 := fullResume(userID), fullResume(userID)
	r2.Name = "経歴書2"
	saveResume(t, r1)
	saveResume(t, r2)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	item := r1.Projects[1].ID.String()

	_, err := svc.UpdateProject(ctx, userID, r2.ID.String(), item, projectBody(t, "新案件", "2021-02", "", true))
	assertError(t, "更新", err, errNotFound(MessageProjectNotFound))
	assertError(t, "削除", svc.DeleteProject(ctx, userID, r2.ID.String(), item), errNotFound(MessageProjectNotFound))
	assertResume(t, mustFind(t, userID, r1.ID), sorted(r1))
	assertResume(t, mustFind(t, userID, r2.ID), sorted(r2))
}

// TestService_ProjectCreateOtherUserAtLimit は、ほかの利用者の上限に達した経歴書へのプロジェクトの追加に、上限の誤りではなく無い経歴書の誤りを返し、
// 持ち主の追加には上限の誤りを返すことを確かめる。
func TestService_ProjectCreateOtherUserAtLimit(t *testing.T) {
	owner := insertTestUser(t)
	r := emptyResume(owner, "経歴書")
	r.Projects = manyProjects(projectLimit.limit)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	// 本文の期間は決まりに外れる。経歴書と上限の誤りは、期間の誤りより先に返る。
	body := projectBody(t, "新案件", "2021-02", "2021-01", false)

	_, err := svc.CreateProject(t.Context(), insertTestUser(t), r.ID.String(), body)
	assertResumeNotFound(t, err)
	_, err = svc.CreateProject(t.Context(), owner, r.ID.String(), body)
	assertError(t, "持ち主の追加", err, errLimitReached(MessageProjectLimitFormat, 100, 100))
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

// 経歴書の ID も読めなければ、無い経歴書の誤りを返す。
func TestService_ProjectUnreadableItemID(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	body := projectBody(t, "新案件", "2021-02", "", true)

	for _, item := range unreadableIDs {
		_, err := svc.UpdateProject(ctx, userID, r.ID.String(), item, body)
		assertError(t, "更新 "+item, err, errNotFound(MessageProjectNotFound))
		assertError(t, "削除 "+item, svc.DeleteProject(ctx, userID, r.ID.String(), item), errNotFound(MessageProjectNotFound))
	}
	_, err := svc.UpdateProject(ctx, userID, "abc", "abc", body)
	assertResumeNotFound(t, err)
	assertResumeNotFound(t, svc.DeleteProject(ctx, userID, "abc", "abc"))
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))
}

// 技術スタックが書けないときは、プロジェクトの行も経歴書の更新の日時も書かない。
func TestService_ProjectWithTechStack(t *testing.T) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	clock := &testClock{now: japanTime(2026, time.December, 1, 9, 0, 0, 0)}
	svc := New(Deps{Pool: testPool, Now: clock.Now})
	ctx := t.Context()
	id := r.ID.String()

	got, err := svc.CreateProject(ctx, userID, id, projectBody(t, "新案件", "2021-02", "", true))
	if err != nil {
		t.Fatalf("プロジェクトを足せません: %v", err)
	}
	pid := addedID(t, got.Projects, r.Projects, projectIDOf)
	if n := countTechStackRows(t, pid); n != 1 {
		t.Errorf("足したプロジェクトの技術スタックの行: got %d, want 1", n)
	}
	m := projectFields("新案件", "2021-02", "", true)
	m["frontendLanguages"] = []any{"Go"}
	delete(m, "editors")
	got, err = svc.UpdateProject(ctx, userID, id, pid.String(), jsonBody(t, m))
	if err != nil {
		t.Fatalf("プロジェクトを更新できません: %v", err)
	}
	want := fieldsProject(pid, "新案件", Period{StartDate: YearMonth{2021, time.February}, Active: true})
	want.TechStack.Frontend.Languages = []*string{ptr("Go")}
	want.TechStack.Tools.Editors = nil
	stored := mustFind(t, userID, r.ID)
	for name, ps := range map[string][]Project{"答え": got.Projects, "読み直し": stored.Projects} {
		if i := slices.IndexFunc(ps, func(p Project) bool { return p.ID == pid }); i < 0 || !reflect.DeepEqual(ps[i], want) {
			t.Errorf("%s: 更新したプロジェクトが違う\n got: %+v\nwant: %+v", name, ps, want)
		}
	}

	clock.now = japanTime(2026, time.December, 2, 9, 0, 0, 0)
	broken := projectFields("壊れた案件", "2021-02", "", true)
	broken["editors"] = []any{"a\x00b"}
	_, err = svc.CreateProject(ctx, userID, id, jsonBody(t, broken))
	_, err2 := svc.UpdateProject(ctx, userID, id, pid.String(), jsonBody(t, broken))
	for name, e := range map[string]error{"追加": err, "更新": err2} {
		var ae *auth.Error
		if e == nil || errors.As(e, &ae) {
			t.Errorf("%s: 技術スタックが書けない要求の誤り: got %v, want データベースの誤り", name, e)
		}
	}
	assertResume(t, mustFind(t, userID, r.ID), stored)
}

func waitForLockWaiters(t *testing.T, n int) {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for {
		var waiting int
		if err := testPool.QueryRow(t.Context(),
			`SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'`,
		).Scan(&waiting); err != nil {
			t.Errorf("鍵を待つ接続を数えられない: %v", err)
			return
		}
		if waiting >= n {
			return
		}
		if time.Now().After(deadline) {
			t.Errorf("鍵を待つ接続の数: got %d, want %d 以上", waiting, n)
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
}

// entrySection は、資格、ポートフォリオ、SNS、自己PR の4つの欄の項目の変更のテストが使う、欄ごとの違いである。
type entrySection[E any] struct {
	entries  func(r *Resume) *[]E
	id       func(E) uuid.UUID
	notFound string
	limit    limitRule
	// empty は、{} の本文への入力欄の誤りである。
	empty *auth.Error
	// body は i 番目の正しい本文を書き、entry は i 番目の本文から作る項目を返す。
	body   func(t *testing.T, i int) []byte
	entry  func(id uuid.UUID, i int) E
	many   func(n int) []E
	create func(s *Service, ctx context.Context, userID uuid.UUID, resumeID string, body []byte) (Resume, error)
	update func(s *Service, ctx context.Context, userID uuid.UUID, resumeID, itemID string, body []byte) (Resume, error)
	del    func(s *Service, ctx context.Context, userID uuid.UUID, resumeID, itemID string) error
}

func manyEntries[E any](n int, f func(i int) E) []E {
	es := make([]E, n)
	for i := range es {
		es[i] = f(i)
	}
	return es
}

var certificationSection = entrySection[Certification]{
	entries:  func(r *Resume) *[]Certification { return &r.Certifications },
	id:       certificationIDOf,
	notFound: MessageCertificationNotFound,
	limit:    certificationLimit,
	empty: auth.ErrInvalidInput(map[string][]string{
		"name": {MessageCertificationNameRequired}, "date": {MessageCertificationDateRequired},
	}),
	body: func(t *testing.T, i int) []byte {
		return jsonBody(t, map[string]any{"name": fmt.Sprintf("資格%d", i), "date": fmt.Sprintf("2020-%02d", i+1)})
	},
	entry: func(id uuid.UUID, i int) Certification {
		return Certification{ID: id, Name: fmt.Sprintf("資格%d", i), Date: YearMonth{2020, time.Month(i + 1)}}
	},
	many: func(n int) []Certification {
		return manyEntries(n, func(i int) Certification {
			return Certification{ID: uuid.New(), Name: fmt.Sprintf("資格%d", i), Date: YearMonth{2000, time.January}}
		})
	},
	create: (*Service).CreateCertification,
	update: (*Service).UpdateCertification,
	del:    (*Service).DeleteCertification,
}

// portfolioSection の本文は、0番目だけが技術スタックの鍵を持つ。技術スタックの値の有る無しを、追加と更新の両方で写すことを確かめるためである。
var portfolioSection = entrySection[Portfolio]{
	entries:  func(r *Resume) *[]Portfolio { return &r.Portfolios },
	id:       portfolioIDOf,
	notFound: MessagePortfolioNotFound,
	limit:    portfolioLimit,
	empty: auth.ErrInvalidInput(map[string][]string{
		"name": {MessagePortfolioNameRequired}, "overview": {MessagePortfolioOverviewRequired}, "link": {MessageLinkRequired},
	}),
	body: func(t *testing.T, i int) []byte {
		m := map[string]any{
			"name": fmt.Sprintf("作品%d", i), "overview": fmt.Sprintf("作品の概要%d", i), "link": fmt.Sprintf("https://example.com/p%d", i),
		}
		if i == 0 {
			m["techStack"] = "Go, React"
		}
		return jsonBody(t, m)
	},
	entry: func(id uuid.UUID, i int) Portfolio {
		p := Portfolio{
			ID: id, Name: fmt.Sprintf("作品%d", i), Overview: fmt.Sprintf("作品の概要%d", i), Link: fmt.Sprintf("https://example.com/p%d", i),
		}
		if i == 0 {
			p.TechStack = ptr("Go, React")
		}
		return p
	},
	many: func(n int) []Portfolio {
		return manyEntries(n, func(i int) Portfolio {
			return Portfolio{ID: uuid.New(), Name: fmt.Sprintf("作品%d", i), Overview: "概要", Link: fmt.Sprintf("https://example.com/%d", i)}
		})
	},
	create: (*Service).CreatePortfolio,
	update: (*Service).UpdatePortfolio,
	del:    (*Service).DeletePortfolio,
}

var snsPlatformSection = entrySection[SnsPlatform]{
	entries:  func(r *Resume) *[]SnsPlatform { return &r.SnsPlatforms },
	id:       snsPlatformIDOf,
	notFound: MessageSnsPlatformNotFound,
	limit:    snsPlatformLimit,
	empty: auth.ErrInvalidInput(map[string][]string{
		"name": {MessageSnsPlatformNameRequired}, "link": {MessageLinkRequired},
	}),
	body: func(t *testing.T, i int) []byte {
		return jsonBody(t, map[string]any{"name": fmt.Sprintf("SNS%d", i), "link": fmt.Sprintf("https://sns.example.com/%d", i)})
	},
	entry: func(id uuid.UUID, i int) SnsPlatform {
		return SnsPlatform{ID: id, Name: fmt.Sprintf("SNS%d", i), Link: fmt.Sprintf("https://sns.example.com/%d", i)}
	},
	many: func(n int) []SnsPlatform {
		return manyEntries(n, func(i int) SnsPlatform {
			return SnsPlatform{ID: uuid.New(), Name: fmt.Sprintf("SNS%d", i), Link: fmt.Sprintf("https://example.com/%d", i)}
		})
	},
	create: (*Service).CreateSnsPlatform,
	update: (*Service).UpdateSnsPlatform,
	del:    (*Service).DeleteSnsPlatform,
}

var selfPromotionSection = entrySection[SelfPromotion]{
	entries:  func(r *Resume) *[]SelfPromotion { return &r.SelfPromotions },
	id:       selfPromotionIDOf,
	notFound: MessageSelfPromotionNotFound,
	limit:    selfPromotionLimit,
	empty: auth.ErrInvalidInput(map[string][]string{
		"title": {MessageSelfPromotionTitleRequired}, "content": {MessageSelfPromotionContentRequired},
	}),
	body: func(t *testing.T, i int) []byte {
		return jsonBody(t, map[string]any{"title": fmt.Sprintf("題%d", i), "content": fmt.Sprintf("本文%d", i)})
	},
	entry: func(id uuid.UUID, i int) SelfPromotion {
		return SelfPromotion{ID: id, Title: fmt.Sprintf("題%d", i), Content: fmt.Sprintf("本文%d", i)}
	},
	many: func(n int) []SelfPromotion {
		return manyEntries(n, func(i int) SelfPromotion {
			return SelfPromotion{ID: uuid.New(), Title: fmt.Sprintf("題%d", i), Content: "本文"}
		})
	},
	create: (*Service).CreateSelfPromotion,
	update: (*Service).UpdateSelfPromotion,
	del:    (*Service).DeleteSelfPromotion,
}

// 項目の ID と経歴書の ID は、大文字で書いても読む。
func entryCreateUpdateDelete[E any](t *testing.T, sec entrySection[E]) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	clock := &testClock{now: japanTime(2026, time.December, 1, 9, 0, 0, 0)}
	svc := New(Deps{Pool: testPool, Now: clock.Now})
	ctx := t.Context()

	got, err := sec.create(svc, ctx, userID, strings.ToUpper(r.ID.String()), sec.body(t, 0))
	if err != nil {
		t.Fatalf("項目を足せません: %v", err)
	}
	id := addedID(t, *sec.entries(&got), *sec.entries(&r), sec.id)
	want := r
	*sec.entries(&want) = append(slicesClone(*sec.entries(&r)), sec.entry(id, 0))
	want = sorted(want)
	want.UpdatedAt = clock.now
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)

	clock.now = japanTime(2026, time.December, 2, 9, 0, 0, 0)
	got, err = sec.update(svc, ctx, userID, r.ID.String(), strings.ToUpper(id.String()), sec.body(t, 1))
	if err != nil {
		t.Fatalf("項目を更新できません: %v", err)
	}
	*sec.entries(&want) = replaceEntry(*sec.entries(&want), sec.entry(id, 1), sec.id)
	want = sorted(want)
	want.UpdatedAt = clock.now
	assertResume(t, got, want)
	assertResume(t, mustFind(t, userID, r.ID), want)

	clock.now = japanTime(2026, time.December, 3, 9, 0, 0, 0)
	if err := sec.del(svc, ctx, userID, r.ID.String(), strings.ToUpper(id.String())); err != nil {
		t.Fatalf("項目を消せません: %v", err)
	}
	want = sorted(r)
	want.UpdatedAt = clock.now
	assertResume(t, mustFind(t, userID, r.ID), want)
}

// 本文、入力欄、経歴書、項目の順に誤りを確かめる。
func entryErrors[E any](t *testing.T, sec entrySection[E]) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id, item, missing := r.ID.String(), sec.id((*sec.entries(&r))[1]).String(), uuid.NewString()
	otherSection := r.Careers[0].ID.String()
	valid := sec.body(t, 0)
	create := func(resumeID string, body []byte) error {
		_, err := sec.create(svc, ctx, userID, resumeID, body)
		return err
	}
	update := func(resumeID, itemID string, body []byte) error {
		_, err := sec.update(svc, ctx, userID, resumeID, itemID, body)
		return err
	}
	itemMissing := errNotFound(sec.notFound)

	for _, c := range []struct {
		name string
		err  error
		want *auth.Error
	}{
		{"追加: 読めない本文と読めない ID", create("abc", []byte(`{`)), errUnreadableInput()},
		{"追加: 入力欄の誤りと読めない ID", create("abc", []byte(`{}`)), sec.empty},
		{"追加: 読めない ID", create("abc", valid), errResumeNotFound()},
		{"追加: 無い経歴書", create(missing, valid), errResumeNotFound()},
		{"更新: 読めない本文", update("abc", "abc", []byte(`{`)), errUnreadableInput()},
		{"更新: 入力欄の誤りと無い項目", update(id, missing, []byte(`{}`)), sec.empty},
		{"更新: 無い経歴書", update(missing, item, valid), errResumeNotFound()},
		{"更新: 無い項目", update(id, missing, valid), itemMissing},
		{"更新: 職歴の ID", update(id, otherSection, valid), itemMissing},
		{"削除: 無い経歴書", sec.del(svc, ctx, userID, missing, item), errResumeNotFound()},
		{"削除: 無い項目", sec.del(svc, ctx, userID, id, missing), itemMissing},
		{"削除: 職歴の ID", sec.del(svc, ctx, userID, id, otherSection), itemMissing},
	} {
		assertError(t, c.name, c.err, c.want)
	}
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))
}

func entryOtherUser[E any](t *testing.T, sec entrySection[E]) {
	owner := insertTestUser(t)
	r := fullResume(owner)
	saveResume(t, r)
	other := insertTestUser(t)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	id, item := r.ID.String(), sec.id((*sec.entries(&r))[1]).String()

	_, err := sec.create(svc, ctx, other, id, sec.body(t, 0))
	assertResumeNotFound(t, err)
	_, err = sec.update(svc, ctx, other, id, item, sec.body(t, 0))
	assertResumeNotFound(t, err)
	assertResumeNotFound(t, sec.del(svc, ctx, other, id, item))
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

func entryOfOtherResume[E any](t *testing.T, sec entrySection[E]) {
	userID := insertTestUser(t)
	r1, r2 := fullResume(userID), fullResume(userID)
	r2.Name = "経歴書2"
	saveResume(t, r1)
	saveResume(t, r2)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	item := sec.id((*sec.entries(&r1))[1]).String()

	_, err := sec.update(svc, ctx, userID, r2.ID.String(), item, sec.body(t, 0))
	assertError(t, "更新", err, errNotFound(sec.notFound))
	assertError(t, "削除", sec.del(svc, ctx, userID, r2.ID.String(), item), errNotFound(sec.notFound))
	assertResume(t, mustFind(t, userID, r1.ID), sorted(r1))
	assertResume(t, mustFind(t, userID, r2.ID), sorted(r2))
}

func entryCreateOtherUserAtLimit[E any](t *testing.T, sec entrySection[E]) {
	owner := insertTestUser(t)
	r := emptyResume(owner, "経歴書")
	*sec.entries(&r) = sec.many(sec.limit.limit)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})

	_, err := sec.create(svc, t.Context(), insertTestUser(t), r.ID.String(), sec.body(t, 0))
	assertResumeNotFound(t, err)
	_, err = sec.create(svc, t.Context(), owner, r.ID.String(), sec.body(t, 0))
	assertError(t, "持ち主の追加", err, errLimitReached(sec.limit.format, sec.limit.limit, sec.limit.limit))
	assertResume(t, mustFind(t, owner, r.ID), sorted(r))
}

// 経歴書の ID も読めなければ、無い経歴書の誤りを返す。
func entryUnreadableItemID[E any](t *testing.T, sec entrySection[E]) {
	userID := insertTestUser(t)
	r := fullResume(userID)
	saveResume(t, r)
	svc := New(Deps{Pool: testPool})
	ctx := t.Context()
	body := sec.body(t, 0)

	for _, item := range unreadableIDs {
		_, err := sec.update(svc, ctx, userID, r.ID.String(), item, body)
		assertError(t, "更新 "+item, err, errNotFound(sec.notFound))
		assertError(t, "削除 "+item, sec.del(svc, ctx, userID, r.ID.String(), item), errNotFound(sec.notFound))
	}
	_, err := sec.update(svc, ctx, userID, "abc", "abc", body)
	assertResumeNotFound(t, err)
	assertResumeNotFound(t, sec.del(svc, ctx, userID, "abc", "abc"))
	assertResume(t, mustFind(t, userID, r.ID), sorted(r))
}

// TestService_CertificationCreateUpdateDelete は、資格の追加と更新と削除を確かめる。
func TestService_CertificationCreateUpdateDelete(t *testing.T) {
	entryCreateUpdateDelete(t, certificationSection)
}

// TestService_CertificationErrors は、資格の変更の誤りの順を確かめる。
func TestService_CertificationErrors(t *testing.T) { entryErrors(t, certificationSection) }

// TestService_CertificationOtherUser は、ほかの利用者の経歴書の資格を変えないことを確かめる。
func TestService_CertificationOtherUser(t *testing.T) { entryOtherUser(t, certificationSection) }

// TestService_CertificationOfOtherResume は、別の経歴書の資格を変えないことを確かめる。
func TestService_CertificationOfOtherResume(t *testing.T) {
	entryOfOtherResume(t, certificationSection)
}

// TestService_CertificationCreateOtherUserAtLimit は、ほかの利用者の上限に達した経歴書への資格の追加を確かめる。
func TestService_CertificationCreateOtherUserAtLimit(t *testing.T) {
	entryCreateOtherUserAtLimit(t, certificationSection)
}

// TestService_CertificationUnreadableItemID は、資格の ID が読めない更新と削除を確かめる。
func TestService_CertificationUnreadableItemID(t *testing.T) {
	entryUnreadableItemID(t, certificationSection)
}

// TestService_PortfolioCreateUpdateDelete は、ポートフォリオの追加と更新と削除を確かめる。
func TestService_PortfolioCreateUpdateDelete(t *testing.T) {
	entryCreateUpdateDelete(t, portfolioSection)
}

// TestService_PortfolioErrors は、ポートフォリオの変更の誤りの順を確かめる。
func TestService_PortfolioErrors(t *testing.T) { entryErrors(t, portfolioSection) }

// TestService_PortfolioOtherUser は、ほかの利用者の経歴書のポートフォリオを変えないことを確かめる。
func TestService_PortfolioOtherUser(t *testing.T) { entryOtherUser(t, portfolioSection) }

// TestService_PortfolioOfOtherResume は、別の経歴書のポートフォリオを変えないことを確かめる。
func TestService_PortfolioOfOtherResume(t *testing.T) { entryOfOtherResume(t, portfolioSection) }

// TestService_PortfolioCreateOtherUserAtLimit は、ほかの利用者の上限に達した経歴書へのポートフォリオの追加を確かめる。
func TestService_PortfolioCreateOtherUserAtLimit(t *testing.T) {
	entryCreateOtherUserAtLimit(t, portfolioSection)
}

// TestService_PortfolioUnreadableItemID は、ポートフォリオの ID が読めない更新と削除を確かめる。
func TestService_PortfolioUnreadableItemID(t *testing.T) { entryUnreadableItemID(t, portfolioSection) }

// TestService_SnsPlatformCreateUpdateDelete は、SNS の追加と更新と削除を確かめる。
func TestService_SnsPlatformCreateUpdateDelete(t *testing.T) {
	entryCreateUpdateDelete(t, snsPlatformSection)
}

// TestService_SnsPlatformErrors は、SNS の変更の誤りの順を確かめる。
func TestService_SnsPlatformErrors(t *testing.T) { entryErrors(t, snsPlatformSection) }

// TestService_SnsPlatformOtherUser は、ほかの利用者の経歴書の SNS を変えないことを確かめる。
func TestService_SnsPlatformOtherUser(t *testing.T) { entryOtherUser(t, snsPlatformSection) }

// TestService_SnsPlatformOfOtherResume は、別の経歴書の SNS を変えないことを確かめる。
func TestService_SnsPlatformOfOtherResume(t *testing.T) { entryOfOtherResume(t, snsPlatformSection) }

// TestService_SnsPlatformCreateOtherUserAtLimit は、ほかの利用者の上限に達した経歴書への SNS の追加を確かめる。
func TestService_SnsPlatformCreateOtherUserAtLimit(t *testing.T) {
	entryCreateOtherUserAtLimit(t, snsPlatformSection)
}

// TestService_SnsPlatformUnreadableItemID は、SNS の ID が読めない更新と削除を確かめる。
func TestService_SnsPlatformUnreadableItemID(t *testing.T) {
	entryUnreadableItemID(t, snsPlatformSection)
}

// TestService_SelfPromotionCreateUpdateDelete は、自己PR の追加と更新と削除を確かめる。
func TestService_SelfPromotionCreateUpdateDelete(t *testing.T) {
	entryCreateUpdateDelete(t, selfPromotionSection)
}

// TestService_SelfPromotionErrors は、自己PR の変更の誤りの順を確かめる。
func TestService_SelfPromotionErrors(t *testing.T) { entryErrors(t, selfPromotionSection) }

// TestService_SelfPromotionOtherUser は、ほかの利用者の経歴書の自己PR を変えないことを確かめる。
func TestService_SelfPromotionOtherUser(t *testing.T) { entryOtherUser(t, selfPromotionSection) }

// TestService_SelfPromotionOfOtherResume は、別の経歴書の自己PR を変えないことを確かめる。
func TestService_SelfPromotionOfOtherResume(t *testing.T) {
	entryOfOtherResume(t, selfPromotionSection)
}

// TestService_SelfPromotionCreateOtherUserAtLimit は、ほかの利用者の上限に達した経歴書への自己PR の追加を確かめる。
func TestService_SelfPromotionCreateOtherUserAtLimit(t *testing.T) {
	entryCreateOtherUserAtLimit(t, selfPromotionSection)
}

// TestService_SelfPromotionUnreadableItemID は、自己PR の ID が読めない更新と削除を確かめる。
func TestService_SelfPromotionUnreadableItemID(t *testing.T) {
	entryUnreadableItemID(t, selfPromotionSection)
}
