package announcement

import (
	"context"
	"errors"
	"fmt"
	"strings"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/ses"
	"github.com/aws/aws-sdk-go-v2/service/ses/types"
)

// Tag は、SES のメッセージのタグの1件である。SES は、送った結果のイベントにタグを付けて返す。
type Tag struct {
	Name  string
	Value string
}

// Message は、Mailer が送る1通のメールである。本文は文字だけである。
type Message struct {
	// To は、宛先のメールアドレスである。
	To string
	// Subject は、件名である。
	Subject string
	// Body は、末尾の文を足した本文である。
	Body string
	// ConfigurationSetName は、SES の configuration set の名前である。空なら、configuration set もタグも付けない。
	ConfigurationSetName string
	// Tags は、送った結果を宛先の行に当てはめるためのタグ(kp_announcement_id と kp_recipient_id)である。
	Tags []Tag
}

// Mailer は、メールを1通送る部品である。送り直さず、SES の誤りを errors.go の5つの種類に分けて返す。
type Mailer interface {
	// Send は、m を送り、SES が付けたメッセージの ID を返す。
	Send(ctx context.Context, m Message) (messageID string, err error)
}

// mailCharset は、件名と本文の文字の符号である。
const mailCharset = "UTF-8"

// SESMailer は、SES の v1 の SendEmail で、文字だけの本文のメールを1通送る Mailer である。
type SESMailer struct {
	client *ses.Client
	from   string
}

// NewSESMailer は、client で、送り主を from にして送る SESMailer を作る。
func NewSESMailer(client *ses.Client, from string) *SESMailer {
	return &SESMailer{client: client, from: from}
}

// Send は、m を SES に1回だけ送り、SES が付けたメッセージの ID を返す。SDK の自動の送り直しは切る。
// configuration set の名前が空なら、configuration set もタグも付けない。SES の誤りは classifySESError で分けて返す。
func (s *SESMailer) Send(ctx context.Context, m Message) (string, error) {
	in := &ses.SendEmailInput{
		Source:      aws.String(s.from),
		Destination: &types.Destination{ToAddresses: []string{m.To}},
		Message: &types.Message{
			Subject: &types.Content{Data: aws.String(m.Subject), Charset: aws.String(mailCharset)},
			Body:    &types.Body{Text: &types.Content{Data: aws.String(m.Body), Charset: aws.String(mailCharset)}},
		},
	}
	if m.ConfigurationSetName != "" {
		in.ConfigurationSetName = aws.String(m.ConfigurationSetName)
		for _, t := range m.Tags {
			in.Tags = append(in.Tags, types.MessageTag{Name: aws.String(t.Name), Value: aws.String(t.Value)})
		}
	}
	out, err := s.client.SendEmail(ctx, in, func(o *ses.Options) { o.RetryMaxAttempts = 1 })
	if err != nil {
		return "", classifySESError(err)
	}
	return aws.ToString(out.MessageId), nil
}

// classifySESError は、SES の誤りを、errors.go の5つの種類のどれかで包む。速さの上限と1日の上限は Throttling の文で
// 見分け、宛先だけを断る誤りと、どの宛先にも送れない誤り(ほかの 4xx を含む)を分ける。5xx と、答えの無い誤り
// (時間切れ、通信の誤り)は、SES がメールを受け取ったかが分からないので ErrResultUnknown で包む。
func classifySESError(err error) error {
	kind := ErrResultUnknown
	var api interface {
		ErrorCode() string
		ErrorMessage() string
	}
	var resp interface{ HTTPStatusCode() int }
	status := 0
	if errors.As(err, &resp) {
		status = resp.HTTPStatusCode()
	}
	if errors.As(err, &api) {
		switch code := api.ErrorCode(); {
		case code == "Throttling" && strings.Contains(api.ErrorMessage(), "Maximum sending rate exceeded"):
			kind = ErrRateExceeded
		case code == "Throttling" && strings.Contains(api.ErrorMessage(), "Daily message quota exceeded"):
			kind = ErrDailyQuotaExceeded
		case code == "MessageRejected" || code == "InvalidParameterValue":
			kind = ErrRecipientRejected
		case code == "ConfigurationSetDoesNotExist" || code == "MailFromDomainNotVerifiedException" ||
			code == "AccountSendingPausedException" || code == "ConfigurationSetSendingPausedException":
			kind = ErrSendBlocked
		case status >= 400 && status < 500:
			kind = ErrSendBlocked
		}
	}
	return fmt.Errorf("%w: %w", kind, err)
}
