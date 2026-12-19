package announcement

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/credentials"
	"github.com/aws/aws-sdk-go-v2/service/ses"
)

// sesAnswer は、偽の SES の受け口が返す答えである。
type sesAnswer struct {
	status int
	body   string
	delay  time.Duration
}

// fakeSES は、SES の SendEmail の要求を記録し、決めた答えを返す httptest の受け口である。
type fakeSES struct {
	mu       sync.Mutex
	requests []url.Values
	answer   sesAnswer
}

func (f *fakeSES) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	raw, _ := io.ReadAll(r.Body)
	form, _ := url.ParseQuery(string(raw))
	f.mu.Lock()
	f.requests = append(f.requests, form)
	a := f.answer
	f.mu.Unlock()
	if a.delay > 0 {
		select {
		case <-time.After(a.delay):
		case <-r.Context().Done():
			return
		}
	}
	w.Header().Set("Content-Type", "text/xml")
	w.WriteHeader(a.status)
	_, _ = io.WriteString(w, a.body)
}

func (f *fakeSES) Requests() []url.Values {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]url.Values(nil), f.requests...)
}

// sesOK は、SES が m-1 のメッセージの ID でメールを受け取った答えである。
var sesOK = sesAnswer{status: http.StatusOK, body: `<SendEmailResponse xmlns="http://ses.amazonaws.com/doc/2010-12-01/">` +
	`<SendEmailResult><MessageId>m-1</MessageId></SendEmailResult>` +
	`<ResponseMetadata><RequestId>r-1</RequestId></ResponseMetadata></SendEmailResponse>`}

// sesError は、SES が誤りの符号 code と文 message で断った答えである。
func sesError(status int, code, message string) sesAnswer {
	return sesAnswer{status: status, body: fmt.Sprintf(`<ErrorResponse xmlns="http://ses.amazonaws.com/doc/2010-12-01/">`+
		`<Error><Type>Sender</Type><Code>%s</Code><Message>%s</Message></Error><RequestId>r-1</RequestId></ErrorResponse>`, code, message)}
}

// newTestSESMailer は、偽の SES の受け口に向けた SES のクライアントで、送り主を from@example.com にした SESMailer を作る。
// クライアントは、SDK の既定の送り直しの設定のままにする。
func newTestSESMailer(t *testing.T, answer sesAnswer) (*SESMailer, *fakeSES) {
	t.Helper()
	f := &fakeSES{answer: answer}
	srv := httptest.NewServer(f)
	t.Cleanup(srv.Close)
	client := ses.New(ses.Options{
		Region:       "ap-northeast-1",
		BaseEndpoint: aws.String(srv.URL),
		Credentials:  credentials.NewStaticCredentialsProvider("test", "test", ""),
		HTTPClient:   srv.Client(),
	})
	return NewSESMailer(client, "from@example.com"), f
}

var testMessage = Message{
	To: "to@example.com", Subject: "件名", Body: "本文です。",
	ConfigurationSetName: "test-config-set",
	Tags:                 []Tag{{Name: "kp_announcement_id", Value: "a-1"}, {Name: "kp_recipient_id", Value: "r-1"}},
}

