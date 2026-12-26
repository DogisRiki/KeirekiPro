package resume

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
)

// 次の3つは、PDF の設定の値を直せないときの文言である。normalizePDFSettings は、この文言を業務の誤り(400)にして返す。
const (
	MessagePDFFontFamilyUnknown  = "存在しないフォント種類です。"
	MessagePDFFontSizeInvalid    = "フォントサイズが不正です。"
	MessagePDFTableHeaderInvalid = "表ヘッダー色が不正です。"
)

// pdfSettings は、直したあとの PDF の設定の値である。PDF のひな形は、この値を CSS に入れる。
type pdfSettings struct {
	// FontFamily は、CSS のフォントの名前(Noto Sans JP か Noto Serif JP)である。
	FontFamily string
	// 次の4つは、タイトル、日付、氏名、見出しの文字の大きさである。値は整数か、整数に 0.5 を足した値である。
	TitleFontSize          float64
	DateFontSize           float64
	FullNameFontSize       float64
	SectionHeadingFontSize float64
	// TableHeaderColor は、表の見出しの色の小文字の #rrggbb である。
	TableHeaderColor string
	// Layout は、layoutStandard か layoutSimple か layoutCompact である。
	Layout string
	// CompanyPageBreak は、2社目からの職務内容を、会社ごとに新しい頁から始めるかである。
	CompanyPageBreak bool
}

// 職務内容の見せ方である。値は、本文と、保存した設定と、PDF のひな形で同じものを使う。
const (
	layoutStandard = "standard"
	layoutSimple   = "simple"
	layoutCompact  = "compact"
)

// PDFSettings は、経歴書ごとに保存する PDF の設定である。json の鍵は、API の答えと、データベースの列と、
// バックアップのファイルで同じものを使う。利用者が持っているバックアップのファイルを読めるように、鍵は変えない。
type PDFSettings struct {
	Layout           string       `json:"layout"`
	CompanyPageBreak bool         `json:"companyPageBreak"`
	FontFamily       string       `json:"fontFamily"`
	FontSizes        PDFFontSizes `json:"fontSizes"`
	TableHeaderColor PDFColor     `json:"tableHeaderColor"`
}

// PDFFontSizes は、保存する4つの文字の大きさである。
type PDFFontSizes struct {
	Title          float64 `json:"title"`
	Date           float64 `json:"date"`
	FullName       float64 `json:"fullName"`
	SectionHeading float64 `json:"sectionHeading"`
}

// PDFColor は、保存する表の見出しの色である。Hex は、# を付けない6桁の小文字の16進数である。
type PDFColor struct {
	Hex string `json:"hex"`
}

// newPDFSettings は、直したあとの設定 s から、保存する設定を作る。fontFamily は、本文のフォントの値である。
func newPDFSettings(fontFamily string, s pdfSettings) PDFSettings {
	return PDFSettings{
		Layout:           s.Layout,
		CompanyPageBreak: s.CompanyPageBreak,
		FontFamily:       fontFamily,
		FontSizes: PDFFontSizes{
			Title: s.TitleFontSize, Date: s.DateFontSize, FullName: s.FullNameFontSize, SectionHeading: s.SectionHeadingFontSize,
		},
		TableHeaderColor: PDFColor{Hex: strings.TrimPrefix(s.TableHeaderColor, "#")},
	}
}

// toPDFSettings は、validatePDFSettings で確かめた本文の設定から、保存する設定を作る。
func toPDFSettings(in exportPDFSettingsInput) (PDFSettings, error) {
	s, err := normalizePDFSettings(in)
	if err != nil {
		return PDFSettings{}, err
	}
	return newPDFSettings(*in.FontFamily, s), nil
}

// exportPDFSettingsInput は、設定を付けた出力の本文の、直す前の PDF の設定の値である。
// 本文に無い欄は nil にする。本文の読み手は、断る条件で確かめたあとに、この値を normalizePDFSettings に渡す。
//
// Layout と CompanyPageBreak は、この2つを知らない版の画面の本文には無い。無いときは、既定の設定の値にする。
type exportPDFSettingsInput struct {
	Layout           *string               `json:"layout"`
	CompanyPageBreak *bool                 `json:"companyPageBreak"`
	FontFamily       *string               `json:"fontFamily"`
	FontSizes        *exportFontSizesInput `json:"fontSizes"`
	TableHeaderColor *exportColorInput     `json:"tableHeaderColor"`
}

type exportFontSizesInput struct {
	Title          *float64 `json:"title"`
	Date           *float64 `json:"date"`
	FullName       *float64 `json:"fullName"`
	SectionHeading *float64 `json:"sectionHeading"`
}

// exportColorInput は、直す前の表の見出しの色である。16進数の6桁(# を付けない)か、赤と緑と青の値の、どちらか一方を持つ。
type exportColorInput struct {
	Hex *string         `json:"hex"`
	RGB *exportRGBInput `json:"rgb"`
}

type exportRGBInput struct {
	Red   *int `json:"r"`
	Green *int `json:"g"`
	Blue  *int `json:"b"`
}

