package resume

import (
	"fmt"
	"strings"
	"time"
	"unicode/utf8"
)

const exportTitle = "職務経歴書"

// exportModel は、Markdown と PDF のひな形が読む値である。ひな形は、値を欄の名前で読む。
type exportModel struct {
	Title           string
	AsOfDateLabel   string
	FullName        string
	Summary         string
	Conditions      []exportCondition
	Skills          []exportSkillGroup
	Careers         []exportCareer
	CompanySections []exportCompanySection
	Certifications  []exportCertification
	Portfolios      []exportPortfolio
	SnsPlatforms    []exportSnsPlatform
	SelfPromotions  []exportSelfPromotion
}

type exportCondition struct {
	Label string
	Value string
}

type exportCareer struct {
	PeriodLabel string
	// CompanyName は、業務委託の職歴では、会社名の後ろに freelanceSuffix を付けたものである。
	CompanyName string
}

type exportCompanySection struct {
	CompanyLabel string
	// Client は、会社が勤務先でなく取引先であることである。
	Client             bool
	CompanyPeriodLabel string
	Projects           []exportProject
}

type exportProject struct {
	PeriodStartLabel string
	PeriodEndLabel   string
	ProjectLabel     string
	ProjectName      string
	Overview         string
	TeamComp         string
	Role             string
	Achievements     []string
	Process          exportProcess
	// Tech は、Markdown が読む技術スタックである。書ける値が1つも無いとき nil にする。
	Tech *exportTech
	// TechSections は、PDF が読む技術スタックである。
	TechSections []exportTechSection
}

// Label は、行う工程の名前を「、」でつないだものである。
type exportProcess struct {
	Requirements    bool
	BasicDesign     bool
	DetailedDesign  bool
	Implementation  bool
	IntegrationTest bool
	SystemTest      bool
	Maintenance     bool
	Label           string
}

// exportTech は、Markdown が読む技術スタックである。書ける値が1つも無い大分類を nil にする。
// 小分類の並びは、空白だけの名前を除き、前後の空白を除き、重なりを除いたものであり、残らなければ nil にする。
type exportTech struct {
	Frontend       *FrontendStacks[string]
	Backend        *BackendStacks[string]
	Mobile         *MobileStacks[string]
	Infrastructure *InfrastructureStacks[string]
	DataAI         *DataAIStacks[string]
	Tools          *ToolStacks[string]
}

type exportTechSection struct {
	Title string
	Lines []exportTechLine
}

// Value は、名前を「、」でつないだものである。
type exportTechLine struct {
	Label string
	Value string
}

type exportCertification struct {
	AcquiredAtLabel string
	Name            string
}

type exportPortfolio struct {
	Name      string
	URL       string
	TechStack *string
	Overview  string
}

type exportSnsPlatform struct {
	Name string
	URL  string
}

type exportSelfPromotion struct {
	Title   string
	Content string
}

const freelanceSuffix = "（業務委託・フリーランス）"

func buildExportModel(r Resume) exportModel {
	m := exportModel{
		Title:         exportTitle,
		AsOfDateLabel: fmt.Sprintf("%d年%d月%d日現在", r.Date.Year, int(r.Date.Month), r.Date.Day),
		FullName:      formatExportFullName(r.LastName, r.FirstName),
	}
	if r.Summary != nil {
		m.Summary = *r.Summary
	}
	m.Conditions = buildExportConditions(r.WorkingConditions)
	m.Skills = buildExportSkills(r.Projects, YearMonth{Year: r.Date.Year, Month: r.Date.Month})
	for _, c := range r.Careers {
		name := c.CompanyName
		if c.ContractType == ContractFreelance {
			name += freelanceSuffix
		}
		m.Careers = append(m.Careers, exportCareer{PeriodLabel: formatExportPeriod(c.Period), CompanyName: name})
	}
	// 会社員として勤めたあとに業務委託で契約した会社は、勤務先と取引先の2つの見出しに分ける。
	type sectionKey struct {
		company string
		client  bool
	}
	index := map[sectionKey]int{}
	for _, p := range r.Projects {
		key := sectionKey{company: p.CompanyName, client: isClientProject(p, r.Careers)}
		i, ok := index[key]
		if !ok {
			i = len(m.CompanySections)
			index[key] = i
			m.CompanySections = append(m.CompanySections, exportCompanySection{
				CompanyLabel:       key.company,
				Client:             key.client,
				CompanyPeriodLabel: companyPeriodLabel(key.company, key.client, r.Careers),
			})
		}
		m.CompanySections[i].Projects = append(m.CompanySections[i].Projects, buildExportProject(p))
	}
	for _, c := range r.Certifications {
		m.Certifications = append(m.Certifications, exportCertification{AcquiredAtLabel: formatExportYearMonth(&c.Date), Name: c.Name})
	}
	for _, p := range r.Portfolios {
		m.Portfolios = append(m.Portfolios, exportPortfolio{Name: p.Name, URL: p.Link, TechStack: p.TechStack, Overview: p.Overview})
	}
	for _, s := range r.SnsPlatforms {
		m.SnsPlatforms = append(m.SnsPlatforms, exportSnsPlatform{Name: s.Name, URL: s.Link})
	}
	for _, s := range r.SelfPromotions {
		m.SelfPromotions = append(m.SelfPromotions, exportSelfPromotion{Title: s.Title, Content: s.Content})
	}
	return m
}

