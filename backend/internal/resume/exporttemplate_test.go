package resume

import (
	"errors"
	"fmt"
	"os"
	"slices"
	"strings"
	"testing"
	"text/template"
)

// TestRenderMarkdown_Escapes は、Markdown に出すすべての値で、利用者が書いた < > & " ' を、
// &lt; &gt; &amp; &quot; &#39; に書き換えることを確かめる。
func TestRenderMarkdown_Escapes(t *testing.T) {
	const raw = `<a&b>"c'`
	const escaped = `&lt;a&amp;b&gt;&quot;c&#39;`
	v := func(s string) string { return raw + s }
	tech := []string{v("1"), v("2")}
	m := exportModel{
		Title: v("title"), AsOfDateLabel: v("date"), FullName: v("name"), Summary: v("summary"),
		Skills:  []exportSkillGroup{{Label: "言語", Skills: []exportSkill{{Name: v("skill")}}}},
		Careers: []exportCareer{{PeriodLabel: v("period"), CompanyName: v("company")}},
		CompanySections: []exportCompanySection{{
			CompanyLabel: v("label"),
			Projects: []exportProject{{
				ProjectLabel: v("project"), Overview: v("overview"), URL: v("purl"), TeamComp: v("team"), Scale: v("scale"), Role: v("role"),
				Achievements: []string{v("a1"), v("a2")},
				Tech: &exportTech{
					Frontend:       &FrontendStacks[string]{Languages: tech},
					Backend:        &BackendStacks[string]{Auth: tech},
					Infrastructure: &InfrastructureStacks[string]{LoggingTools: tech},
					Tools:          &ToolStacks[string]{APIDevelopmentTools: tech},
				},
			}},
		}},
		Certifications: []exportCertification{{AcquiredAtLabel: v("acquired"), Name: v("cert")}},
		Portfolios:     []exportPortfolio{{Name: v("pname"), URL: v("url"), TechStack: ptr(v("ptech")), Overview: v("poverview")}},
		SnsPlatforms:   []exportSnsPlatform{{Name: v("sns"), URL: v("snsurl")}},
		SelfPromotions: []exportSelfPromotion{{Title: v("stitle"), Content: v("scontent")}},
	}
	b, err := renderMarkdown(m)
	if err != nil {
		t.Fatalf("Markdown を作れなかった: %v", err)
	}
	out := string(b)
	if strings.ContainsAny(out, `<>"'`) {
		t.Errorf("書き換えていない字が残った:\n%s", out)
	}
	// 値の数は、ひな形に出す文字列の欄が26、技術スタックの名前が4つの小分類で8である。
	if got := strings.Count(out, escaped); got != 34 {
		t.Errorf("書き換えた値の数が %d。期待は 34:\n%s", got, out)
	}
	for _, want := range []string{
		"**氏名：" + escaped + "name**",
		"- 開発言語：" + escaped + "1, " + escaped + "2\n",
		"技術スタック：" + escaped + "ptech\n",
		"- " + escaped + "sns: " + escaped + "snsurl\n",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("Markdown に %q が無い:\n%s", want, out)
		}
	}
}

