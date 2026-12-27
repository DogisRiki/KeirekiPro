package resume

import (
	"encoding/json"
	"os"
	"slices"
	"strings"
	"testing"
	"time"
)

// frontend のテストも同じファイルと比較するので、選択肢とプレビューと PDF で、職種と工程の一覧が食い違わない。
func TestOccupations_MatchSharedFile(t *testing.T) {
	b, err := os.ReadFile("testdata/export/html/occupations.json")
	if err != nil {
		t.Fatal(err)
	}
	var want struct {
		Processes []struct {
			Code  string `json:"code"`
			Label string `json:"label"`
		} `json:"processes"`
		Occupations []struct {
			Code            Occupation `json:"code"`
			Processes       []string   `json:"processes"`
			FirstSkillLabel string     `json:"firstSkillLabel"`
		} `json:"occupations"`
	}
	if err := json.Unmarshal(b, &want); err != nil {
		t.Fatal(err)
	}
	if len(want.Processes) != 74 || len(want.Occupations) != 18 {
		t.Fatalf("工程 %d 件、職種 %d 件。want 74 件、18 件", len(want.Processes), len(want.Occupations))
	}
	var processes []processDef
	for _, p := range want.Processes {
		processes = append(processes, processDef{p.Code, p.Label})
	}
	if !slices.Equal(processDefs, processes) {
		t.Errorf("工程の一覧が違う\n got: %v\nwant: %v", processDefs, processes)
	}
	if len(occupationProcesses) != len(want.Occupations) {
		t.Errorf("職種の数 = %d。want %d", len(occupationProcesses), len(want.Occupations))
	}
	for _, o := range want.Occupations {
		if got := occupationProcesses[o.Code]; !slices.Equal(got, o.Processes) {
			t.Errorf("%s の工程 = %v。want %v", o.Code, got, o.Processes)
		}
		if got := skillCategoriesOf(o.Code)[0].label; got != o.FirstSkillLabel {
			t.Errorf("%s の先頭のスキルの分類 = %q。want %q", o.Code, got, o.FirstSkillLabel)
		}
	}
}

func TestBuildExportSkills_Occupation(t *testing.T) {
	p := Project{Period: Period{StartDate: YearMonth{2025, time.April}, EndDate: &YearMonth{2026, time.March}}}
	p.TechStack.Frontend.Languages = []*string{ptr("TypeScript")}
	p.TechStack.Infrastructure.Clouds = []*string{ptr("AWS")}
	p.TechStack.Tools.DesignTools = []*string{ptr("Figma")}
	p.TechStack.Tools.Editors = []*string{ptr("Figma"), ptr("VS Code")}
	for _, c := range []struct {
		occupation Occupation
		want       string
	}{
		{"", "言語:TypeScript クラウド・インフラ:AWS 開発ツール・その他:Figma、VS Code"},
		{"backend", "言語:TypeScript クラウド・インフラ:AWS 開発ツール・その他:Figma、VS Code"},
		{"sre", "クラウド・インフラ:AWS 言語:TypeScript 開発ツール・その他:Figma、VS Code"},
		{"webDesigner", "デザインツール:Figma 言語:TypeScript クラウド・インフラ:AWS 開発ツール・その他:VS Code"},
		{"qa", "言語:TypeScript クラウド・インフラ:AWS 開発ツール・その他:Figma、VS Code"},
	} {
		var groups []string
		for _, g := range buildExportSkills([]Project{p}, YearMonth{2026, time.March}, c.occupation) {
			var names []string
			for _, s := range g.Skills {
				names = append(names, s.Name)
			}
			groups = append(groups, g.Label+":"+strings.Join(names, "、"))
		}
		if got := strings.Join(groups, " "); got != c.want {
			t.Errorf("%q のスキル = %s\nwant %s", c.occupation, got, c.want)
		}
	}
}

func TestRenderMarkdown_OccupationAndProjectDetails(t *testing.T) {
	r := Resume{Occupation: "webDesigner", Projects: []Project{{
		CompanyName: "会社", Name: "案件", Overview: "概要", URL: ptr("https://example.com/?a=1&b=2"), TeamComp: "3名", Scale: ptr("30ページ"), Role: "制作",
		Process: Process{Requirements: true}, AdditionalProcesses: []string{"design", "coding"},
	}}}
	b, err := renderMarkdown(buildExportModel(r))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{
		"**プロジェクト概要：**\n概要\n\n\n**URL：**\nhttps://example.com/?a=1&amp;b=2\n\n\n**チーム構成：**\n3名\n\n\n**規模：**\n30ページ\n\n\n**役割：**\n制作\n",
		"| 企画 | 要件定義 | 画面構成 | デザイン | コーディング | 更新・運用 | 効果検証・改善 |\n",
		"|  | ○ |  | ○ | ○ |  |  |\n",
	} {
		if !strings.Contains(string(b), want) {
			t.Errorf("Markdown に %q が無い:\n%s", want, b)
		}
	}
}
