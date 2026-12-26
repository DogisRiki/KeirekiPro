package resume

import (
	"strings"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
)

// 次の9つは、出力の前提を満たさないときの、足りないものごとの文言である。
// 次の2つは、その誤りの文言の始まりの文である。画面は、この文言をそのまま利用者に見せるので、文言は1文字も変えない。
const (
	MessageExportNameRequired           = "職務経歴書名を入力してください。"
	MessageExportDateRequired           = "日付を設定してください。"
	MessageExportFullNameRequired       = "氏名（姓・名）を入力してください。"
	MessageExportLastNameRequired       = "姓を入力してください。"
	MessageExportFirstNameRequired      = "名を入力してください。"
	MessageExportSummaryRequired        = "職務要約を入力してください。"
	MessageExportCareersRequired        = "職歴を1件以上登録してください。"
	MessageExportProjectsRequired       = "プロジェクトを1件以上登録してください。"
	MessageExportSelfPromotionsRequired = "自己PRを1件以上登録してください。"

	MessageExportPreviewUnavailable = "入力エラーがあるため、PDFプレビューを表示できません。"
	MessageExportUnavailable        = "職務経歴書をエクスポートできません。"
)

type exportRuleTarget struct {
	name    string
	hasDate bool
	// 氏名が無いとき nil にする。
	fullName       *exportRuleFullName
	summary        *string
	careers        int
	projects       int
	selfPromotions int
}

type exportRuleFullName struct {
	lastName, firstName *string
}

// 経歴書から作る値は、姓と名が無くても、いつも氏名を持つ。
// そのため、姓と名が無い経歴書には、氏名の文言ではなく、姓と名の文言が付く。日付は、ゼロの値のとき無いとする。
func exportRuleTargetOf(r *Resume) exportRuleTarget {
	return exportRuleTarget{
		name:           r.Name,
		hasDate:        r.Date != Date{},
		fullName:       &exportRuleFullName{lastName: r.LastName, firstName: r.FirstName},
		summary:        r.Summary,
		careers:        len(r.Careers),
		projects:       len(r.Projects),
		selfPromotions: len(r.SelfPromotions),
	}
}

// missing は、足りないものの文言を、経歴書の名前、日付、氏名、姓、名、職務要約、職歴、プロジェクト、自己PR の順に返す。
// 氏名が無いときは、姓と名を確かめない。
func (t exportRuleTarget) missing() []string {
	var m []string
	if !notBlank(t.name) {
		m = append(m, MessageExportNameRequired)
	}
	if !t.hasDate {
		m = append(m, MessageExportDateRequired)
	}
	if t.fullName == nil {
		m = append(m, MessageExportFullNameRequired)
	} else {
		if t.fullName.lastName == nil || !notBlank(*t.fullName.lastName) {
			m = append(m, MessageExportLastNameRequired)
		}
		if t.fullName.firstName == nil || !notBlank(*t.fullName.firstName) {
			m = append(m, MessageExportFirstNameRequired)
		}
	}
	if t.summary == nil || !notBlank(*t.summary) {
		m = append(m, MessageExportSummaryRequired)
	}
	if t.careers == 0 {
		m = append(m, MessageExportCareersRequired)
	}
	if t.projects == 0 {
		m = append(m, MessageExportProjectsRequired)
	}
	if t.selfPromotions == 0 {
		m = append(m, MessageExportSelfPromotionsRequired)
	}
	return m
}

// checkExportRule は、経歴書が出力の前提を満たすかを確かめ、満たさなければ業務の誤り(400)を返す。
// 誤りの文言は、inline なら PDF のプレビューの文、それ以外なら出力できない文で始め、足りないものごとに改行と「- 」と文言を続ける。
// 設定を付けない出力は、inline を false にして呼ぶ。
func checkExportRule(r *Resume, inline bool) *auth.Error {
	m := exportRuleTargetOf(r).missing()
	if len(m) == 0 {
		return nil
	}
	lead := MessageExportUnavailable
	if inline {
		lead = MessageExportPreviewUnavailable
	}
	return auth.ErrBusiness(lead + "\n- " + strings.Join(m, "\n- "))
}