func buildExportProject(p Project) exportProject {
	return exportProject{
		PeriodStartLabel: formatExportYearMonth(&p.Period.StartDate),
		PeriodEndLabel:   formatExportPeriodEnd(p.Period),
		ProjectLabel:     p.Name + "（" + formatExportPeriod(p.Period) + "）",
		ProjectName:      p.Name,
		Overview:         p.Overview,
		TeamComp:         p.TeamComp,
		Role:             p.Role,
		Achievements:     splitAchievementLines(p.Achievement),
		Process:          buildExportProcess(p.Process),
		Tech:             buildExportTech(p.TechStack),
		TechSections:     buildExportTechSections(p.TechStack),
	}
}

// buildExportConditions は、入力した稼働条件だけを、画面の入力欄と同じ順に並べる。
func buildExportConditions(w WorkingConditions) []exportCondition {
	var conditions []exportCondition
	for _, c := range []struct {
		label string
		value *string
	}{
		{"稼働可能日数", w.AvailableDays},
		{"稼働開始可能日", w.AvailableFrom},
		{"稼働形態", w.WorkStyle},
		{"最寄り駅", w.NearestStation},
		{"希望単価", w.DesiredRate},
	} {
		if c.value != nil && notBlank(*c.value) {
			conditions = append(conditions, exportCondition{Label: c.label, Value: *c.value})
		}
	}
	return conditions
}

// isClientProject は、プロジェクトの会社が、勤務先でなく業務委託の取引先かを返す。
// 会社名が同じ職歴があれば、プロジェクトと期間が最も長く重なる職歴の就業形態に合わせる。
// 会社名が同じ職歴が無ければ、プロジェクトと期間が重なる業務委託の職歴があるかで決める。
// 職歴に自分の屋号を1件だけ書き、プロジェクトに取引先を書く人がいるためである。
func isClientProject(p Project, careers []Career) bool {
	var matched *Career
	longest := -1
	overlapsFreelance := false
	for i, c := range careers {
		months := sharedMonths(p.Period, c.Period)
		if c.CompanyName == p.CompanyName && months > longest {
			matched, longest = &careers[i], months
		}
		if c.ContractType == ContractFreelance && months > 0 {
			overlapsFreelance = true
		}
	}
	if matched != nil {
		return matched.ContractType == ContractFreelance
	}
	return overlapsFreelance
}

// sharedMonths は、2つの期間が重なる月の数を返す。両端の月を含めて数え、重ならなければ 0 を返す。
func sharedMonths(a, b Period) int {
	start := max(monthNumber(a.StartDate), monthNumber(b.StartDate))
	return max(min(lastMonthNumber(a), lastMonthNumber(b))-start+1, 0)
}

// 継続中の期間は、扱う年の範囲の最後の月まで続くものとする。
func lastMonthNumber(p Period) int {
	if p.EndDate == nil {
		return monthNumber(YearMonth{Year: maxYear, Month: time.December})
	}
	return monthNumber(*p.EndDate)
}

