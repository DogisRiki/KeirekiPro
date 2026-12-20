package announcement

import (
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
)

// Input は、管理者が作る送信の入力である。受け口は、要求の AnnouncementInput をこの形に直して渡す。
type Input struct {
	// Channel は、送る手段である。
	Channel Channel
	// Purpose は、用途のコードである。
	Purpose string
	// Audience は、送り先の決め方である。
	Audience AudienceInput
	// Mail は、メールの件名と本文と重要な連絡かどうかである。メールを含まない送信では nil にできる。
	Mail *MailInput
	// Notice は、お知らせの題名と本文と表示を終える日である。お知らせを出さない送信では nil にできる。
	Notice *NoticeInput
	// NotifyUndeliverable は、「メールだけ」の送信で、メールを送れない人にお知らせを出すかどうかである。
	NotifyUndeliverable bool
	// ScheduledAt は、予約の日時である。すぐに送るときは nil である。
	ScheduledAt *time.Time
}

// AudienceInput は、送り先の決め方の入力である。
type AudienceInput struct {
	// Type は、送り先の決め方である。
	Type AudienceKind
	// UserIDs は、「選んだ利用者」の利用者の ID である。
	UserIDs []uuid.UUID
	// FilterKey は、「条件で絞った利用者」の条件のキーである。
	FilterKey string
	// FilterValue は、「条件で絞った利用者」の条件の値である。値を持たない条件では空である。
	FilterValue string
}

// MailInput は、メールの入力である。
type MailInput struct {
	Subject   string
	Body      string
	Important bool
}

// NoticeInput は、お知らせの入力である。
type NoticeInput struct {
	Title string
	Body  string
	// DisplayUntil は、表示を終える日である。年月日だけを使う。
	DisplayUntil time.Time
}

// 件名と題名と本文の文字の数の上限である。文字の数は Unicode の文字で数える。
const (
	subjectMaxLength = 100
	bodyMaxLength    = 10000
)

// filterDateLayout は、日付の値を持つ条件の値の形である。
const filterDateLayout = "2006-01-02"

// japanZone は、送る日を決める日本時間である。
var japanZone = time.FixedZone("Asia/Tokyo", 9*60*60)

// 入力の誤りのときに、応答の本文の errors に書く文言である。画面は、この文言をそのまま欄の下に出す。
const (
	msgChannelRequired        = "配信方法を選択してください。"
	msgAudienceRequired       = "配信先を選択してください。"
	msgPurposeRequired        = "種別を選択してください。"
	msgSubjectRequired        = "件名は入力必須です。"
	msgSubjectTooLong         = "件名は100文字以内で入力してください。"
	msgBodyRequired           = "本文は入力必須です。"
	msgBodyTooLong            = "本文は10000文字以内で入力してください。"
	msgTitleRequired          = "タイトルは入力必須です。"
	msgTitleTooLong           = "タイトルは100文字以内で入力してください。"
	msgDisplayUntilRequired   = "掲載終了日は入力必須です。"
	msgDisplayUntilNotAfter   = "掲載終了日は配信日より後の日付を指定してください。"
	msgUnknownPlaceholder     = "使用できない差し込み項目があります: "
	msgImportantWithoutMail   = "お知らせのみの配信では、重要なお知らせを指定できません。"
	msgNotifyWithoutMailOnly  = "メールを送れないユーザーへのお知らせは、配信方法がメールのみのときだけ指定できます。"
	msgScheduledAtNotFuture   = "配信日時は現在より後の日時を指定してください。"
	msgScheduledAtNotMinute   = "配信日時は分単位で指定してください。"
	msgUserIDsRequired        = "配信するユーザーを1人以上選択してください。"
	msgFilterRequired         = "絞り込み条件を選択してください。"
	msgFilterValueNotDate     = "絞り込み条件の値は YYYY-MM-DD の形式の日付で入力してください。"
	msgFilterValueNotChoice   = "絞り込み条件の値を選択してください。"
	msgFilterValueNotRequired = "この絞り込み条件には値を指定できません。"
)

// fieldErrors は、欄の名前ごとの文言を集める。
type fieldErrors map[string][]string

func (f fieldErrors) add(field, message string) {
	f[field] = append(f[field], message)
}