// 項目が最も少ない経歴書 601 は、正解のファイルと1バイトも違わないことを確かめる。項目が2つ以上の繰り返しは、
// 2回目からの繰り返しの先頭の改行を出さないことを確かめる。
func TestRenderMarkdown_Layout(t *testing.T) {
	t.Run("経歴書601", func(t *testing.T) {
		want, err := os.ReadFile("testdata/export/markdown/601.md")
		if err != nil {
			t.Fatal(err)
		}
		m := exportModel{
			Title: "職務経歴書", AsOfDateLabel: "2026年2月6日現在", FullName: "田中 次郎", Summary: "社内のシステムの画面を作っています。",
			Careers: []exportCareer{{PeriodLabel: "2020年4月 〜 現在", CompanyName: "株式会社すくない"}},
			CompanySections: []exportCompanySection{{
				CompanyLabel: "株式会社すくない", CompanyPeriodLabel: "2020年4月 〜 現在",
				Projects: []exportProject{{
					ProjectLabel: "社内の申請の画面の開発（2020年4月 〜 現在）",
					Overview:     "社内の申請を受け付ける画面を作った。", TeamComp: "全体3名", Role: "画面の実装を受け持った。",
					Achievements: []string{"申請の処理の時間を半分にした。"},
					Process:      buildExportProcess(Project{}, ""),
				}},
			}},
			SelfPromotions: []exportSelfPromotion{{Title: "A 手を抜かない", Content: "小さな作業でも、確かめてから終えます。"}},
		}
		got, err := renderMarkdown(m)
		if err != nil {
			t.Fatalf("Markdown を作れなかった: %v", err)
		}
		if string(got) != string(want) {
			t.Errorf("Markdown が正解のファイルと違う。got:\n%q\nwant:\n%q", got, want)
		}
	})

	t.Run("2回目からの繰り返し", func(t *testing.T) {
		project := func(name string) exportProject {
			return exportProject{ProjectLabel: name, Achievements: []string{"a1", "a2"}, Process: buildExportProcess(Project{}, "")}
		}
		m := exportModel{
			CompanySections: []exportCompanySection{
				{CompanyLabel: "C1", Projects: []exportProject{project("P1"), project("P2")}},
				{CompanyLabel: "C2", Projects: []exportProject{project("P3")}},
			},
			Portfolios: []exportPortfolio{
				{Name: "A", Overview: "o", URL: "u", TechStack: ptr("Go")},
				{Name: "B", Overview: "p", URL: "v", TechStack: ptr(" 　")},
				{Name: "C", Overview: "q", URL: "w"},
			},
			SelfPromotions: []exportSelfPromotion{{Title: "T1", Content: "x"}, {Title: "T2", Content: "y"}},
		}
		b, err := renderMarkdown(m)
		if err != nil {
			t.Fatalf("Markdown を作れなかった: %v", err)
		}
		const want = "\n# \n\n****\n\n**氏名：**\n\n---\n\n\n\n\n\n## 職歴\n\n| 期間 | 会社名 |\n|------|--------|\n\n\n---\n\n## 職務内容\n\n\n### C1\n\n\n\n#### P1\n\n\n**プロジェクト概要：**\n\n\n\n**チーム構成：**\n\n\n\n**役割：**\n\n\n\n\n**主な成果：**\n\na1\na2\n\n\n\n\n**作業工程：**\n\n| 要件定義 | 基本設計 | 詳細設計 | 実装・単体テスト | 結合テスト | 総合テスト | 運用・保守 |\n|:--------:|:--------:|:--------:|:----------------:|:----------:|:----------:|:----------:|\n|  |  |  |  |  |  |  |\n\n\n\n#### P2\n\n\n**プロジェクト概要：**\n\n\n\n**チーム構成：**\n\n\n\n**役割：**\n\n\n\n\n**主な成果：**\n\na1\na2\n\n\n\n\n**作業工程：**\n\n| 要件定義 | 基本設計 | 詳細設計 | 実装・単体テスト | 結合テスト | 総合テスト | 運用・保守 |\n|:--------:|:--------:|:--------:|:----------------:|:----------:|:----------:|:----------:|\n|  |  |  |  |  |  |  |\n\n\n\n\n### C2\n\n\n\n#### P3\n\n\n**プロジェクト概要：**\n\n\n\n**チーム構成：**\n\n\n\n**役割：**\n\n\n\n\n**主な成果：**\n\na1\na2\n\n\n\n\n**作業工程：**\n\n| 要件定義 | 基本設計 | 詳細設計 | 実装・単体テスト | 結合テスト | 総合テスト | 運用・保守 |\n|:--------:|:--------:|:--------:|:----------------:|:----------:|:----------:|:----------:|\n|  |  |  |  |  |  |  |\n\n\n\n\n\n\n---\n\n\n\n\n## 個人開発・成果物\n\n\n**A**\no\nURL: u\n技術スタック：Go\n\n\n\n**B**\np\nURL: v\n\n\n\n**C**\nq\nURL: w\n\n\n\n\n\n---\n\n\n\n\n\n## 自己PR\n\n\n**T1**\nx\n\n\n**T2**\ny\n\n\n\n\n"
		if string(b) != want {
			t.Errorf("Markdown が正解と違う。got:\n%q\nwant:\n%q", b, want)
		}
	})
}

