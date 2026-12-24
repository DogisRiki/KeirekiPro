// Package contact は、利用者が問い合わせ先のアドレスに送ったメールを、所有者に転送する。
// メールは、SES が受け取って S3 に保存する。S3 は、保存したことを SQS のキューに知らせる。
package contact

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/url"
	"strings"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/s3"
	"github.com/aws/aws-sdk-go-v2/service/ses"
	sestypes "github.com/aws/aws-sdk-go-v2/service/ses/types"
	"github.com/aws/aws-sdk-go-v2/service/sqs"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
)

const (
	receiveWaitSeconds = 20
	// receiveMaxMessages を1にするのは、止める合図を受けたあとに、受け取ったメールを転送し終えるまでの時間を短くするためである。
	receiveMaxMessages = 1
	// queueRetryWait は、キューの URL が取れないときと、キューを読めないときに、取り直すまで待つ時間である。
	queueRetryWait = 5 * time.Minute
	// forwardTimeout は、1通の転送を待つ時間である。入口が止まるのを待つ90秒と、キューの可視性タイムアウトより短くする。
	forwardTimeout = 60 * time.Second
	deleteTimeout  = 5 * time.Second
)

// setupNoticeName は、受信ルールを作ったときに SES が保存先に置く、メールでないファイルの名前である。
const setupNoticeName = "AMAZON_SES_SETUP_NOTIFICATION"

var errInvalidEvent = errors.New("S3 の知らせを読めない")

// QueueClient は、Forwarder が使う SQS の操作である。*sqs.Client が満たす。
type QueueClient interface {
	GetQueueUrl(ctx context.Context, in *sqs.GetQueueUrlInput, optFns ...func(*sqs.Options)) (*sqs.GetQueueUrlOutput, error)
	ReceiveMessage(ctx context.Context, in *sqs.ReceiveMessageInput, optFns ...func(*sqs.Options)) (*sqs.ReceiveMessageOutput, error)
	DeleteMessage(ctx context.Context, in *sqs.DeleteMessageInput, optFns ...func(*sqs.Options)) (*sqs.DeleteMessageOutput, error)
}

// ObjectClient は、Forwarder が使う S3 の操作である。*s3.Client が満たす。
type ObjectClient interface {
	GetObject(ctx context.Context, in *s3.GetObjectInput, optFns ...func(*s3.Options)) (*s3.GetObjectOutput, error)
}

// MailClient は、Forwarder が使う SES の操作である。*ses.Client が満たす。
type MailClient interface {
	SendRawEmail(ctx context.Context, in *ses.SendRawEmailInput, optFns ...func(*ses.Options)) (*ses.SendRawEmailOutput, error)
}

// Deps は、Forwarder が使う部品と設定の束である。
type Deps struct {
	Queue   QueueClient
	Objects ObjectClient
	Mail    MailClient
	// Bucket は、SES が受け取ったメールを保存するバケットの名前である。
	Bucket string
	// From は、転送するメールの送り主のアドレスである。SES は、確かめ済みのドメインのアドレスからしか送れない。
	From     string
	Settings config.Contact
	Logger   *slog.Logger
}

// Forwarder は、キューから知らせを読み、保存されたメールを所有者に転送する。
type Forwarder struct {
	deps      Deps
	retryWait time.Duration
}

// NewForwarder は、部品の束から Forwarder を作る。
func NewForwarder(d Deps) *Forwarder {
	return &Forwarder{deps: d, retryWait: queueRetryWait}
}

// Run は、ctx が終わるまで、キューから知らせを1件ずつ受け取り、メールを転送できた知らせを消す。
// 転送できなかった知らせは消さない。キューは、5回受け取っても消されない知らせを DLQ に移す。
// キューの名前か転送先が空なら、何もせずに戻る。
func (f *Forwarder) Run(ctx context.Context) {
	if f.deps.Settings.QueueName == "" || f.deps.Settings.ForwardTo == "" {
		f.deps.Logger.LogAttrs(ctx, slog.LevelInfo, "contact_mail_forwarding_disabled")
		return
	}
	var queueURL string
	for ctx.Err() == nil {
		if queueURL == "" {
			out, err := f.deps.Queue.GetQueueUrl(ctx, &sqs.GetQueueUrlInput{QueueName: aws.String(f.deps.Settings.QueueName)})
			if err != nil {
				f.waitAfter(ctx, "contact_mail_queue_url_failed", err)
				continue
			}
			queueURL = aws.ToString(out.QueueUrl)
		}
		out, err := f.deps.Queue.ReceiveMessage(ctx, &sqs.ReceiveMessageInput{
			QueueUrl: aws.String(queueURL), MaxNumberOfMessages: receiveMaxMessages, WaitTimeSeconds: receiveWaitSeconds,
		})
		if err != nil {
			queueURL = ""
			f.waitAfter(ctx, "contact_mail_receive_failed", err)
			continue
		}
		busy := context.WithoutCancel(ctx)
		for _, m := range out.Messages {
			f.handle(busy, queueURL, aws.ToString(m.Body), m.ReceiptHandle)
		}
	}
}