// 次の2つは、PDF のひな形の CSS に入れるフォントの名前である。本文の NotoSansJP と NotoSerifJP に当たる。
const (
	cssFontSansJP  = "Noto Sans JP"
	cssFontSerifJP = "Noto Serif JP"
)

// 次の2つは、文字の大きさの下限と上限である。どちらも含む。
const (
	minFontSize = 6.0
	maxFontSize = 72.0
)

var cssColor = regexp.MustCompile(`^#[0-9a-fA-F]{6}$`)

func defaultPDFSettings() pdfSettings {
	return pdfSettings{
		FontFamily:             cssFontSansJP,
		TitleFontSize:          16,
		DateFontSize:           10,
		FullNameFontSize:       10,
		SectionHeadingFontSize: 11.5,
		TableHeaderColor:       "#d9d9d9",
		Layout:                 layoutStandard,
		CompanyPageBreak:       true,
	}
}

// normalizePDFSettings は、直す前の設定の値を、PDF のひな形が読む値に直す。色は小文字の #rrggbb にする。
// フォント、タイトル、日付、氏名、見出し、色の順に確かめ、最初に直せない値の文言を業務の誤りで返す。
func normalizePDFSettings(in exportPDFSettingsInput) (pdfSettings, error) {
	var s pdfSettings
	var ok bool
	if s.FontFamily, ok = toCSSFontFamily(in.FontFamily); !ok {
		return pdfSettings{}, auth.ErrBusiness(MessagePDFFontFamilyUnknown)
	}
	var sizes exportFontSizesInput
	if in.FontSizes != nil {
		sizes = *in.FontSizes
	}
	for _, f := range []struct {
		in  *float64
		out *float64
	}{
		{sizes.Title, &s.TitleFontSize},
		{sizes.Date, &s.DateFontSize},
		{sizes.FullName, &s.FullNameFontSize},
		{sizes.SectionHeading, &s.SectionHeadingFontSize},
	} {
		if *f.out, ok = normalizeFontSize(f.in); !ok {
			return pdfSettings{}, auth.ErrBusiness(MessagePDFFontSizeInvalid)
		}
	}
	color := toCSSColor(in.TableHeaderColor)
	if !cssColor.MatchString(color) {
		return pdfSettings{}, auth.ErrBusiness(MessagePDFTableHeaderInvalid)
	}
	s.TableHeaderColor = strings.ToLower(color)
	def := defaultPDFSettings()
	s.Layout, s.CompanyPageBreak = def.Layout, def.CompanyPageBreak
	if in.Layout != nil {
		s.Layout = *in.Layout
	}
	if in.CompanyPageBreak != nil {
		s.CompanyPageBreak = *in.CompanyPageBreak
	}
	return s, nil
}

func toCSSFontFamily(font *string) (string, bool) {
	if font == nil {
		return "", false
	}
	switch *font {
	case "NotoSansJP":
		return cssFontSansJP, true
	case "NotoSerifJP":
		return cssFontSerifJP, true
	}
	return "", false
}

// normalizeFontSize は、文字の大きさを、整数の部分と10分の1の位で丸める。10分の1の位が2以下なら整数の部分、
// 7以下なら整数の部分に 0.5 を足した値、それより大きければ整数の部分に1を足した値にする。
// 6より小さいか72より大きい値は、ok を false にする。
// 10分の1の位は、値を最も短い10進数の書き方(strconv.FormatFloat の精度 -1)にした字の、小数点のあとの1字目で決める。
// 6.3 のような値は float64 では 6.2999… になり、掛け算で求めると位が変わるためである。画面は文字の大きさを JavaScript の
// JSON.stringify で最も短い書き方で送るので、画面が送った字の10分の1の位で丸めることになる。
func normalizeFontSize(v *float64) (float64, bool) {
	if v == nil || *v < minFontSize || *v > maxFontSize {
		return 0, false
	}
	base := math.Floor(*v)
	tenths := 0
	if _, frac, found := strings.Cut(strconv.FormatFloat(*v, 'f', -1, 64), "."); found {
		tenths = int(frac[0] - '0')
	}
	switch {
	case tenths <= 2:
		return base, true
	case tenths <= 7:
		return base + 0.5, true
	default:
		return base + 1, true
	}
}

// toCSSColor は、表の見出しの色を、16進数なら # を付け、赤と緑と青の値なら #rrggbb の形に書く。
// 16進数を先に見る。どちらも無ければ空の文字列を返す。
// normalizePDFSettings があとで色の全体を小文字にするので、ここでは小文字にしない。
func toCSSColor(c *exportColorInput) string {
	switch {
	case c == nil:
		return ""
	case c.Hex != nil:
		return "#" + *c.Hex
	case c.RGB != nil && c.RGB.Red != nil && c.RGB.Green != nil && c.RGB.Blue != nil:
		return fmt.Sprintf("#%02x%02x%02x", *c.RGB.Red, *c.RGB.Green, *c.RGB.Blue)
	}
	return ""
}