// SESMailer が、文字だけの本文で1回だけ SES を呼び、SES の誤りを5つの種類に分けることを確かめる。
func TestSESMailer(t *testing.T) {
	t.Run("本文を Text だけで送る", func(t *testing.T) {
		m, f := newTestSESMailer(t, sesOK)
		id, err := m.Send(t.Context(), testMessage)
		if err != nil || id != "m-1" {
			t.Fatalf("Send = (%q, %v), want (m-1, nil)", id, err)
		}
		reqs := f.Requests()
		if len(reqs) != 1 {
			t.Fatalf("SES を呼んだ数 = %d, want 1", len(reqs))
		}
		got := reqs[0]
		for key, want := range map[string]string{
			"Action":                           "SendEmail",
			"Source":                           "from@example.com",
			"Destination.ToAddresses.member.1": "to@example.com",
			"Message.Subject.Data":             "件名",
			"Message.Body.Text.Data":           "本文です。",
			"ConfigurationSetName":             "test-config-set",
			"Tags.member.1.Name":               "kp_announcement_id",
			"Tags.member.1.Value":              "a-1",
			"Tags.member.2.Name":               "kp_recipient_id",
			"Tags.member.2.Value":              "r-1",
		} {
			if got.Get(key) != want {
				t.Errorf("要求の %s = %q, want %q", key, got.Get(key), want)
			}
		}
		for key := range got {
			if strings.HasPrefix(key, "Message.Body.Html") {
				t.Errorf("要求に HTML の本文 %s がある", key)
			}
		}
	})

	t.Run("configuration set の名前が空ならタグを付けない", func(t *testing.T) {
		m, f := newTestSESMailer(t, sesOK)
		msg := testMessage
		msg.ConfigurationSetName = ""
		if _, err := m.Send(t.Context(), msg); err != nil {
			t.Fatalf("Send: %v", err)
		}
		got := f.Requests()[0]
		for key := range got {
			if key == "ConfigurationSetName" || strings.HasPrefix(key, "Tags") {
				t.Errorf("要求に %s = %q がある", key, got.Get(key))
			}
		}
	})

	t.Run("SES を1回だけ呼び、送り直さない", func(t *testing.T) {
		for _, a := range []sesAnswer{
			sesError(http.StatusInternalServerError, "InternalFailure", "internal error"),
			sesError(http.StatusBadRequest, "Throttling", "Maximum sending rate exceeded."),
		} {
			m, f := newTestSESMailer(t, a)
			if _, err := m.Send(t.Context(), testMessage); err == nil {
				t.Fatalf("Send の誤り = nil, want 誤り")
			}
			if n := len(f.Requests()); n != 1 {
				t.Errorf("%d の答えで SES を呼んだ数 = %d, want 1", a.status, n)
			}
		}
	})

	t.Run("時間切れと 5xx を結果の分からない誤りとして返す", func(t *testing.T) {
		m, _ := newTestSESMailer(t, sesError(http.StatusServiceUnavailable, "ServiceUnavailable", "unavailable"))
		if _, err := m.Send(t.Context(), testMessage); !errors.Is(err, ErrResultUnknown) {
			t.Errorf("5xx の誤り = %v, want %v", err, ErrResultUnknown)
		}
		m, _ = newTestSESMailer(t, sesAnswer{status: http.StatusOK, body: sesOK.body, delay: 5 * time.Second})
		ctx, cancel := context.WithTimeout(t.Context(), 200*time.Millisecond)
		defer cancel()
		if _, err := m.Send(ctx, testMessage); !errors.Is(err, ErrResultUnknown) {
			t.Errorf("時間切れの誤り = %v, want %v", err, ErrResultUnknown)
		}
	})

	t.Run("速さの上限と1日の上限と MessageRejected と configuration set が無いことをそれぞれの種類に分ける", func(t *testing.T) {
		for _, tc := range []struct {
			answer sesAnswer
			want   error
		}{
			{sesError(http.StatusBadRequest, "Throttling", "Maximum sending rate exceeded."), ErrRateExceeded},
			{sesError(http.StatusBadRequest, "Throttling", "Daily message quota exceeded."), ErrDailyQuotaExceeded},
			{sesError(http.StatusBadRequest, "MessageRejected", "Email address is not verified."), ErrRecipientRejected},
			{sesError(http.StatusBadRequest, "InvalidParameterValue", "Missing final '@domain'"), ErrRecipientRejected},
			{sesError(http.StatusBadRequest, "ConfigurationSetDoesNotExist", "Configuration set does not exist."), ErrSendBlocked},
			{sesError(http.StatusBadRequest, "MailFromDomainNotVerifiedException", "not verified"), ErrSendBlocked},
			{sesError(http.StatusBadRequest, "AccountSendingPausedException", "paused"), ErrSendBlocked},
			{sesError(http.StatusBadRequest, "ConfigurationSetSendingPausedException", "paused"), ErrSendBlocked},
			{sesError(http.StatusForbidden, "AccessDenied", "not authorized"), ErrSendBlocked},
		} {
			m, _ := newTestSESMailer(t, tc.answer)
			_, err := m.Send(t.Context(), testMessage)
			for _, kind := range []error{ErrRateExceeded, ErrDailyQuotaExceeded, ErrRecipientRejected, ErrSendBlocked, ErrResultUnknown} {
				if errors.Is(err, kind) != (kind == tc.want) {
					t.Errorf("%s の誤り %v: errors.Is(%v) = %t", tc.answer.body, err, kind, kind != tc.want)
				}
			}
		}
	})
}
