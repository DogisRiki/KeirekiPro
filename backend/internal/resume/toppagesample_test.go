package resume

import (
	"flag"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/pdf"
)

// scripts/make-top-page-sample.sh が渡す。
var topPageSampleOut = flag.String("top-page-sample-out", "", "トップページのサンプルの PDF を書くファイルのパス")

func names(v ...string) []*string {
	out := make([]*string, 0, len(v))
	for _, s := range v {
		out = append(out, ptr(s))
	}
	return out
}

// 氏名、会社名、経歴はすべて架空である。
func topPageSample() Resume {
	ym := func(y, m int) YearMonth { return YearMonth{Year: y, Month: time.Month(m)} }
	pe := func(y, m int) *YearMonth { v := ym(y, m); return &v }
	return Resume{
		Name: "職務経歴書", Date: Date{Year: 2026, Month: time.December, Day: 1}, LastName: ptr("山田"), FirstName: ptr("太郎"),
		Summary: ptr("Webアプリケーションの開発に約9年間従事しています。宿泊予約サイトのフロントエンド開発から始め、現在は法人向け受発注システムのバックエンドのリードエンジニアを担当しています。\n要件定義から運用まで一貫して経験し、業務の課題を整理したうえで設計に進めることを強みとしています。"),
		Careers: []Career{
			{CompanyName: "株式会社サンプルテック", Period: Period{StartDate: ym(2021, 4), Active: true}},
			{CompanyName: "サンプルシステム株式会社", Period: Period{StartDate: ym(2017, 4), EndDate: pe(2021, 3)}},
		},
		Projects: []Project{
			{
				CompanyName: "株式会社サンプルテック", Period: Period{StartDate: ym(2024, 4), Active: true}, Name: "法人向け受発注システムの新規開発",
				Overview: "電話とFAXで受け付けていた法人の注文を、Webで完結させるシステムを新規に開発しています。", TeamComp: "6名(PM1名、エンジニア5名)", Role: "バックエンドのリードエンジニアとして、APIの設計と実装、コードレビューを担当しています。",
				Achievement: "・受注の登録にかかる時間を、平均12分から4分に短縮\n・一覧画面のAPIの応答時間を、1.8秒から0.4秒に改善\n・テストの自動化により、リリースの頻度を月1回から週1回に変更",
				Process:     Process{Requirements: true, BasicDesign: true, DetailedDesign: true, Implementation: true, IntegrationTest: true, SystemTest: true},
				TechStack: TechStack{
					Frontend:       FrontendStacks[*string]{Languages: names("TypeScript"), Frameworks: names("React"), BuildTools: names("Vite"), TestingTools: names("Vitest", "Playwright")},
					Backend:        BackendStacks[*string]{Languages: names("Go"), TestingTools: names("testify"), Auth: names("OAuth 2.0")},
					Infrastructure: InfrastructureStacks[*string]{Clouds: names("AWS"), Containers: names("Docker"), Databases: names("PostgreSQL", "Redis"), CiCdTools: names("GitHub Actions"), IacTools: names("Terraform")},
					Tools:          ToolStacks[*string]{SourceControls: names("GitHub"), CommunicationTools: names("Slack"), Editors: names("Visual Studio Code")},
				},
			},
			{
				CompanyName: "株式会社サンプルテック", Period: Period{StartDate: ym(2021, 4), EndDate: pe(2024, 3)}, Name: "在庫管理システムの刷新",
				Overview: "オンプレミスで運用していた在庫管理システムを、クラウドへ移行しながら刷新しました。", TeamComp: "8名(PM1名、エンジニア7名)", Role: "バックエンドエンジニアとして、在庫の引き当て機能の設計と実装を担当しました。",
				Achievement: "・在庫数の不一致を、月20件から1件以下に削減\n・インフラの費用を、年間で約30%削減",
				Process:     Process{BasicDesign: true, DetailedDesign: true, Implementation: true, IntegrationTest: true, Maintenance: true},
				TechStack: TechStack{
					Backend:        BackendStacks[*string]{Languages: names("Java"), Frameworks: names("Spring Boot"), BuildTools: names("Gradle"), TestingTools: names("JUnit"), OrmTools: names("MyBatis")},
					Infrastructure: InfrastructureStacks[*string]{Clouds: names("AWS"), Containers: names("Docker"), Databases: names("PostgreSQL"), MonitoringTools: names("Datadog")},
					Tools:          ToolStacks[*string]{SourceControls: names("GitHub"), ProjectManagements: names("Jira")},
				},
			},
			{
				CompanyName: "サンプルシステム株式会社", Period: Period{StartDate: ym(2017, 7), EndDate: pe(2021, 3)}, Name: "宿泊予約サイトの開発と運用",
				Overview: "月間約50万人が利用する宿泊予約サイトの機能追加と運用を行いました。", TeamComp: "5名(PL1名、エンジニア4名)", Role: "フロントエンドエンジニアとして、検索画面と予約画面の実装を担当しました。",
				Achievement: "・検索画面の表示時間を、3.2秒から1.1秒に短縮\n・入力画面の改善により、予約の完了率を8%向上",
				Process:     Process{DetailedDesign: true, Implementation: true, IntegrationTest: true, Maintenance: true},
				TechStack: TechStack{
					Frontend:       FrontendStacks[*string]{Languages: names("JavaScript"), Frameworks: names("Vue.js"), TestingTools: names("Jest")},
					Backend:        BackendStacks[*string]{Languages: names("PHP"), Frameworks: names("Laravel")},
					Infrastructure: InfrastructureStacks[*string]{Databases: names("MySQL"), WebServers: names("nginx")},
				},
			},
		},
		Certifications: []Certification{{Name: "応用情報技術者試験", Date: ym(2019, 12)}, {Name: "AWS Certified Solutions Architect - Associate", Date: ym(2022, 6)}},
		Portfolios:     []Portfolio{{Name: "学習記録アプリ", Overview: "学習時間を記録し、週ごとにグラフで表示するWebアプリです。", TechStack: ptr("TypeScript / React / Go / PostgreSQL"), Link: "https://example.com/portfolio"}},
		SnsPlatforms:   []SnsPlatform{{Name: "GitHub", Link: "https://example.com/github"}},
		SelfPromotions: []SelfPromotion{
			{Title: "業務の課題から設計できること", Content: "利用部門への聞き取りから担当し、業務の課題を整理してから設計に進めています。受発注システムの開発では、入力項目を28個から12個に減らし、登録にかかる時間を短縮しました。"},
			{Title: "継続的な品質の改善", Content: "自動テストとコードレビューの手順を整備し、チームの全員が同じ手順でリリースできる環境を作りました。"},
		},
	}
}