// companyPeriodLabel は、会社名と、勤務先か取引先かが同じ最初の職歴の期間を返す。会社名が空白だけのときと、
// 当てはまる職歴が無いときは、空の文字列を返す。
func companyPeriodLabel(company string, client bool, careers []Career) string {
	if !notBlank(company) {
		return ""
	}
	for _, c := range careers {
		if c.CompanyName == company && (c.ContractType == ContractFreelance) == client {
			return formatExportPeriod(c.Period)
		}
	}
	return ""
}

// trimSpaceAndControl は、前後の半角の空白と ASCII の制御の字(U+0000〜U+001F)を除く。
// 全角の空白は、行の頭の字下げに使うので残す。
func trimSpaceAndControl(s string) string {
	return strings.TrimFunc(s, func(r rune) bool { return r <= ' ' })
}

// formatExportFullName は、氏名を「姓 名」の形にする。値の無い姓と名は空の文字列とし、前後の空白を除く。
func formatExportFullName(last, first *string) string {
	l, f := "", ""
	if last != nil {
		l = *last
	}
	if first != nil {
		f = *first
	}
	return trimSpaceAndControl(l + " " + f)
}

// formatExportYearMonth は、年月を「2006年1月」の形にする。値が無いときは空の文字列を返す。
func formatExportYearMonth(y *YearMonth) string {
	if y == nil {
		return ""
	}
	return fmt.Sprintf("%d年%d月", y.Year, int(y.Month))
}

// formatExportPeriod は、期間を「開始年月 〜 終了年月」か「開始年月 〜 現在」の形にする。
func formatExportPeriod(p Period) string {
	start := formatExportYearMonth(&p.StartDate)
	if p.Active {
		return start + " 〜 現在"
	}
	return start + " 〜 " + formatExportYearMonth(p.EndDate)
}

func formatExportPeriodEnd(p Period) string {
	if p.Active {
		return "現在"
	}
	return formatExportYearMonth(p.EndDate)
}

var exportProcessLabels = [7]string{"要件定義", "基本設計", "詳細設計", "実装・単体テスト", "結合テスト", "総合テスト", "運用・保守"}

func buildExportProcess(p Process) exportProcess {
	flags := [7]bool{p.Requirements, p.BasicDesign, p.DetailedDesign, p.Implementation, p.IntegrationTest, p.SystemTest, p.Maintenance}
	var labels []string
	for i, on := range flags {
		if on {
			labels = append(labels, exportProcessLabels[i])
		}
	}
	return exportProcess{
		Requirements:    p.Requirements,
		BasicDesign:     p.BasicDesign,
		DetailedDesign:  p.DetailedDesign,
		Implementation:  p.Implementation,
		IntegrationTest: p.IntegrationTest,
		SystemTest:      p.SystemTest,
		Maintenance:     p.Maintenance,
		Label:           strings.Join(labels, "、"),
	}
}

// splitAchievementLines は、成果の文を行に分ける。行の区切りは \r\n と \r と \n である。
// 行ごとに前後の空白を除き、頭の「- 」「* 」「• 」などを「・」に直し、空白だけの行を除く。
func splitAchievementLines(raw string) []string {
	if !notBlank(raw) {
		return nil
	}
	var lines []string
	for _, l := range strings.Split(strings.ReplaceAll(strings.ReplaceAll(raw, "\r\n", "\n"), "\r", "\n"), "\n") {
		l = normalizeBulletPrefix(trimSpaceAndControl(l))
		if notBlank(l) {
			lines = append(lines, l)
		}
	}
	return lines
}

// normalizeBulletPrefix は、頭の「-」「*」「•」のあとに半角の空白か ASCII の制御の字が1つ以上続く行の、
// 記号と空白を「・」に直す。s は、前後の空白を除いた行である。記号のあとに空白の無い行と、記号だけの行は、そのまま返す。
func normalizeBulletPrefix(s string) string {
	r, size := utf8.DecodeRuneInString(s)
	if r != '-' && r != '*' && r != '•' {
		return s
	}
	body := s[size:]
	rest := trimSpaceAndControl(body)
	if len(rest) == len(body) {
		return s
	}
	return "・" + rest
}

// normalizeExportList は、技術スタックの名前の並びから、値の無い名前と空白だけの名前を除き、trimSpaceAndControl で前後を除き、
// 重なりを除く。残らなければ nil を返す。
func normalizeExportList(values []*string) []string {
	var out []string
	seen := map[string]bool{}
	for _, v := range values {
		if v == nil || !notBlank(*v) {
			continue
		}
		s := trimSpaceAndControl(*v)
		if !seen[s] {
			seen[s] = true
			out = append(out, s)
		}
	}
	return out
}

