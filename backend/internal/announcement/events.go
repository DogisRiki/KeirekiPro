package announcement

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/sqs"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
)

// receiveWaitSeconds は、ReceiveMessage がメッセージを待つ秒数である。
const receiveWaitSeconds = 20

// receiveMaxMessages は、ReceiveMessage が1回に受け取るメッセージの数の上限である。
const receiveMaxMessages = 10

// queueRetryWait は、キューの URL が取れないときと、キューを読めないときに、取り直すまで待つ時間である。
const queueRetryWait = 5 * time.Minute

// deleteTimeout は、止める合図を受けたあとに、当てはめたメッセージを消すのを待つ時間である。
const deleteTimeout = 5 * time.Second

// recipientTag は、宛先の行の ID を入れる SES のメッセージのタグの名前である。
const recipientTag = "kp_recipient_id"

// ErrInvalidEvent は、SES の結果のメッセージを宛先の行に当てはめられないことを表す。
// JSON として読めない本文、タグの無い本文、知らない eventType の本文で返す。
var ErrInvalidEvent = errors.New("SES の結果のメッセージを読めない")

// QueueClient は、EventConsumer が使う SQS の3つの操作である。*sqs.Client が満たす。
type QueueClient interface {
	GetQueueUrl(ctx context.Context, in *sqs.GetQueueUrlInput, optFns ...func(*sqs.Options)) (*sqs.GetQueueUrlOutput, error)
	ReceiveMessage(ctx context.Context, in *sqs.ReceiveMessageInput, optFns ...func(*sqs.Options)) (*sqs.ReceiveMessageOutput, error)
	DeleteMessage(ctx context.Context, in *sqs.DeleteMessageInput, optFns ...func(*sqs.Options)) (*sqs.DeleteMessageOutput, error)
}

// *sqs.Client が QueueClient を満たすことを、組み立てのときに確かめる。
var _ QueueClient = (*sqs.Client)(nil)

// EventConsumer は、SQS のキューから SES の結果のイベントを読み、タグ kp_recipient_id の宛先の行に結果を当てはめる。
// すべてのタスクで動く。当てはめは何度しても同じ結果になるので、同じメッセージを2つのタスクが受け取ってもよい。
type EventConsumer struct {
	deps Deps
	// retryWait は、キューの URL が取れないときと、キューを読めないときに、取り直すまで待つ時間である。
	retryWait time.Duration
}

// NewEventConsumer は、Service s の部品の束を使う EventConsumer を作る。行に書く時刻は、部品の束の Now から取る。
func NewEventConsumer(s *Service) *EventConsumer {
	return &EventConsumer{deps: s.deps, retryWait: queueRetryWait}
}

// sesEvent は、EventBridge のイベントのうち、EventConsumer が読む欄である。detail が SES のイベントである。
type sesEvent struct {
	Detail struct {
		EventType string `json:"eventType"`
		Mail      struct {
			Destination []string            `json:"destination"`
			Tags        map[string][]string `json:"tags"`
		} `json:"mail"`
		Bounce struct {
			BounceType string `json:"bounceType"`
		} `json:"bounce"`
	} `json:"detail"`
}

// Apply は、1つのメッセージの本文 body を宛先の行に当てはめる。Delivery で delivered に、Bounce と Reject で failed にし、
// sending と pending と unknown の行だけを変える。Permanent の Bounce では、宛先の各メールアドレスを小文字にした
// SHA-256 の値を mail_suppressions に足す。当てはめた行が無くても、書き込みに成功すれば nil を返す。
// 読めない本文では ErrInvalidEvent を包んだ誤りを返し、行を変えない。
func (c *EventConsumer) Apply(ctx context.Context, body []byte) error {
	var ev sesEvent
	if err := json.Unmarshal(body, &ev); err != nil {
		return fmt.Errorf("%w: JSON として読めない: %w", ErrInvalidEvent, err)
	}
	tags := ev.Detail.Mail.Tags[recipientTag]
	if len(tags) == 0 {
		return fmt.Errorf("%w: タグ %s が無い", ErrInvalidEvent, recipientTag)
	}
	id, err := uuid.Parse(tags[0])
	if err != nil {
		return fmt.Errorf("%w: タグ %s が UUID でない", ErrInvalidEvent, recipientTag)
	}
	var status MailStatus
	switch ev.Detail.EventType {
	case "Delivery":
		status = MailDelivered
	case "Bounce", "Reject":
		status = MailFailed
	default:
		return fmt.Errorf("%w: 知らない eventType %q", ErrInvalidEvent, ev.Detail.EventType)
	}
	permanent := ev.Detail.EventType == "Bounce" && ev.Detail.Bounce.BounceType == "Permanent"
	now := toTimestamp(c.deps.Now())
	return pgx.BeginFunc(ctx, c.deps.Pool, func(tx pgx.Tx) error {
		q := sqlcgen.New(tx)
		if _, err := q.ApplyRecipientEvent(ctx, sqlcgen.ApplyRecipientEventParams{
			MailStatus: pgtype.Text{String: string(status), Valid: true}, Now: now, ID: pgtype.UUID{Bytes: id, Valid: true},
		}); err != nil {
			return fmt.Errorf("宛先の行に結果を当てはめられない: %w", err)
		}
		if !permanent {
			return nil
		}
		for _, email := range ev.Detail.Mail.Destination {
			h := emailSHA256(email)
			if err := q.InsertMailSuppression(ctx, sqlcgen.InsertMailSuppressionParams{EmailSha256: h[:], Now: now}); err != nil {
				return fmt.Errorf("届かないメールアドレスを記録できない: %w", err)
			}
		}
		return nil
	})
}

