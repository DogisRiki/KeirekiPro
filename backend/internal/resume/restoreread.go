package resume

import (
	"bytes"
	"encoding/json"
	"errors"
)

// readRestoreFile は、戻しの要求の本文を、Go の標準のライブラリ encoding/json の json.Unmarshal で読む。
// 読み方は encoding/json のとおりである。
//
//   - 鍵は、大文字と小文字を区別せずに構造体の欄と組にする。知らない鍵は読み飛ばし、同じ鍵が2つあればあとの値を使う
//   - 文字列の欄は *string、真偽の欄は bool で読む。型の違う値は読めない。null と鍵が無いことは、値が無いことにする
//   - 日付と年月は、要求の本文と同じく jsonDate と jsonYearMonth で読む
//   - 6つの欄の並びの null の要素は nil の要素にする。buildRestored が、値の決まりを満たさないものとして断る
//   - 6つの欄の並びの項目は、それぞれ restoreListMax 個まで読み、残りは読まない。buildRestored が、項目の数の上限を超えるものとして断る
//   - 書き出しの日時(exportedAt)は読まない
//   - UTF-8 として誤ったバイトと、対になっていないサロゲートの \uXXXX の書き方は、U+FFFD に置き換えて読む

// restoreListMax は、戻しの本文の6つの欄の並びのそれぞれで読む項目の数の上限である。
// 並びを途中までしか読まない経歴書を buildRestored が必ず断るように、項目の数の上限(最も多いプロジェクトで100件)より多くする。
const restoreListMax = 1000

var errRestoreList = errors.New("resume: 戻しの本文の並びを読めません")

type rsList[T any] []*T

// UnmarshalJSON は、並びの項目を1つずつ読む。項目を restoreListMax 個読んだら、残りを読まずに終える。
func (l *rsList[T]) UnmarshalJSON(b []byte) error {
	*l = nil
	dec := json.NewDecoder(bytes.NewReader(b))
	start, err := dec.Token()
	if err != nil {
		return err
	}
	if start == nil {
		return nil
	}
	if start != json.Delim('[') {
		return errRestoreList
	}
	list := rsList[T]{}
	for len(list) < restoreListMax && dec.More() {
		var v *T
		if err := dec.Decode(&v); err != nil {
			return err
		}
		list = append(list, v)
	}
	*l = list
	return nil
}

type rsFile struct {
	Version *string   `json:"version"`
	Resume  *rsResume `json:"resume"`
}

// 6つの欄の並びは、欄が無いか null なら nil、並びの null の要素は nil の要素とする。
type rsResume struct {
	Name           *string                 `json:"resumeName"`
	Date           jsonDate                `json:"date"`
	LastName       *string                 `json:"lastName"`
	FirstName      *string                 `json:"firstName"`
	Summary        *string                 `json:"summary"`
	Occupation     *string                 `json:"occupation"`
	Conditions     bkConditions            `json:"workingConditions"`
	PDFSettings    *exportPDFSettingsInput `json:"pdfSettings"`
	Careers        rsList[rsCareer]        `json:"careers"`
	Projects       rsList[rsProject]       `json:"projects"`
	Certifications rsList[rsCertification] `json:"certifications"`
	Portfolios     rsList[rsPortfolio]     `json:"portfolios"`
	SnsPlatforms   rsList[rsSnsPlatform]   `json:"snsPlatforms"`
	SelfPromotions rsList[rsSelfPromotion] `json:"selfPromotions"`
}

type rsCareer struct {
	CompanyName  *string       `json:"companyName"`
	StartDate    jsonYearMonth `json:"startDate"`
	EndDate      jsonYearMonth `json:"endDate"`
	Active       bool          `json:"active"`
	ContractType *string       `json:"contractType"`
}

// 工程の欄が無いか null なら、7つの工程をすべて偽とする。
type rsProject struct {
	CompanyName *string       `json:"companyName"`
	StartDate   jsonYearMonth `json:"startDate"`
	EndDate     jsonYearMonth `json:"endDate"`
	Active      bool          `json:"active"`
	Name        *string       `json:"name"`
	Overview    *string       `json:"overview"`
	URL         *string       `json:"url"`
	TeamComp    *string       `json:"teamComp"`
	Scale       *string       `json:"scale"`
	Role        *string       `json:"role"`
	Achievement *string       `json:"achievement"`
	Process     bkProcess     `json:"process"`
	Additional  []string      `json:"additionalProcesses"`
	TechStack   TechStack     `json:"techStack"`
}

type rsCertification struct {
	Name *string       `json:"name"`
	Date jsonYearMonth `json:"date"`
}

type rsPortfolio struct {
	Name      *string `json:"name"`
	Overview  *string `json:"overview"`
	TechStack *string `json:"techStack"`
	Link      *string `json:"link"`
}

type rsSnsPlatform struct {
	Name *string `json:"name"`
	Link *string `json:"link"`
}

type rsSelfPromotion struct {
	Title   *string `json:"title"`
	Content *string `json:"content"`
}

// readRestoreFile は、戻しの要求の本文 body を読む。読めない本文なら false を返す。
// プロジェクトの技術スタックの、値の無い小分類は、空の並びにする。
func readRestoreFile(body []byte) (rsFile, bool) {
	var f rsFile
	if err := json.Unmarshal(body, &f); err != nil {
		return rsFile{}, false
	}
	if f.Resume != nil {
		for _, p := range f.Resume.Projects {
			if p != nil {
				fillEmptyStacks(&p.TechStack)
			}
		}
	}
	return f, true
}

func fillEmptyStacks(t *TechStack) {
	for _, c := range techStackColumns {
		if list := c.field(t); *list == nil {
			*list = []*string{}
		}
	}
}
