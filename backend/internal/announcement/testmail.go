package announcement

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// テストのメールを送れないときの文言である。誤りは欄 testMail に入れる。
const (
	msgTestMailUnverified = "メールアドレスが確認されていないため、テストメールを送信できません。"
	msgTestMailSuppressed = "このメールアドレスにはメールが届かないため、テストメールを送信できません。"
)

// testMailSubjectPrefix は、テストのメールの件名の先頭に付ける文字である。
const testMailSubjectPrefix = "【テスト】"

// TestMailInput は、テストのメールの入力である。送り先の欄は持たない。宛先はログインしている管理者で決める。
type TestMailInput struct {
	// Purpose は、送信の用途の値である。
	Purpose string
	// Mail は、メールの件名と本文と重要な連絡かどうかである。
	Mail MailInput
}

// TestMail は、ログインしている管理者 adminID の確認を済ませたメールアドレスに、テストのメールを1通送る。
// 宛先は adminID で users を引いて決め、入力からは決めない。件名の先頭に「【テスト】」を付け、管理者の名前で差し込み、
// 本文に送信と同じ末尾の文を足す。受信の設定は見ない。configuration set もタグも付けず、送った記録も宛先の行も作らない。
// 入力が確認の決まりに外れたとき、確認を済ませたメールアドレスが無いとき、届かないと分かったメールアドレスのときは
// 400 の *Error を返す。SES の誤りは送り直さずにそのまま返す。
func (s *Service) TestMail(ctx context.Context, adminID uuid.UUID, in TestMailInput) error {
	mail := in.Mail
	if e := s.validateInput(Input{
		Channel:  ChannelMail,
		Purpose:  in.Purpose,
		Audience: AudienceInput{Type: AudienceSelected, UserIDs: []uuid.UUID{adminID}},
		Mail:     &mail,
	}); e != nil {
		return e
	}
	// 受信の設定を見ないので、重要な連絡として判定する。
	classified, err := Audience{Catalog: s.deps.Catalog}.Resolve(ctx, sqlcgen.New(s.deps.Pool),
		AudienceSpec{Kind: AudienceSelected, SelectedUserIDs: []uuid.UUID{adminID}}, true, ChannelMail, false)
	if err != nil {
		return err
	}
	if len(classified) != 1 {
		return errors.New("テストのメールの宛先の管理者が見つかりません")
	}
	c := classified[0]
	switch c.Reason {
	case "":
	case ReasonNoVerifiedEmail:
		return invalidInput(map[string][]string{"testMail": {msgTestMailUnverified}})
	case ReasonSuppressed:
		return invalidInput(map[string][]string{"testMail": {msgTestMailSuppressed}})
	default:
		return fmt.Errorf("テストのメールの宛先の管理者にメールを送れません: %s", c.Reason)
	}
	r := NewRenderer(s.deps.Catalog)
	_, err = s.deps.Mailer.Send(ctx, Message{
		To:      c.Recipient.Email,
		Subject: testMailSubjectPrefix + r.Render(mail.Subject, &c.Recipient),
		Body:    r.Render(mail.Body, &c.Recipient) + MailFooter(mail.Important, s.deps.FrontendBaseURL),
	})
	if err != nil {
		return fmt.Errorf("テストのメールを送れません: %w", err)
	}
	return nil
}
