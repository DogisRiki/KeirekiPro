package announcement

import (
	"cmp"
	"context"
	"slices"
	"strings"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// previewRecipientLimit は、Preview が返す宛先の見本の最大の人数である。
const previewRecipientLimit = 20

// msgPreviewUserNotInAudience は、PreviewRender の userId の利用者が送り先にいないときの文である。
const msgPreviewUserNotInAudience = "選択したユーザーは配信先に含まれていません。"

// PreviewResult は、送る前に確かめる人数と宛先の見本である。
type PreviewResult struct {
	// Total は、送り先の人数である。
	Total int
	// MailSend は、メールを送る人数である。
	MailSend int
	// MailUndeliverable は、確認を済ませたメールアドレスが無いか、届かないと分かったメールアドレスのために、メールを送れない人数である。
	MailUndeliverable int
	// MailOptedOut は、受信を止めているためにメールを送らない人数である。
	MailOptedOut int
	// MayChange が真なら、送り始めるときに人数が変わりうる。予約で、決め方が全員か条件のときに真になる。
	MayChange bool
	// Recipients は、宛先のうち検索の語を名前かメールアドレスに含む者を、名前の順に最大20人並べた見本である。
	Recipients []Recipient
}

// RenderedMail は、宛先1人に届くメールの件名と、末尾の文を足した本文である。
type RenderedMail struct {
	Subject string
	Body    string
}

// RenderedNotice は、宛先1人に出すお知らせの題名と本文である。
type RenderedNotice struct {
	Title string
	Body  string
}

// PreviewRendered は、宛先1人に届く形である。送信がメールを含まなければ Mail が、お知らせを含まなければ Notice が nil である。
type PreviewRendered struct {
	Mail   *RenderedMail
	Notice *RenderedNotice
}

// Preview は、送信を作らずに、入力 in の送り先の人数を数え、宛先のうち recipientQuery を名前かメールアドレスに
// 含む者を名前の順に最大20人返す。recipientQuery が空なら、すべての宛先から選ぶ。入力が確認の決まりに外れたときは、
// 送信の作成と同じ 400 の *Error を返す。
func (s *Service) Preview(ctx context.Context, in Input, recipientQuery string) (PreviewResult, error) {
	classified, err := s.resolveInput(ctx, in)
	if err != nil {
		return PreviewResult{}, err
	}
	res := PreviewResult{
		Total:     len(classified),
		MayChange: in.ScheduledAt != nil && in.Audience.Type != AudienceSelected,
	}
	query := strings.ToLower(recipientQuery)
	matched := []Recipient{}
	for _, c := range classified {
		switch {
		case c.SendMail:
			res.MailSend++
		case c.Reason == ReasonNoVerifiedEmail || c.Reason == ReasonSuppressed:
			res.MailUndeliverable++
		case c.Reason == ReasonOptedOut:
			res.MailOptedOut++
		}
		r := c.Recipient
		if strings.Contains(strings.ToLower(r.Username), query) || strings.Contains(strings.ToLower(r.Email), query) {
			matched = append(matched, r)
		}
	}
	slices.SortFunc(matched, func(a, b Recipient) int {
		return cmp.Or(cmp.Compare(a.Username, b.Username), cmp.Compare(a.Email, b.Email))
	})
	res.Recipients = matched[:min(len(matched), previewRecipientLimit)]
	return res, nil
}

// PreviewRender は、入力 in の送信で、送り先の利用者 userID に届くメールとお知らせを、差し込んだあとの形で返す。
// メールの本文には末尾の文を足す。userID の利用者が送り先にいないときは、欄 userId の 400 の *Error を返す。
func (s *Service) PreviewRender(ctx context.Context, in Input, userID uuid.UUID) (PreviewRendered, error) {
	classified, err := s.resolveInput(ctx, in)
	if err != nil {
		return PreviewRendered{}, err
	}
	i := slices.IndexFunc(classified, func(c Classified) bool { return c.Recipient.UserID == userID })
	if i < 0 {
		return PreviewRendered{}, invalidInput(map[string][]string{"userId": {msgPreviewUserNotInAudience}})
	}
	rcpt := classified[i].Recipient
	r := NewRenderer(s.deps.Catalog)
	var out PreviewRendered
	if in.Channel != ChannelNotice {
		out.Mail = &RenderedMail{
			Subject: r.Render(in.Mail.Subject, &rcpt),
			Body:    r.Render(in.Mail.Body, &rcpt) + MailFooter(in.Mail.Important, s.deps.FrontendBaseURL),
		}
	}
	if in.Channel != ChannelMail || in.NotifyUndeliverable {
		out.Notice = &RenderedNotice{Title: r.Render(in.Notice.Title, &rcpt), Body: r.Render(in.Notice.Body, &rcpt)}
	}
	return out, nil
}

// resolveInput は、入力 in を送信の作成と同じ決まりで確かめ、選んだ利用者がすべていることを確かめてから、
// 送り先の宛先ごとの判定を返す。
func (s *Service) resolveInput(ctx context.Context, in Input) ([]Classified, error) {
	if e := s.validateInput(in); e != nil {
		return nil, e
	}
	q := sqlcgen.New(s.deps.Pool)
	spec := AudienceSpec{Kind: in.Audience.Type, FilterKey: in.Audience.FilterKey, FilterValue: in.Audience.FilterValue}
	if in.Audience.Type == AudienceSelected {
		spec.SelectedUserIDs = uniqueIDs(in.Audience.UserIDs)
		if err := checkSelectedUsers(ctx, q, spec.SelectedUserIDs); err != nil {
			return nil, err
		}
	}
	important := in.Mail != nil && in.Mail.Important
	return Audience{Catalog: s.deps.Catalog}.Resolve(ctx, q, spec, important, in.Channel, in.NotifyUndeliverable)
}
