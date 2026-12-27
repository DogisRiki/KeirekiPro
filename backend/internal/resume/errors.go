package resume

import (
	"fmt"
	"net/http"
	"strings"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
)

// マスタと経歴書の操作の文言である。画面は、この文言をそのまま利用者に見せるので、文言は1文字も変えない。
// 要求の本文の入力欄の検査と、経歴書と項目の値の決まりに同じ文字列があるときは、1つの定数にまとめる。
const (
	// MessageInvalidInput は、本文が読めないときと、入力欄の検査で断るときの文言である。
	MessageInvalidInput = auth.MessageInvalidInput

	// MessageResumeNotFound は、経歴書が無いとき、ほかの利用者の経歴書のとき、経歴書の ID が読めないときの文言である。
	MessageResumeNotFound = "対象の職務経歴書データが存在しません。"

	// 次の6つは、項目の更新と削除で、項目が無いときの欄ごとの文言である。
	MessageCareerNotFound        = "対象の職歴が存在しません。"
	MessageProjectNotFound       = "対象のプロジェクトが存在しません。"
	MessageCertificationNotFound = "対象の資格が存在しません。"
	MessagePortfolioNotFound     = "対象のポートフォリオが存在しません。"
	MessageSnsPlatformNotFound   = "対象のSNSプラットフォームが存在しません。"
	MessageSelfPromotionNotFound = "対象の自己PRが存在しません。"

	// 次の7つは、数の上限に達したときの文言の書式である。1つ目の %d に今の数を、2つ目の %d に上限を入れる。
	// 括弧とコロンと斜線は、全角の文字である。
	MessageResumeLimitFormat        = "職務経歴書の作成可能件数の上限に達しているため作成できません。（現在：%d件／上限：%d件）"
	MessageCareerLimitFormat        = "職歴の追加可能件数の上限に達しているため追加できません。（現在：%d件／上限：%d件）"
	MessageProjectLimitFormat       = "プロジェクトの追加可能件数の上限に達しているため追加できません。（現在：%d件／上限：%d件）"
	MessageCertificationLimitFormat = "資格の追加可能件数の上限に達しているため追加できません。（現在：%d件／上限：%d件）"
	MessageSnsPlatformLimitFormat   = "SNSプラットフォームの追加可能件数の上限に達しているため追加できません。（現在：%d件／上限：%d件）"
	MessagePortfolioLimitFormat     = "ポートフォリオの追加可能件数の上限に達しているため追加できません。（現在：%d件／上限：%d件）"
	MessageSelfPromotionLimitFormat = "自己PRの追加可能件数の上限に達しているため追加できません。（現在：%d件／上限：%d件）"

	// MessageResumeNameDuplicated は、同じ利用者の中に同じ名前の経歴書があるときの文言である。
	MessageResumeNameDuplicated = "この職務経歴書名は既に登録されています。"

	// MessagePDFTimeout は、PDF が pdfExportTimeout で作り終わらないときの文言である。
	MessagePDFTimeout = "PDFを作成できませんでした。少し待ってからもう一度お試しください。"
	// MessagePDFLimited は、利用者が直前の pdfCountWindow に pdfCountLimit 件の PDF を作っていて、PDF を作らずに断るときの
	// 文言である。画面は、少し待ってからもう一度試すよう知らせる同じ文言を見せる。
	MessagePDFLimited = MessagePDFTimeout

	// MessageCopySourceOverLimit は、コピー元の経歴書の項目の数か、プロジェクトの技術スタックの名前の数か長さが上限を超えるときの文言である。
	MessageCopySourceOverLimit = "コピー元の職務経歴書の項目の数、または技術スタックの名前の数か長さが上限を超えているため、作成できません。"

	// MessageUnsupportedBackupVersion は、戻すファイルの版が無いか 1.0 でないときの文言である。
	MessageUnsupportedBackupVersion = "サポートされていないバックアップバージョンです。"

	// MessageInvalidBackupFile は、戻すファイルに経歴書が無いときと、戻すファイルの経歴書と項目の値が値の決まりを
	// 満たさないときと、本文の大きさが上限を超えるとき(internal/httpapi)の文言である。2つの文を改行でつなぐ。
	MessageInvalidBackupFile = "バックアップファイルが不正なためリストアできません。\n別のバックアップファイルでお試しください。"

	// MessageCareerPeriodOverlapFormat は、職歴どうしの期間が重なるときの文言の書式である。
	// 1つ目の %s に直す職歴の会社名を、2つ目の %s に重なる職歴の会社名を「、」でつないで入れる。
	MessageCareerPeriodOverlapFormat = "「%s」と「%s」の期間が重複しています。"

	// 次の4つは、経歴書の名前の文言である。経歴書の作成と基本の情報の更新の入力欄の検査と、名前の値の決まりで、
	// 項目 resumeName に付ける。
	MessageResumeNameRequired     = "職務経歴書名は入力必須です。"
	MessageResumeNameTooLong      = "職務経歴書名は50文字以内で入力してください。"
	MessageResumeNameInvalidChars = "職務経歴書名には次の文字は使用できません。\n\\ / : * ? \" < > | "
	MessageResumeNameDotEdge      = "職務経歴書名の先頭または末尾に「.」を使用することはできません。"

	// 次の2つは、経歴書の日付の文言である。基本の情報の更新の入力欄の検査で、項目 date に付ける。
	MessageDateRequired = "日付は入力必須です。"
	MessageDateInvalid  = "日付が不正です。"

	// 次の6つは、姓と名の文言である。基本の情報の更新の入力欄の検査と、氏名の値の決まりで、
	// 項目 lastName と firstName に付ける。
	MessageLastNameRequired      = "姓は入力必須です。"
	MessageLastNameTooLong       = "姓は10文字以内で入力してください。"
	MessageLastNameInvalidChars  = "姓には英字、ひらがな、カタカナ、漢字のみ使用できます。"
	MessageFirstNameRequired     = "名は入力必須です。"
	MessageFirstNameTooLong      = "名は10文字以内で入力してください。"
	MessageFirstNameInvalidChars = "名には英字、ひらがな、カタカナ、漢字のみ使用できます。"

	// 次の2つは、職務要約の文言である。職務要約の更新の入力欄の検査で、項目 summary に付ける。
	MessageSummaryRequired = "職務要約は入力必須です。"
	MessageSummaryTooLong  = "職務要約は400文字以内で入力してください。"

	// 次の5つは、稼働条件の文言である。稼働条件の更新の入力欄の検査で使う。
	MessageAvailableDaysTooLong  = "稼働可能日数は50文字以内で入力してください。"
	MessageAvailableFromTooLong  = "稼働開始可能日は50文字以内で入力してください。"
	MessageWorkStyleTooLong      = "稼働形態は50文字以内で入力してください。"
	MessageNearestStationTooLong = "最寄り駅は50文字以内で入力してください。"
	MessageDesiredRateTooLong    = "希望単価は50文字以内で入力してください。"

	// MessageOccupationInvalid は、職種の値が決まった値でないときの文言である。項目 occupation に付ける。
	MessageOccupationInvalid = "職種が不正です。"

	// 次の2つは、会社名の文言である。職歴とプロジェクトの入力欄の検査と、会社名の値の決まりで、項目 companyName に付ける。
	MessageCompanyNameRequired = "会社名は入力必須です。"
	MessageCompanyNameTooLong  = "会社名は50文字以内で入力してください。"

	// 次の2つは、業務委託の職歴の会社名の文言である。画面の項目名に合わせる。項目 companyName に付ける。
	MessageClientNameRequired = "取引先名・屋号は入力必須です。"
	MessageClientNameTooLong  = "取引先名・屋号は50文字以内で入力してください。"

	// MessageContractTypeInvalid は、就業形態の値が決まった値でないときの文言である。項目 contractType に付ける。
	MessageContractTypeInvalid = "就業形態が不正です。"

	// 次の3つは、職歴とプロジェクトの年月の欄の入力欄の検査の文言である。項目 startDate と endDate に付ける。
	MessageStartDateRequired = "開始年月は入力必須です。"
	MessageStartDateInvalid  = "開始年月が不正です。"
	MessageEndDateInvalid    = "終了年月が不正です。"

	// 次の3つは、期間の決まりの文言である。項目 endDate に付ける。
	MessageEndDateRequired     = "終了年月は入力必須です。"
	MessageEndDateBeforeStart  = "終了年月は開始年月より後の日付を指定してください。"
	MessageEndDateWhileOngoing = "継続中の場合、終了年月を設定できません。"

	// MessageCareerActiveRequired は、職歴の在籍中の欄が無いときの文言である。職歴の追加と更新で、項目 isActive に付ける。
	MessageCareerActiveRequired = "在籍中は入力必須です。"
	// MessageProjectActiveRequired は、プロジェクトの継続中の欄が無いときの文言である。プロジェクトの追加と更新で、
	// 項目 isActive に付ける。
	MessageProjectActiveRequired = "継続中は入力必須です。"

	// 次の14は、プロジェクトの文言である。プロジェクトの追加と更新の入力欄の検査と、プロジェクトの値の決まりで使う。
	MessageProjectNameRequired        = "プロジェクト名は入力必須です。"
	MessageProjectNameTooLong         = "プロジェクト名は50文字以内で入力してください。"
	MessageProjectOverviewRequired    = "プロジェクト概要は入力必須です。"
	MessageProjectOverviewTooLong     = "プロジェクト概要は1000文字以内で入力してください。"
	MessageProjectURLNotHTTPS         = "URLはhttps形式で入力してください。"
	MessageProjectURLTooLong          = "URLは255文字以内で入力してください。"
	MessageProjectTeamCompRequired    = "チーム構成は入力必須です。"
	MessageProjectTeamCompTooLong     = "チーム構成は100文字以内で入力してください。"
	MessageProjectScaleTooLong        = "規模は100文字以内で入力してください。"
	MessageProjectRoleRequired        = "役割は入力必須です。"
	MessageProjectRoleTooLong         = "役割は1000文字以内で入力してください。"
	MessageProjectAchievementRequired = "成果は入力必須です。"
	MessageProjectAchievementTooLong  = "成果は1000文字以内で入力してください。"
	MessageProjectProcessInvalid      = "作業工程が不正です。"
	MessageProjectTechStackTooMany    = "技術スタックの名前は、すべての欄を合わせて100個以内で入力してください。"
	MessageProjectTechStackTooLong    = "技術スタックの名前は、1つ50文字以内で入力してください。"

	// MessageNotNull は、プロジェクトの作業の工程の真偽の欄が無いときの文言である。ほかの文言と違って句点が無く、
	// 英字の null を含む。画面は、この文言もそのまま利用者に見せるので、変えない。
	MessageNotNull = "null は許可されていません"

	// 次の4つは、資格の文言である。資格の追加と更新の入力欄の検査と、資格の値の決まりで、項目 name と date に付ける。
	MessageCertificationNameRequired = "資格名は入力必須です。"
	MessageCertificationNameTooLong  = "資格名は50文字以内で入力してください。"
	MessageCertificationDateRequired = "取得年月は入力必須です。"
	MessageCertificationDateInvalid  = "取得年月が不正です。"

	// 次の5つは、ポートフォリオの文言である。ポートフォリオの追加と更新の入力欄の検査と、ポートフォリオの値の決まりで使う。
	MessagePortfolioNameRequired     = "ポートフォリオ名は入力必須です。"
	MessagePortfolioNameTooLong      = "ポートフォリオ名は50文字以内で入力してください。"
	MessagePortfolioOverviewRequired = "ポートフォリオ概要は入力必須です。"
	MessagePortfolioOverviewTooLong  = "ポートフォリオ概要は1000文字以内で入力してください。"
	MessagePortfolioTechStackTooLong = "技術スタックは1000文字以内で入力してください。"

	// 次の2つは、SNS の文言である。SNS の追加と更新の入力欄の検査と、SNS の値の決まりで、項目 name に付ける。
	MessageSnsPlatformNameRequired = "プラットフォーム名は入力必須です。"
	MessageSnsPlatformNameTooLong  = "プラットフォーム名は50文字以内で入力してください。"

	// 次の3つは、ポートフォリオと SNS のリンクの文言である。項目 link に付ける。
	// MessageLinkNotHTTPS は、入力欄の検査で、リンクが https の URL でないときの文言である。
	MessageLinkRequired = "リンクは入力必須です。"
	MessageLinkNotHTTPS = "リンクはhttps形式のURLを指定してください。"
	MessageLinkTooLong  = "リンクは255文字以内で入力してください。"

	// 次の4つは、自己PR の文言である。自己PR の追加と更新の入力欄の検査と、自己PR の値の決まりで、
	// 項目 title と content に付ける。
	MessageSelfPromotionTitleRequired   = "タイトルは入力必須です。"
	MessageSelfPromotionTitleTooLong    = "タイトルは50文字以内で入力してください。"
	MessageSelfPromotionContentRequired = "コンテンツは入力必須です。"
	MessageSelfPromotionContentTooLong  = "コンテンツは1000文字以内で入力してください。"
)

// errNotFound は、経歴書か項目が無いときの 404 の誤りを作る。項目ごとの文言は空にする。
// 経歴書の受け口は、認証の受け口と同じく、*auth.Error の状態の番号と文言で答える。
func errNotFound(message string) *auth.Error {
	return &auth.Error{Status: http.StatusNotFound, Message: message, Errors: map[string][]string{}}
}

func errResumeNotFound() *auth.Error {
	return errNotFound(MessageResumeNotFound)
}

func errUnreadableInput() *auth.Error {
	return auth.ErrInvalidInput(map[string][]string{})
}

// format は Message*LimitFormat のどれかである。
func errLimitReached(format string, count, limit int) *auth.Error {
	return auth.ErrBusiness(fmt.Sprintf(format, count, limit))
}

func errResumeNameDuplicated() *auth.Error {
	return auth.ErrBusiness(MessageResumeNameDuplicated)
}

// target は直す職歴の会社名、others は期間が重なる職歴の会社名を、経歴書の職歴の並びの順に並べたものである。
func errCareerPeriodOverlap(target string, others []string) *auth.Error {
	return auth.ErrBusiness(fmt.Sprintf(MessageCareerPeriodOverlapFormat, target, strings.Join(others, "、")))
}
