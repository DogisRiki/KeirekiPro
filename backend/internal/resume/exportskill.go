package resume

import (
	"cmp"
	"fmt"
	"math"
	"slices"
)

type exportSkillGroup struct {
	Label  string
	Skills []exportSkill
}

// Experience は「2年9か月」の形で、経験が1か月に満たないときは空の文字列にする。
type exportSkill struct {
	Name       string
	Experience string
}

// monthRange は、西暦0年1月から数えた月の番号の範囲である。両端の月を含む。
type monthRange struct {
	first, last int
}

func monthNumber(ym YearMonth) int {
	return ym.Year*12 + int(ym.Month) - 1
}

type exportSkillCategory struct {
	label string
	lists func(t TechStack) [][]*string
}

var (
	infrastructureSkills = exportSkillCategory{"クラウド・インフラ", func(t TechStack) [][]*string {
		i := t.Infrastructure
		return [][]*string{
			i.Clouds, i.OperatingSystems, i.VirtualizationTools, i.Containers, i.WebServers, i.NetworkDevices,
			i.CiCdTools, i.IacTools, i.MonitoringTools, i.LoggingTools, i.SecurityTools,
		}
	}}
	testToolSkills = exportSkillCategory{"テストツール", func(t TechStack) [][]*string {
		return [][]*string{t.Frontend.TestingTools, t.Backend.TestingTools, t.Tools.TestManagementTools}
	}}
	dataAISkills = exportSkillCategory{"データ分析・AI", func(t TechStack) [][]*string {
		d := t.DataAI
		return [][]*string{d.DataPlatforms, d.BITools, d.EtlTools, d.MachineLearningTools, d.GenerativeAITools}
	}}
	managementToolSkills = exportSkillCategory{"管理・ドキュメントツール", func(t TechStack) [][]*string {
		return [][]*string{t.Tools.ProjectManagements, t.Tools.DocumentationTools, t.Tools.CommunicationTools}
	}}
	designToolSkills = exportSkillCategory{"デザインツール", func(t TechStack) [][]*string {
		return [][]*string{t.Tools.DesignTools}
	}}
)

func skillCategoriesOf(o Occupation) []exportSkillCategory {
	var first exportSkillCategory
	switch o {
	case "infrastructure", "sre", "security", "inHouse", "support":
		first = infrastructureSkills
	case "qa":
		first = testToolSkills
	case "dataEngineer", "dataScientist":
		first = dataAISkills
	case "projectManager", "productManager", "itConsultant":
		first = managementToolSkills
	case "webDesigner", "uiDesigner":
		first = designToolSkills
	default:
		return exportSkillCategories
	}
	rest := slices.DeleteFunc(slices.Clone(exportSkillCategories), func(c exportSkillCategory) bool { return c.label == first.label })
	return append([]exportSkillCategory{first}, rest...)
}

var exportSkillCategories = []exportSkillCategory{
	{"言語", func(t TechStack) [][]*string {
		return [][]*string{
			t.Frontend.Languages, t.Backend.Languages, t.Mobile.Languages, t.Embedded.Languages,
			t.Infrastructure.Languages, t.DataAI.Languages,
		}
	}},
	{"フレームワーク・ライブラリ", func(t TechStack) [][]*string {
		return [][]*string{
			t.Frontend.Frameworks, t.Frontend.Libraries, t.Backend.Frameworks, t.Backend.Libraries, t.Backend.OrmTools,
			t.Mobile.Frameworks, t.DataAI.MachineLearningTools, t.DataAI.GenerativeAITools,
		}
	}},
	{"データベース", func(t TechStack) [][]*string {
		return [][]*string{t.Infrastructure.Databases, t.DataAI.DataPlatforms}
	}},
	infrastructureSkills,
	{"開発ツール・その他", func(t TechStack) [][]*string {
		f, b, o := t.Frontend, t.Backend, t.Tools
		return [][]*string{
			b.Auth, f.TestingTools, b.TestingTools, f.BuildTools, b.BuildTools, f.PackageManagers, b.PackageManagers,
			f.Linters, b.Linters, f.Formatters, b.Formatters,
			o.SourceControls, o.ProjectManagements, o.CommunicationTools, o.DocumentationTools, o.APIDevelopmentTools,
			o.TestManagementTools, o.DesignTools, o.Editors, o.AITools, o.BusinessSystems,
			o.DevelopmentEnvironments, t.Mobile.DevelopmentTools, t.Embedded.OperatingSystems, t.Embedded.DevelopmentTools,
			t.DataAI.BITools, t.DataAI.EtlTools,
		}
	}},
}

// buildExportSkills は、プロジェクトの技術スタックと期間から、分類ごとのスキルの一覧を作る。継続中のプロジェクトは、asOf の月まで数える。
// 同じ名前が2つ以上の分類にあれば、先の分類にだけ出し、すべての分類の期間を合わせて数える。
// 分類の中は経験の長い順に並べ、同じ長さのときは、プロジェクトの並びで先に出た順にする。技術の無い分類は出さない。
func buildExportSkills(projects []Project, asOf YearMonth, o Occupation) []exportSkillGroup {
	categories := skillCategoriesOf(o)
	ranges := map[string][]monthRange{}
	namesByCategory := make([][]string, len(categories))
	for i, category := range categories {
		for _, p := range projects {
			end := asOf
			if p.Period.EndDate != nil {
				end = *p.Period.EndDate
			}
			r := monthRange{first: monthNumber(p.Period.StartDate), last: monthNumber(end)}
			for _, list := range category.lists(p.TechStack) {
				for _, name := range normalizeExportList(list) {
					if !notBlank(name) {
						continue
					}
					if _, ok := ranges[name]; !ok {
						namesByCategory[i] = append(namesByCategory[i], name)
					}
					ranges[name] = append(ranges[name], r)
				}
			}
		}
	}

	var groups []exportSkillGroup
	for i, category := range categories {
		names := namesByCategory[i]
		if len(names) == 0 {
			continue
		}
		months := make(map[string]int, len(names))
		for _, name := range names {
			months[name] = countMonths(ranges[name])
		}
		slices.SortStableFunc(names, func(a, b string) int { return cmp.Compare(months[b], months[a]) })
		group := exportSkillGroup{Label: category.label}
		for _, name := range names {
			group.Skills = append(group.Skills, exportSkill{Name: name, Experience: formatExperience(months[name])})
		}
		groups = append(groups, group)
	}
	return groups
}

// countMonths は、範囲に入る月の数を返す。2つ以上の範囲に入る月も1回だけ数える。
// 継続中のプロジェクトの始まりが経歴書の日付より後のときは、終わりが始まりより前の範囲になる。その範囲は数えない。
func countMonths(ranges []monthRange) int {
	sorted := slices.SortedFunc(slices.Values(ranges), func(a, b monthRange) int { return cmp.Compare(a.first, b.first) })
	total := 0
	next := math.MinInt // まだ数えていない最初の月
	for _, r := range sorted {
		if first := max(r.first, next); r.last >= first {
			total += r.last - first + 1
			next = r.last + 1
		}
	}
	return total
}

func formatExperience(months int) string {
	s := ""
	if years := months / 12; years > 0 {
		s = fmt.Sprintf("%d年", years)
	}
	if rest := months % 12; rest > 0 {
		s += fmt.Sprintf("%dか月", rest)
	}
	return s
}