// Markdown のひな形は、PDF と別に小分類の名前と並びを書いているので、小分類を追加したときの追加漏れを検出する。
func TestRenderMarkdown_TechSectionsMatchPDF(t *testing.T) {
	var ts TechStack
	for i, c := range techStackColumns {
		*c.field(&ts) = []*string{ptr(fmt.Sprintf("技術%d", i))}
	}
	p := buildExportProject(Project{TechStack: ts}, "")
	b, err := renderMarkdown(exportModel{CompanySections: []exportCompanySection{{Projects: []exportProject{p}}}})
	if err != nil {
		t.Fatalf("Markdown を作成できなかった: %v", err)
	}

	var want []string
	for _, section := range p.TechSections {
		want = append(want, "- "+section.Title)
		for _, line := range section.Lines {
			want = append(want, "  - "+line.Label+"："+line.Value)
		}
	}
	var got []string
	for line := range strings.Lines(string(b)) {
		if line = strings.TrimRight(line, "\n"); strings.HasPrefix(strings.TrimLeft(line, " "), "- ") {
			got = append(got, line)
		}
	}
	if !slices.Equal(got, want) {
		t.Errorf("Markdown の技術スタックの行が PDF と違う。got:\n%s\nwant:\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

// あとから追加した小分類は、値が無いときに空白だけの行も出力しない。追加する前に保存した経歴書の Markdown を変えないためである。
func TestRenderMarkdown_AddedListsLeaveNoBlankLines(t *testing.T) {
	name := []*string{ptr("技術")}
	p := buildExportProject(Project{TechStack: TechStack{
		Mobile:         MobileStacks[*string]{Languages: name},
		Infrastructure: InfrastructureStacks[*string]{Clouds: name, LoggingTools: name},
		DataAI:         DataAIStacks[*string]{DataPlatforms: name},
		Tools:          ToolStacks[*string]{AITools: name, DevelopmentEnvironments: name},
	}}, "")
	b, err := renderMarkdown(exportModel{CompanySections: []exportCompanySection{{Projects: []exportProject{p}}}})
	if err != nil {
		t.Fatalf("Markdown を作成できなかった: %v", err)
	}
	blank := func(n int) string { return strings.Repeat("  \n", n) }
	want := "- モバイル\n" + blank(1) + "  - 開発言語：技術\n" + blank(3) + "\n\n\n" +
		"- インフラ\n" + blank(1) + "  - クラウド：技術\n" + blank(9) + "  - ロギング：技術\n" + blank(1) + "\n\n\n" +
		"- データ分析・AI\n" + blank(1) + "  - データ基盤：技術\n" + blank(5) + "\n\n\n" +
		"- 開発支援ツール\n" + blank(7) + "  - AIツール：技術\n" + blank(2) + "  - 開発環境：技術\n" + blank(1)
	if !strings.Contains(string(b), want) {
		t.Errorf("Markdown の技術スタックが正解と違う。got:\n%q\nwant:\n%q", b, want)
	}
}

// TestExecuteExportTemplate_Error は、ひな形に値を入れられないとき、誤りを返すことを確かめる。
func TestExecuteExportTemplate_Error(t *testing.T) {
	tmpl := template.Must(template.New("broken").Parse("{{.Missing}}"))
	b, err := executeExportTemplate(tmpl, exportModel{})
	var execErr template.ExecError
	if b != nil || !errors.As(err, &execErr) {
		t.Errorf("答え %q、誤り %v。期待は答えが無く、ひな形の誤りであること", b, err)
	}
}

// normalizeCSSSpace は、HTML の空白と改行の続きを1つの空白にする。CSS の規則を、字下げによらずに比べるためである。
func normalizeCSSSpace(s string) string {
	return strings.Join(strings.Fields(s), " ")
}

// cssRuleBody は、空白を1つにした HTML から、選び方が selector の CSS の規則の中身を返す。規則が無ければテストを止める。
func cssRuleBody(t *testing.T, html, selector string) string {
	t.Helper()
	start := strings.Index(html, "} "+selector+" { ")
	if start < 0 {
		t.Fatalf("CSS に %q の規則が無い:\n%s", selector, html)
	}
	body := html[start+len("} "+selector+" { "):]
	return body[:strings.Index(body, "}")]
}

// TestRenderPDFHTML_SettingsAndCSS は、利用者が選んだフォントと4つの文字の大きさと表の見出しの色が HTML の CSS に入ることと、
// Chromium で PDF にしたときの見た目を整える7つの CSS が HTML に入ることを確かめる。
func TestRenderPDFHTML_SettingsAndCSS(t *testing.T) {
	s := pdfSettings{
		FontFamily: "Noto Serif JP", TitleFontSize: 17.5, DateFontSize: 9, FullNameFontSize: 12.5,
		SectionHeadingFontSize: 72, TableHeaderColor: "#a1b2c3",
	}
	out, err := renderPDFHTML(exportModel{}, s)
	if err != nil {
		t.Fatalf("HTML を作れなかった: %v", err)
	}
	html := normalizeCSSSpace(out)

	t.Run("設定の値", func(t *testing.T) {
		for _, c := range []struct{ selector, decl string }{
			{"body", `font-family: "Noto Serif JP", sans-serif;`},
			{".document-title", "font-size: 17.5px;"},
			{".header-meta", "font-size: 9px;"},
			{".header-name-label", "font-size: 12.5px;"},
			{".section-title", "font-size: 72px;"},
			{".work-table th", "background-color: #a1b2c3;"},
			{".sub-table th", "background-color: #a1b2c3;"},
		} {
			if body := cssRuleBody(t, html, c.selector); !strings.Contains(body, c.decl) {
				t.Errorf("%s の規則に %q が無い: %q", c.selector, c.decl, body)
			}
		}
	})

	t.Run("最後の自己PRの枠の下の余白", func(t *testing.T) {
		if body := cssRuleBody(t, html, ".pr-section"); !strings.Contains(body, "padding: 4px 5px;") {
			t.Errorf(".pr-section の規則に余白が無い: %q", body)
		}
		if strings.Contains(html, "padding-bottom: 0;") {
			t.Error("最後の枠の下の余白を消す規則がある")
		}
	})

	t.Run("既定のフォント", func(t *testing.T) {
		s := defaultPDFSettings()
		out, err := renderPDFHTML(exportModel{}, s)
		if err != nil {
			t.Fatalf("HTML を作れなかった: %v", err)
		}
		const want = `font-family: "Noto Sans JP", sans-serif;`
		if body := cssRuleBody(t, normalizeCSSSpace(out), "body"); !strings.Contains(body, want) {
			t.Errorf("body の規則に %q が無い: %q", want, body)
		}
	})

	t.Run("決まった2つのほかのフォント", func(t *testing.T) {
		s := s
		s.FontFamily = `Noto Sans JP"; } body { color: red`
		out, err := renderPDFHTML(exportModel{}, s)
		if out != "" || !errors.Is(err, errPDFFontFamilyUnknown) {
			t.Errorf("答え %q、誤り %v。期待は答えが無く、errPDFFontFamilyUnknown であること", out, err)
		}
	})

	t.Run("決まった見た目にするための CSS", func(t *testing.T) {
		fontFace := func(family string, weight int, style, ps, ascent, descent string) string {
			return fmt.Sprintf(`@font-face { font-family: "%s"; font-weight: %d; src: local("%s %s"), local("%s"); `+
				`ascent-override: %s; descent-override: %s; }`, family, weight, family, style, ps, ascent, descent)
		}
		for _, want := range []string{
			// 2頁目から先は、上の余白に 5.9pt を足し、中身の位置を下げる。
			"@page { size: A4; margin: calc(9mm + 5.9pt) 11mm 13mm 11mm; @bottom-center { " +
				`content: counter(page) " / " counter(pages); font-family: "Noto Serif JP", sans-serif; font-size: 9px; color: #000; } } ` +
				"@page :first { margin-top: 9mm; }",
			// 改頁した先で、職務内容の表の見出しを繰り返さない。
			".work-table thead { display: table-row-group; }",
			".period-col { width: 87px; } .content-col { width: 400.33px; } .tech-col { width: auto; }",
			// 行の中で字を置く高さを、フォントごとの ascent-override と descent-override で決める。
			fontFace("Noto Sans JP", 400, "Regular", "NotoSansJP-Regular", "112.1%", "32.7%"),
			fontFace("Noto Sans JP", 700, "Bold", "NotoSansJP-Bold", "112.1%", "32.7%"),
			fontFace("Noto Serif JP", 400, "Regular", "NotoSerifJP-Regular", "111.2%", "32.5%"),
			fontFace("Noto Serif JP", 700, "Bold", "NotoSerifJP-Bold", "111.2%", "32.5%"),
		} {
			if !strings.Contains(html, want) {
				t.Errorf("CSS に %q が無い:\n%s", want, html)
			}
		}
		for _, c := range []struct{ selector, decl string }{
			{".sns-item", "padding-top: 5.9pt;"},
			{"body", "font-variant-ligatures: none;"},
			// 職歴の表の期間の列の幅を、185px に右の余白を足した幅にする。
			{".career-list .career-period", "box-sizing: content-box;"},
		} {
			if body := cssRuleBody(t, html, c.selector); !strings.Contains(body, c.decl) {
				t.Errorf("%s の規則に %q が無い: %q", c.selector, c.decl, body)
			}
		}
	})
}

// 改行を書き換えずに残すことも確かめる。改行は、CSS の white-space: pre-line で出る。
func TestRenderPDFHTML_EscapesUserText(t *testing.T) {
	const raw = `<a&b>"c'`
	const escaped = `&lt;a&amp;b&gt;&#34;c&#39;`
	v := func(s string) string { return raw + s }
	m := exportModel{
		Title: v("title"), AsOfDateLabel: v("date"), FullName: v("name"), Summary: v("summary"),
		Skills:  []exportSkillGroup{{Label: "言語", Skills: []exportSkill{{Name: v("skill")}}}},
		Careers: []exportCareer{{PeriodLabel: v("period"), CompanyName: v("company")}},
		CompanySections: []exportCompanySection{{
			CompanyLabel: v("label"), CompanyPeriodLabel: v("cperiod"),
			Projects: []exportProject{{
				PeriodStartLabel: v("start"), PeriodEndLabel: v("end"), ProjectLabel: v("project"), ProjectName: v("pname"),
				Overview: v("overview") + "\n2行目", URL: v("purl"), TeamComp: v("team"), Scale: v("scale"), Role: v("role"),
				Achievements: []string{v("a1"), v("a2")},
				Process:      exportProcess{Label: v("process")},
				TechSections: []exportTechSection{{Title: v("ttitle"), Lines: []exportTechLine{{Label: v("tlabel"), Value: v("tvalue")}}}},
			}},
		}},
		Certifications: []exportCertification{{AcquiredAtLabel: v("acquired"), Name: v("cert")}},
		Portfolios:     []exportPortfolio{{Name: v("portfolio"), URL: v("url"), TechStack: ptr(v("ptech")), Overview: v("poverview")}},
		SnsPlatforms:   []exportSnsPlatform{{Name: v("sns"), URL: v("snsurl")}},
		SelfPromotions: []exportSelfPromotion{{Title: v("stitle"), Content: v("scontent") + "\n2行目"}},
	}
	out, err := renderPDFHTML(m, defaultPDFSettings())
	if err != nil {
		t.Fatalf("HTML を作れなかった: %v", err)
	}
	if strings.Contains(out, "<a&b>") {
		t.Errorf("書き換えていない字が残った:\n%s", out)
	}
	// 値の数は、出力のモデルの PDF に出す文字列の欄が33で、経歴書の名前を title と見出しの2か所に出すので34である。
	if got := strings.Count(out, escaped); got != 34 {
		t.Errorf("書き換えた値の数が %d。期待は 34:\n%s", got, out)
	}
	for _, want := range []string{
		"<title>" + escaped + "title</title>",
		`<p class="field-text">` + escaped + "overview\n2行目</p>",
		"<p>" + escaped + "scontent\n2行目</p>",
		"技術スタック：<span>" + escaped + "ptech</span>",
		"<span>" + escaped + "tlabel</span>：<span>" + escaped + "tvalue</span>",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("HTML に %q が無い:\n%s", want, out)
		}
	}
	html := normalizeCSSSpace(out)
	for _, selector := range []string{".field-text", ".portfolio-box p, .pr-section p"} {
		if body := cssRuleBody(t, html, selector); !strings.Contains(body, "white-space: pre-line;") {
			t.Errorf("%s の規則に white-space: pre-line が無い: %q", selector, body)
		}
	}
}

func layoutModel() exportModel {
	project := func(name string) exportProject {
		return exportProject{
			PeriodStartLabel: "2024年4月", PeriodEndLabel: "現在", ProjectName: name,
			Overview: "概要の文", TeamComp: "5名", Role: "役割の文", Achievements: []string{"成果1", "成果2"},
			Process: exportProcess{Label: "基本設計、詳細設計"},
			TechSections: []exportTechSection{
				{Title: "バックエンド", Lines: []exportTechLine{{Label: "開発言語", Value: "Go"}, {Label: "認証", Value: "OAuth 2.0"}}},
				{Title: "インフラ", Lines: []exportTechLine{{Label: "クラウド", Value: "AWS"}}},
			},
		}
	}
	return exportModel{
		Summary: "要約の文\n2行目",
		Skills: []exportSkillGroup{
			{Label: "言語", Skills: []exportSkill{{Name: "Go", Experience: "2年9か月"}, {Name: "Rust"}}},
			{Label: "データベース", Skills: []exportSkill{{Name: "PostgreSQL", Experience: "5か月"}}},
		},
		Careers: []exportCareer{{PeriodLabel: "2024年4月 〜 現在", CompanyName: "A社"}},
		CompanySections: []exportCompanySection{
			{CompanyLabel: "A社", Projects: []exportProject{project("案件1")}},
			{CompanyLabel: "B社", Projects: []exportProject{project("案件2")}},
		},
	}
}

func renderLayout(t *testing.T, layout string, companyPageBreak bool) string {
	t.Helper()
	s := defaultPDFSettings()
	s.Layout, s.CompanyPageBreak = layout, companyPageBreak
	out, err := renderPDFHTML(layoutModel(), s)
	if err != nil {
		t.Fatalf("HTML を作れなかった: %v", err)
	}
	return out[strings.Index(out, "<body"):]
}

func TestRenderPDFHTML_Layouts(t *testing.T) {
	const (
		standardMark = "【プロジェクト内容】"
		simpleMark   = `<div class="simple-project">`
		compactMark  = `<td class="compact-content-cell">`
	)
	for _, c := range []struct{ layout, mark string }{{"standard", standardMark}, {"simple", simpleMark}, {"compact", compactMark}} {
		t.Run(c.layout, func(t *testing.T) {
			body := renderLayout(t, c.layout, true)
			if !strings.HasPrefix(body, `<body class="layout-`+c.layout+`">`) {
				t.Errorf("body の class が違う: %s", body[:60])
			}
			for _, mark := range []string{standardMark, simpleMark, compactMark} {
				want := 0
				if mark == c.mark {
					want = 2
				}
				if got := strings.Count(body, mark); got != want {
					t.Errorf("%s が %d 個。期待は %d 個", mark, got, want)
				}
			}
			for _, text := range []string{
				"案件1", "案件2", "概要の文", "5名", "役割の文", "成果1", "成果2", "基本設計、詳細設計", "Go", "OAuth 2.0", "AWS",
				"2024年4月", "チーム構成", "役割", "主な成果", "作業工程",
			} {
				if !strings.Contains(body, text) {
					t.Errorf("%q が無い", text)
				}
			}
		})
	}
}

func TestRenderPDFHTML_SummaryAndSkillsComeFirst(t *testing.T) {
	body := renderLayout(t, "standard", true)
	at := -1
	for _, text := range []string{"職務要約", "要約の文\n2行目</p>", "スキル（経験年数）", "Go（2年9か月）", "Rust</span>", "PostgreSQL（5か月）", ">職歴<", ">職務内容<"} {
		i := strings.Index(body, text)
		if i <= at {
			t.Errorf("%q の位置が %d。前の項目の位置 %d よりあとにあること", text, i, at)
		}
		at = i
	}

	empty, err := renderPDFHTML(exportModel{}, defaultPDFSettings())
	if err != nil {
		t.Fatalf("HTML を作れなかった: %v", err)
	}
	for _, text := range []string{"職務要約", "スキル（経験年数）"} {
		if strings.Contains(empty, text) {
			t.Errorf("値が無いのに %q の見出しがある", text)
		}
	}
}

func TestRenderPDFHTML_ConditionsAndClient(t *testing.T) {
	m := layoutModel()
	m.Conditions = []exportCondition{{"最寄り駅", "<b>渋谷駅</b>"}}
	m.CompanySections[0].Client, m.CompanySections[0].CompanyPeriodLabel = true, "2024年4月 〜 現在"
	m.CompanySections[1].CompanyPeriodLabel = "2020年4月 〜 2024年3月"
	for _, layout := range []string{"standard", "simple", "compact"} {
		s := defaultPDFSettings()
		s.Layout = layout
		body, err := renderPDFHTML(m, s)
		if err != nil {
			t.Fatalf("HTML を作れなかった: %v", err)
		}
		at := -1
		for _, text := range []string{
			">職務要約<", ">稼働条件<", "<th>最寄り駅</th>", "<td>&lt;b&gt;渋谷駅&lt;/b&gt;</td>", ">スキル（経験年数）<",
			"取引先：<span>", "（契約期間：<span>2024年4月 〜 現在</span>）", "勤務先：<span>", "（勤務期間：<span>2020年4月 〜 2024年3月</span>）",
		} {
			i := strings.Index(body, text)
			if i <= at {
				t.Errorf("%s: %q の位置が %d。前の項目の位置 %d よりあとにあること", layout, text, i, at)
			}
			at = i
		}
	}
	if body := renderLayout(t, "standard", true); strings.Contains(body, "稼働条件") {
		t.Error("稼働条件を入力していないのに、稼働条件の見出しがある")
	}
}

func TestRenderPDFHTML_CompanyPageBreak(t *testing.T) {
	for _, layout := range []string{"standard", "simple", "compact"} {
		for _, c := range []struct {
			on        bool
			has, none string
		}{
			{true, `<div class="company-section company-page-break">`, "company-gap"},
			{false, `<div class="company-section company-gap">`, "company-page-break"},
		} {
			body := renderLayout(t, layout, c.on)
			if strings.Count(body, c.has) != 1 || strings.Contains(body, c.none) || strings.Count(body, `<div class="company-section">`) != 1 {
				t.Errorf("%s の改ページ %v の、2社目の class が違う", layout, c.on)
			}
		}
	}
}

// white-space: pre-line の要素の中に改行があると、空の行が PDF に出る。
func TestRenderPDFHTML_PortfolioHasNoBlankLines(t *testing.T) {
	out, err := renderPDFHTML(exportModel{Portfolios: []exportPortfolio{{Name: "作品", Overview: "概要", URL: "https://example.com", TechStack: ptr("Go")}}}, defaultPDFSettings())
	if err != nil {
		t.Fatalf("HTML を作れなかった: %v", err)
	}
	for _, want := range []string{"<p>URL：<span>https://example.com</span></p>", "<p>技術スタック：<span>Go</span></p>"} {
		if !strings.Contains(out, want) {
			t.Errorf("HTML に %q が無い", want)
		}
	}
}

func TestRenderMarkdown_Conditions(t *testing.T) {
	m := layoutModel()
	m.Conditions = []exportCondition{{"稼働可能日数", "週3日"}, {"希望単価", "<60万円>"}}
	b, err := renderMarkdown(m)
	if err != nil {
		t.Fatalf("Markdown を作れなかった: %v", err)
	}
	const want = "要約の文\n2行目\n\n---\n\n\n## 稼働条件\n\n- 稼働可能日数：週3日\n- 希望単価：&lt;60万円&gt;\n\n\n---\n\n\n\n\n## スキル（経験年数）\n"
	if !strings.Contains(string(b), want) {
		t.Errorf("Markdown に稼働条件が無い。got:\n%q\nwant:\n%q", b, want)
	}
}

func TestRenderMarkdown_SummaryAndSkills(t *testing.T) {
	b, err := renderMarkdown(layoutModel())
	if err != nil {
		t.Fatalf("Markdown を作れなかった: %v", err)
	}
	const want = "## 職務要約\n\n要約の文\n2行目\n\n---\n\n\n\n\n## スキル（経験年数）\n\n" +
		"- 言語：Go（2年9か月）、Rust\n- データベース：PostgreSQL（5か月）\n\n\n---\n\n\n\n## 職歴\n"
	if !strings.Contains(string(b), want) {
		t.Errorf("Markdown に職務要約とスキルの一覧が無い。got:\n%q\nwant:\n%q", b, want)
	}
}

// 同じ会社に会社員と業務委託の両方で関わった人の書類で、2つの見出しを見分けられることを確かめる。
func TestRenderMarkdown_ClientHeading(t *testing.T) {
	b, err := renderMarkdown(exportModel{CompanySections: []exportCompanySection{
		{CompanyLabel: "株式会社X", Client: true},
		{CompanyLabel: "株式会社X"},
	}})
	if err != nil {
		t.Fatalf("Markdown を作れなかった: %v", err)
	}
	var got []string
	for line := range strings.Lines(string(b)) {
		if strings.HasPrefix(line, "### ") {
			got = append(got, strings.TrimSpace(line))
		}
	}
	if want := []string{"### 取引先：株式会社X", "### 株式会社X"}; !slices.Equal(got, want) {
		t.Errorf("見出しが %q。期待は %q", got, want)
	}
}