func anyExportList(lists ...[]string) bool {
	for _, l := range lists {
		if len(l) > 0 {
			return true
		}
	}
	return false
}

func buildExportTech(ts TechStack) *exportTech {
	n := normalizeExportList
	t := &exportTech{}
	fe := FrontendStacks[string]{
		Languages: n(ts.Frontend.Languages), Frameworks: n(ts.Frontend.Frameworks), Libraries: n(ts.Frontend.Libraries),
		BuildTools: n(ts.Frontend.BuildTools), PackageManagers: n(ts.Frontend.PackageManagers), Linters: n(ts.Frontend.Linters),
		Formatters: n(ts.Frontend.Formatters), TestingTools: n(ts.Frontend.TestingTools),
	}
	if anyExportList(fe.Languages, fe.Frameworks, fe.Libraries, fe.BuildTools, fe.PackageManagers, fe.Linters, fe.Formatters, fe.TestingTools) {
		t.Frontend = &fe
	}
	be := BackendStacks[string]{
		Languages: n(ts.Backend.Languages), Frameworks: n(ts.Backend.Frameworks), Libraries: n(ts.Backend.Libraries),
		BuildTools: n(ts.Backend.BuildTools), PackageManagers: n(ts.Backend.PackageManagers), Linters: n(ts.Backend.Linters),
		Formatters: n(ts.Backend.Formatters), TestingTools: n(ts.Backend.TestingTools), OrmTools: n(ts.Backend.OrmTools),
		Auth: n(ts.Backend.Auth),
	}
	if anyExportList(be.Languages, be.Frameworks, be.Libraries, be.BuildTools, be.PackageManagers, be.Linters, be.Formatters, be.TestingTools, be.OrmTools, be.Auth) {
		t.Backend = &be
	}
	mo := MobileStacks[string]{
		Languages: n(ts.Mobile.Languages), Frameworks: n(ts.Mobile.Frameworks), DevelopmentTools: n(ts.Mobile.DevelopmentTools),
	}
	if anyExportList(mo.Languages, mo.Frameworks, mo.DevelopmentTools) {
		t.Mobile = &mo
	}
	in := InfrastructureStacks[string]{
		Clouds: n(ts.Infrastructure.Clouds), OperatingSystems: n(ts.Infrastructure.OperatingSystems),
		Containers: n(ts.Infrastructure.Containers), Databases: n(ts.Infrastructure.Databases),
		WebServers: n(ts.Infrastructure.WebServers), CiCdTools: n(ts.Infrastructure.CiCdTools),
		IacTools: n(ts.Infrastructure.IacTools), MonitoringTools: n(ts.Infrastructure.MonitoringTools),
		LoggingTools: n(ts.Infrastructure.LoggingTools), VirtualizationTools: n(ts.Infrastructure.VirtualizationTools),
		NetworkDevices: n(ts.Infrastructure.NetworkDevices),
	}
	if anyExportList(in.Clouds, in.OperatingSystems, in.Containers, in.Databases, in.WebServers, in.CiCdTools, in.IacTools, in.MonitoringTools, in.LoggingTools, in.VirtualizationTools, in.NetworkDevices) {
		t.Infrastructure = &in
	}
	da := DataAIStacks[string]{
		DataPlatforms: n(ts.DataAI.DataPlatforms), BITools: n(ts.DataAI.BITools), EtlTools: n(ts.DataAI.EtlTools),
		MachineLearningTools: n(ts.DataAI.MachineLearningTools), GenerativeAITools: n(ts.DataAI.GenerativeAITools),
	}
	if anyExportList(da.DataPlatforms, da.BITools, da.EtlTools, da.MachineLearningTools, da.GenerativeAITools) {
		t.DataAI = &da
	}
	to := ToolStacks[string]{
		SourceControls: n(ts.Tools.SourceControls), ProjectManagements: n(ts.Tools.ProjectManagements),
		CommunicationTools: n(ts.Tools.CommunicationTools), DocumentationTools: n(ts.Tools.DocumentationTools),
		APIDevelopmentTools: n(ts.Tools.APIDevelopmentTools), DesignTools: n(ts.Tools.DesignTools),
		Editors: n(ts.Tools.Editors), DevelopmentEnvironments: n(ts.Tools.DevelopmentEnvironments),
		TestManagementTools: n(ts.Tools.TestManagementTools), AITools: n(ts.Tools.AITools),
	}
	if anyExportList(to.SourceControls, to.ProjectManagements, to.CommunicationTools, to.DocumentationTools, to.APIDevelopmentTools, to.DesignTools, to.Editors, to.DevelopmentEnvironments, to.TestManagementTools, to.AITools) {
		t.Tools = &to
	}
	if *t == (exportTech{}) {
		return nil
	}
	return t
}