// Run は、ctx が終わるまで、キューからメッセージを待ち時間20秒・最大10件で受け取り、1件ずつ当てはめ、
// 書き込みに成功したメッセージを消す。キューの名前が空なら何もせずに戻る。
// キューの URL が取れないときと、キューを読めないときは、ERROR のログを書き、5分ごとに取り直す。
// ctx が終わると受け取り待ちを打ち切り、受け取ったメッセージを当てはめ終えてから戻る。
func (c *EventConsumer) Run(ctx context.Context) {
	name := c.deps.Settings.EventsQueueName
	if name == "" || c.deps.Queue == nil {
		return
	}
	var url string
	for ctx.Err() == nil {
		if url == "" {
			out, err := c.deps.Queue.GetQueueUrl(ctx, &sqs.GetQueueUrlInput{QueueName: aws.String(name)})
			if err != nil {
				c.fail(ctx, "announcement_events_queue_url_failed", err)
				continue
			}
			url = aws.ToString(out.QueueUrl)
		}
		out, err := c.deps.Queue.ReceiveMessage(ctx, &sqs.ReceiveMessageInput{
			QueueUrl: aws.String(url), MaxNumberOfMessages: receiveMaxMessages, WaitTimeSeconds: receiveWaitSeconds,
		})
		if err != nil {
			url = ""
			c.fail(ctx, "announcement_events_receive_failed", err)
			continue
		}
		busy := context.WithoutCancel(ctx)
		for _, m := range out.Messages {
			c.handle(busy, url, m.Body, m.ReceiptHandle)
		}
	}
}

// handle は、1つのメッセージを当てはめ、書き込みに成功したら消す。読めない本文は WARN の、データベースの誤りは
// ERROR のログに書き、消さない。消さなかったメッセージは、可視性タイムアウトが過ぎるとキューに戻る。
func (c *EventConsumer) handle(ctx context.Context, url string, body, receipt *string) {
	if err := c.Apply(ctx, []byte(aws.ToString(body))); err != nil {
		level := slog.LevelError
		if errors.Is(err, ErrInvalidEvent) {
			level = slog.LevelWarn
		}
		c.deps.Logger.LogAttrs(ctx, level, "announcement_event_apply_failed", logging.ErrorAttr(err, nil))
		return
	}
	dctx, cancel := context.WithTimeout(ctx, deleteTimeout)
	defer cancel()
	if _, err := c.deps.Queue.DeleteMessage(dctx, &sqs.DeleteMessageInput{QueueUrl: aws.String(url), ReceiptHandle: receipt}); err != nil {
		c.deps.Logger.LogAttrs(ctx, slog.LevelError, "announcement_event_delete_failed", logging.ErrorAttr(err, nil))
	}
}

// fail は、キューの誤り err を、ctx が終わっていなければ ERROR のログに書き、取り直すまで待つ。
func (c *EventConsumer) fail(ctx context.Context, msg string, err error) {
	if ctx.Err() != nil {
		return
	}
	c.deps.Logger.LogAttrs(ctx, slog.LevelError, msg, logging.ErrorAttr(err, nil))
	sleepUntil(ctx, time.Now().Add(c.retryWait))
}
