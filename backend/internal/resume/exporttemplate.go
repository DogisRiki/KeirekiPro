package resume

import (
	"bytes"
	_ "embed"
	"errors"
	htmltemplate "html/template"
	"io"
	"strings"
	"text/template"
)

// markdownTemplateText は、Markdown のひな形である。本文が改行で始まり改行で終わる繰り返しでは、
// ひな形は、繰り返しの先頭の改行を1回目だけ出し、2回目からは出さない。
//
//go:embed templates/resume.md.tmpl
var markdownTemplateText string

var exportTextEscaper = strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;", `"`, "&quot;", "'", "&#39;")

var exportTemplateFuncs = template.FuncMap{
	"esc":      exportTextEscaper.Replace,
	"join":     func(v []string) string { return exportTextEscaper.Replace(strings.Join(v, ", ")) },
	"notBlank": func(s *string) bool { return s != nil && notBlank(*s) },
	"deref":    func(s *string) string { return *s },
	// notBlankText は、notBlank の、値が必ずある文字列の版である。
	"notBlankText": notBlank,
}

// markdownTemplate は、起動のときに1度だけ読み込んだ Markdown のひな形である。読み込みに失敗すれば起動で止まる。
var markdownTemplate = template.Must(template.New("resume.md").Funcs(exportTemplateFuncs).Parse(markdownTemplateText))

// exportExecutor は、ひな形に値を入れて書く部品である。text/template と html/template のひな形が満たす。
type exportExecutor interface {
	Execute(w io.Writer, data any) error
}

func executeExportTemplate(t exportExecutor, data any) ([]byte, error) {
	var b bytes.Buffer
	if err := t.Execute(&b, data); err != nil {
		return nil, err
	}
	return b.Bytes(), nil
}

func renderMarkdown(m exportModel) ([]byte, error) {
	return executeExportTemplate(markdownTemplate, m)
}

// pdfHTMLTemplateText は、PDF の HTML のひな形である。Chromium で PDF にしたときの見た目を整える CSS を含む。
//
//go:embed templates/resume.html.tmpl
var pdfHTMLTemplateText string

// 利用者が書いた字は html/template が書き換えるので、書き換える関数は持たない。
var pdfHTMLTemplateFuncs = htmltemplate.FuncMap{
	"notBlank": func(s *string) bool { return s != nil && notBlank(*s) },
	// notBlankText は、notBlank の、値が必ずある文字列の版である。
	"notBlankText": notBlank,
	"deref":        func(s *string) string { return *s },
}

// pdfHTMLTemplate は、起動のときに1度だけ読み込んだ PDF の HTML のひな形である。読み込みに失敗すれば起動で止まる。
var pdfHTMLTemplate = htmltemplate.Must(htmltemplate.New("resume.html").Funcs(pdfHTMLTemplateFuncs).Parse(pdfHTMLTemplateText))

var errPDFFontFamilyUnknown = errors.New("resume: PDF のひな形に入れられないフォントの名前")

// pdfHTMLData は、PDF のひな形が読む値である。ひな形は、出力のモデルを Export で、PDF の設定を PDF で読む。
type pdfHTMLData struct {
	Export exportModel
	PDF    pdfSettings
}

// フォントの名前は、決まった2つの値のどちらかでなければ誤りにする。文字の大きさは数として、色は #rrggbb として CSS に入る。
func renderPDFHTML(m exportModel, s pdfSettings) (string, error) {
	if s.FontFamily != cssFontSansJP && s.FontFamily != cssFontSerifJP {
		return "", errPDFFontFamilyUnknown
	}
	b, err := executeExportTemplate(pdfHTMLTemplate, pdfHTMLData{Export: m, PDF: s})
	return string(b), err
}