type exportTechInput struct {
	label  string
	values []*string
}

// 名前の無い小分類の行と、行の無い大分類を出さない。
func buildExportTechSections(ts TechStack) []exportTechSection {
	fe, be, mo, in, da, to := ts.Frontend, ts.Backend, ts.Mobile, ts.Infrastructure, ts.DataAI, ts.Tools
	groups := []struct {
		title  string
		inputs []exportTechInput
	}{
		{"フロントエンド", []exportTechInput{
			{"開発言語", fe.Languages},
			{"フレームワーク", fe.Frameworks},
			{"ライブラリ", fe.Libraries},
			{"ビルドツール", fe.BuildTools},
			{"パッケージマネージャー", fe.PackageManagers},
			{"リンター", fe.Linters},
			{"フォーマッター", fe.Formatters},
			{"テストツール", fe.TestingTools},
		}},
		{"バックエンド", []exportTechInput{
			{"開発言語", be.Languages},
			{"フレームワーク", be.Frameworks},
			{"ライブラリ", be.Libraries},
			{"ビルドツール", be.BuildTools},
			{"パッケージマネージャー", be.PackageManagers},
			{"リンター", be.Linters},
			{"フォーマッター", be.Formatters},
			{"テストツール", be.TestingTools},
			{"ORM", be.OrmTools},
			{"認証", be.Auth},
		}},
		{"モバイル", []exportTechInput{
			{"開発言語", mo.Languages},
			{"フレームワーク・ライブラリ", mo.Frameworks},
			{"開発・配布ツール", mo.DevelopmentTools},
		}},
		{"インフラ", []exportTechInput{
			{"クラウド", in.Clouds},
			{"OS", in.OperatingSystems},
			{"仮想化", in.VirtualizationTools},
			{"コンテナ", in.Containers},
			{"データベース", in.Databases},
			{"Webサーバー", in.WebServers},
			{"ネットワーク機器", in.NetworkDevices},
			{"CI/CD", in.CiCdTools},
			{"IaC", in.IacTools},
			{"監視", in.MonitoringTools},
			{"ロギング", in.LoggingTools},
		}},
		{"データ分析・AI", []exportTechInput{
			{"データ基盤", da.DataPlatforms},
			{"BI", da.BITools},
			{"ETL・ワークフロー", da.EtlTools},
			{"機械学習", da.MachineLearningTools},
			{"生成AI開発", da.GenerativeAITools},
		}},
		{"開発支援ツール", []exportTechInput{
			{"ソース管理", to.SourceControls},
			{"プロジェクト管理", to.ProjectManagements},
			{"コミュニケーション", to.CommunicationTools},
			{"ドキュメント", to.DocumentationTools},
			{"API開発", to.APIDevelopmentTools},
			{"テスト管理・自動化", to.TestManagementTools},
			{"デザイン", to.DesignTools},
			{"エディタ", to.Editors},
			{"AIツール", to.AITools},
			{"開発環境", to.DevelopmentEnvironments},
		}},
	}
	var sections []exportTechSection
	for _, g := range groups {
		var lines []exportTechLine
		for _, in := range g.inputs {
			// 整えた並びをつないだ値が空白だけなら、行を出さない。
			// "\u0001" のように、notBlank は通り、trimSpaceAndControl で空になる名前は、整えた並びに "" として残るためである。
			if v := normalizeExportList(in.values); v != nil {
				if joined := strings.Join(v, "、"); notBlank(joined) {
					lines = append(lines, exportTechLine{Label: in.label, Value: joined})
				}
			}
		}
		if lines != nil {
			sections = append(sections, exportTechSection{Title: g.title, Lines: lines})
		}
	}
	return sections
}