// validateInput は、送信の入力 in を確認の決まりで確かめる。決まりに外れた欄があれば、欄の名前ごとの文言を持つ 400 を返す。
// 選んだ利用者が今いるかどうかは、データベースを読む送信の作成で確かめる。
func (s *Service) validateInput(in Input) *Error {
	errs := fieldErrors{}
	renderer := NewRenderer(s.deps.Catalog)

	withMail := in.Channel == ChannelMail || in.Channel == ChannelBoth
	withNotice := in.Channel == ChannelNotice || in.Channel == ChannelBoth
	if !withMail && !withNotice {
		errs.add("channel", msgChannelRequired)
	}
	if !slices.ContainsFunc(s.deps.Catalog.Purposes, func(p Purpose) bool { return p.Code == in.Purpose }) {
		errs.add("purpose", msgPurposeRequired)
	}
	s.validateAudience(in.Audience, errs)

	if withMail {
		mail := in.Mail
		if mail == nil {
			mail = &MailInput{}
		}
		validateText(errs, renderer, "mail.subject", mail.Subject, subjectMaxLength, msgSubjectRequired, msgSubjectTooLong)
		validateText(errs, renderer, "mail.body", mail.Body, bodyMaxLength, msgBodyRequired, msgBodyTooLong)
	} else if in.Channel == ChannelNotice && in.Mail != nil && in.Mail.Important {
		errs.add("mail.important", msgImportantWithoutMail)
	}
	if in.NotifyUndeliverable && in.Channel != ChannelMail {
		errs.add("notifyUndeliverable", msgNotifyWithoutMailOnly)
	}

	sendAt := s.deps.Now()
	if in.ScheduledAt != nil {
		sendAt = *in.ScheduledAt
		switch {
		case !sendAt.After(s.deps.Now()):
			errs.add("scheduledAt", msgScheduledAtNotFuture)
		case !sendAt.Truncate(time.Minute).Equal(sendAt):
			errs.add("scheduledAt", msgScheduledAtNotMinute)
		}
	}

	if withNotice || (in.Channel == ChannelMail && in.NotifyUndeliverable) {
		notice := in.Notice
		if notice == nil {
			notice = &NoticeInput{}
		}
		validateText(errs, renderer, "notice.title", notice.Title, subjectMaxLength, msgTitleRequired, msgTitleTooLong)
		validateText(errs, renderer, "notice.body", notice.Body, bodyMaxLength, msgBodyRequired, msgBodyTooLong)
		switch {
		case notice.DisplayUntil.IsZero():
			errs.add("notice.displayUntil", msgDisplayUntilRequired)
		case !dateAfter(notice.DisplayUntil, sendAt.In(japanZone)):
			errs.add("notice.displayUntil", msgDisplayUntilNotAfter)
		}
	}

	if len(errs) > 0 {
		return invalidInput(errs)
	}
	return nil
}

// validateAudience は、送り先の決め方の入力 a を確かめ、誤りを errs に足す。
func (s *Service) validateAudience(a AudienceInput, errs fieldErrors) {
	switch a.Type {
	case AudienceAll:
	case AudienceSelected:
		if len(a.UserIDs) == 0 {
			errs.add("audience.userIds", msgUserIDsRequired)
		}
	case AudienceFilter:
		f, ok := s.deps.Catalog.filter(a.FilterKey)
		if !ok {
			errs.add("audience.filter", msgFilterRequired)
			return
		}
		if msg := filterValueError(f, a.FilterValue); msg != "" {
			errs.add("audience.filter", msg)
		}
	default:
		errs.add("audience", msgAudienceRequired)
	}
}

// filterValueError は、条件 f の値 value が値の種類に合わないときの文言を返す。合うときは空を返す。
func filterValueError(f Filter, value string) string {
	switch f.ValueType {
	case FilterValueDate:
		if _, err := time.Parse(filterDateLayout, value); err != nil {
			return msgFilterValueNotDate
		}
	case FilterValueChoice:
		if !slices.ContainsFunc(f.Choices, func(c Choice) bool { return c.Value == value }) {
			return msgFilterValueNotChoice
		}
	default:
		if value != "" {
			return msgFilterValueNotRequired
		}
	}
	return ""
}

// validateText は、欄 field の文 text が空でなく max 文字以内で、一覧に無い差し込みの文字列を含まないことを確かめる。
// 空白だけの文は空として扱う。
func validateText(errs fieldErrors, r Renderer, field, text string, maxLength int, required, tooLong string) {
	switch {
	case strings.TrimSpace(text) == "":
		errs.add(field, required)
		return
	case utf8.RuneCountInString(text) > maxLength:
		errs.add(field, tooLong)
	}
	if unknown := r.Check(text); len(unknown) > 0 {
		quoted := make([]string, len(unknown))
		for i, name := range unknown {
			quoted[i] = "{{" + name + "}}"
		}
		errs.add(field, msgUnknownPlaceholder+strings.Join(quoted, "、"))
	}
}

// dateAfter は、日付 day が、時刻 t の日付より後の日かどうかを返す。day は年月日だけを使い、t はその時刻の場所の日付で比べる。
func dateAfter(day, t time.Time) bool {
	y, m, d := day.Date()
	ty, tm, td := t.Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC).After(time.Date(ty, tm, td, 0, 0, 0, 0, time.UTC))
}