// TestTopPageSample は、サンプルの経歴書が、利用者の経歴書と同じ決まりで出力できることを確かめる。
// -top-page-sample-out を渡すと、利用者の出力と同じ処理で PDF を作ってファイルに書く。
func TestTopPageSample(t *testing.T) {
	r := topPageSample()
	if e := checkExportRule(&r, false); e != nil {
		t.Fatalf("サンプルが出力の前提を満たさない: %v", e)
	}
	html, err := renderPDFHTML(buildExportModel(r), defaultPDFSettings())
	if err != nil {
		t.Fatalf("サンプルの HTML を作れない: %v", err)
	}
	for _, want := range []string{"山田 太郎", "株式会社サンプルテック", "宿泊予約サイトの開発と運用", "継続的な品質の改善"} {
		if !strings.Contains(html, want) {
			t.Errorf("サンプルの HTML に %q が無い", want)
		}
	}
	if *topPageSampleOut == "" {
		return
	}
	engine, err := pdf.New(pdf.Options{})
	if err != nil {
		t.Fatalf("PDF を作る部品を用意できない: %v", err)
	}
	defer engine.Close()
	b, err := engine.Render(t.Context(), html)
	if err != nil {
		t.Fatalf("サンプルの PDF を作れない: %v", err)
	}
	if err := os.WriteFile(*topPageSampleOut, b, 0o600); err != nil {
		t.Fatalf("サンプルの PDF を書けない: %v", err)
	}
}
