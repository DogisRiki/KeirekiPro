package resume

import (
	"reflect"
	"testing"
	"time"
)

func goProject(startYear int, startMonth time.Month, endYear int, endMonth time.Month) Project {
	return Project{
		Period:    Period{StartDate: YearMonth{startYear, startMonth}, EndDate: &YearMonth{endYear, endMonth}},
		TechStack: TechStack{Backend: BackendStacks[*string]{Languages: []*string{ptr("Go")}}},
	}
}

func TestBuildExportSkills_Experience(t *testing.T) {
	ongoing := goProject(2026, time.January, 2026, time.January)
	ongoing.Period.EndDate, ongoing.Period.Active = nil, true
	cases := []struct {
		name     string
		projects []Project
		want     string
	}{
		{"始まりと終わりが同じ月", []Project{goProject(2024, time.April, 2024, time.April)}, "1か月"},
		{"11か月", []Project{goProject(2024, time.January, 2024, time.November)}, "11か月"},
		{"ちょうど1年は、月を書かない", []Project{goProject(2024, time.April, 2025, time.March)}, "1年"},
		{"13か月", []Project{goProject(2024, time.April, 2025, time.April)}, "1年1か月"},
		{"重なる月は1回だけ数える", []Project{goProject(2024, time.July, 2024, time.December), goProject(2024, time.April, 2024, time.September)}, "9か月"},
		{"ほかの期間に含まれる期間", []Project{goProject(2024, time.January, 2024, time.December), goProject(2024, time.March, 2024, time.April), goProject(2024, time.November, 2025, time.January)}, "1年1か月"},
		{"間の空いた期間は、間を数えない", []Project{goProject(2020, time.January, 2020, time.March), goProject(2024, time.January, 2024, time.February)}, "5か月"},
		{"継続中は、経歴書の日付の月まで数える", []Project{ongoing}, "3か月"},
		{"経歴書の日付より後に始まる継続中の期間は数えない", []Project{func() Project {
			p := ongoing
			p.Period.StartDate = YearMonth{2026, time.April}
			return p
		}()}, ""},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			got := buildExportSkills(c.projects, YearMonth{2026, time.March}, "")
			want := []exportSkillGroup{{Label: "言語", Skills: []exportSkill{{Name: "Go", Experience: c.want}}}}
			if !reflect.DeepEqual(got, want) {
				t.Errorf("スキル %+v。期待は %+v", got, want)
			}
		})
	}
}

func TestBuildExportSkills_Order(t *testing.T) {
	short, long := goProject(2025, time.January, 2025, time.January), goProject(2020, time.January, 2020, time.December)
	short.TechStack = TechStack{
		Frontend: FrontendStacks[*string]{Languages: []*string{ptr("TypeScript"), ptr("JavaScript"), nil, ptr(" "), ptr("\u0001")}},
		// Docker はコンテナの欄にもあるので、先の分類にだけ出し、期間を合わせる。
		Tools: ToolStacks[*string]{DevelopmentEnvironments: []*string{ptr("Docker"), ptr("VS Code")}},
	}
	long.TechStack = TechStack{
		Backend:        BackendStacks[*string]{Languages: []*string{ptr(" Go "), ptr("Go")}},
		Infrastructure: InfrastructureStacks[*string]{Containers: []*string{ptr("Docker")}},
	}
	want := []exportSkillGroup{
		{Label: "言語", Skills: []exportSkill{{"Go", "1年"}, {"TypeScript", "1か月"}, {"JavaScript", "1か月"}}},
		{Label: "クラウド・インフラ", Skills: []exportSkill{{"Docker", "1年1か月"}}},
		{Label: "開発ツール・その他", Skills: []exportSkill{{"VS Code", "1か月"}}},
	}
	if got := buildExportSkills([]Project{short, long}, YearMonth{2026, time.March}, ""); !reflect.DeepEqual(got, want) {
		t.Errorf("スキル %+v。期待は %+v", got, want)
	}
	if got := buildExportSkills([]Project{{}}, YearMonth{2026, time.March}, ""); got != nil {
		t.Errorf("技術の無いプロジェクトのスキル %+v。期待は無いこと", got)
	}
}

func TestBuildExportSkills_CategoryLabels(t *testing.T) {
	p := goProject(2024, time.January, 2024, time.January)
	p.TechStack = TechStack{
		Mobile: MobileStacks[*string]{
			Languages: []*string{ptr("Dart")}, Frameworks: []*string{ptr("Flutter")}, DevelopmentTools: []*string{ptr("Xcode")},
		},
		Embedded: EmbeddedStacks[*string]{
			Languages: []*string{ptr("C")}, OperatingSystems: []*string{ptr("FreeRTOS")}, DevelopmentTools: []*string{ptr("STM32")},
		},
		Infrastructure: InfrastructureStacks[*string]{
			Languages: []*string{ptr("PowerShell")}, SecurityTools: []*string{ptr("Burp Suite")},
			VirtualizationTools: []*string{ptr("VMware vSphere")}, NetworkDevices: []*string{ptr("FortiGate")},
		},
		DataAI: DataAIStacks[*string]{
			Languages:     []*string{ptr("SQL")},
			DataPlatforms: []*string{ptr("BigQuery")}, BITools: []*string{ptr("Tableau")}, EtlTools: []*string{ptr("dbt")},
			MachineLearningTools: []*string{ptr("PyTorch")}, GenerativeAITools: []*string{ptr("LangChain")},
		},
		Tools: ToolStacks[*string]{TestManagementTools: []*string{ptr("TestRail")}, AITools: []*string{ptr("Claude Code")}, BusinessSystems: []*string{ptr("kintone")}},
	}
	want := map[string][]string{
		"言語": {"Dart", "C", "PowerShell", "SQL"},
		"フレームワーク・ライブラリ": {"Flutter", "PyTorch", "LangChain"},
		"データベース":        {"BigQuery"},
		"クラウド・インフラ":     {"VMware vSphere", "FortiGate", "Burp Suite"},
		"開発ツール・その他":     {"TestRail", "Claude Code", "kintone", "Xcode", "FreeRTOS", "STM32", "Tableau", "dbt"},
	}
	got := map[string][]string{}
	for _, g := range buildExportSkills([]Project{p}, YearMonth{2026, time.March}, "") {
		for _, s := range g.Skills {
			got[g.Label] = append(got[g.Label], s.Name)
		}
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("見出しごとの技術 %v。期待は %v", got, want)
	}
}

// 技術スタックの小分類を足したときに、exportSkillCategories への足し忘れを見つける。
func TestBuildExportSkills_AllLists(t *testing.T) {
	var ts TechStack
	total := 0
	for _, c := range techStackColumns {
		name := string(rune('A' + total))
		*c.field(&ts) = []*string{&name}
		total++
	}
	p := goProject(2024, time.January, 2024, time.January)
	p.TechStack = ts
	got := 0
	for _, g := range buildExportSkills([]Project{p}, YearMonth{2026, time.March}, "") {
		got += len(g.Skills)
	}
	if got != total || total != 54 {
		t.Errorf("一覧に出た技術の数 = %d、小分類の数 = %d。期待はどちらも 54", got, total)
	}
}