func (f *Forwarder) waitAfter(ctx context.Context, event string, err error) {
	if ctx.Err() != nil {
		return
	}
	f.deps.Logger.LogAttrs(ctx, slog.LevelError, event, logging.ErrorAttr(err, nil))
	select {
	case <-ctx.Done():
	case <-time.After(f.retryWait):
	}
}

func (f *Forwarder) handle(ctx context.Context, queueURL, body string, receipt *string) {
	fctx, cancel := context.WithTimeout(ctx, forwardTimeout)
	defer cancel()
	if err := f.process(fctx, body); err != nil {
		f.deps.Logger.LogAttrs(ctx, slog.LevelError, "contact_mail_forward_failed", logging.ErrorAttr(err, nil))
		return
	}
	dctx, cancelDelete := context.WithTimeout(ctx, deleteTimeout)
	defer cancelDelete()
	if _, err := f.deps.Queue.DeleteMessage(dctx, &sqs.DeleteMessageInput{QueueUrl: aws.String(queueURL), ReceiptHandle: receipt}); err != nil {
		f.deps.Logger.LogAttrs(ctx, slog.LevelError, "contact_mail_delete_failed", logging.ErrorAttr(err, nil))
	}
}

type s3Event struct {
	// Event は、通知の設定を作ったときに S3 が送る、確かめの知らせだけにある。
	Event   string `json:"Event"`
	Records []struct {
		S3 struct {
			Object struct {
				Key string `json:"key"`
			} `json:"object"`
		} `json:"s3"`
	} `json:"Records"`
}

func (f *Forwarder) process(ctx context.Context, body string) error {
	var ev s3Event
	if err := json.Unmarshal([]byte(body), &ev); err != nil {
		return fmt.Errorf("%w: %w", errInvalidEvent, err)
	}
	if ev.Event == "s3:TestEvent" {
		return nil
	}
	if len(ev.Records) == 0 {
		return fmt.Errorf("%w: Records が無い", errInvalidEvent)
	}
	for _, r := range ev.Records {
		key, err := url.QueryUnescape(r.S3.Object.Key)
		if err != nil || key == "" {
			return fmt.Errorf("%w: 保存したメールの名前を読めない", errInvalidEvent)
		}
		if err := f.forward(ctx, key); err != nil {
			return err
		}
	}
	return nil
}

func (f *Forwarder) forward(ctx context.Context, key string) error {
	if strings.HasSuffix(key, setupNoticeName) {
		f.logSkipped(ctx, key, skipSetupNotice)
		return nil
	}
	raw, err := f.read(ctx, key)
	if err != nil {
		return err
	}
	m := parseMessage(raw)
	if reason := m.skip(); reason != skipNothing {
		f.logSkipped(ctx, key, reason)
		return nil
	}

	var data []byte
	tooLarge := len(raw) > maxMessageBytes
	if !tooLarge {
		data = m.forwarded(f.deps.From, f.deps.Settings.ForwardTo)
		tooLarge = len(data) > maxMessageBytes
	}
	if tooLarge {
		data = m.tooLargeNotice(f.deps.From, f.deps.Settings.ForwardTo, key)
	}
	if _, err := f.deps.Mail.SendRawEmail(ctx, &ses.SendRawEmailInput{
		Source:       aws.String(f.deps.From),
		Destinations: []string{f.deps.Settings.ForwardTo},
		RawMessage:   &sestypes.RawMessage{Data: data},
	}); err != nil {
		return sendError(err)
	}
	f.deps.Logger.LogAttrs(ctx, slog.LevelInfo, "contact_mail_forwarded", slog.String("key", key), slog.Bool("too_large", tooLarge))
	return nil
}

// read は、保存されたメールを、転送できる大きさの上限を1バイト超えるところまで読む。
// SES は40MBまでのメールを保存するので、全体を読むとメモリが足りなくなるおそれがある。
func (f *Forwarder) read(ctx context.Context, key string) ([]byte, error) {
	out, err := f.deps.Objects.GetObject(ctx, &s3.GetObjectInput{Bucket: aws.String(f.deps.Bucket), Key: aws.String(key)})
	if err != nil {
		return nil, fmt.Errorf("保存したメールを取り出せない: %w", err)
	}
	defer func() { _ = out.Body.Close() }()
	raw, err := io.ReadAll(io.LimitReader(out.Body, maxMessageBytes+1))
	if err != nil {
		return nil, fmt.Errorf("保存したメールを読めない: %w", err)
	}
	return raw, nil
}

func (f *Forwarder) logSkipped(ctx context.Context, key string, reason skipReason) {
	f.deps.Logger.LogAttrs(ctx, slog.LevelInfo, "contact_mail_skipped", slog.String("key", key), slog.String("reason", string(reason)))
}

// sendError は、SES の誤りを、誤りの種類の名前だけにする。SES の誤りの文にはメールアドレスが入ることがあり、
// メールアドレスはログに書けないためである。
func sendError(err error) error {
	var api interface{ ErrorCode() string }
	if errors.As(err, &api) {
		return fmt.Errorf("SES がメールを断った: %s", api.ErrorCode())
	}
	return fmt.Errorf("SES にメールを渡せない: %w", err)
}
