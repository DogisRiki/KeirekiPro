package announcement

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/sqs"
	sqstypes "github.com/aws/aws-sdk-go-v2/service/sqs/types"
	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

// testQueueName と testQueueURL は、偽の SQS のキューの名前と URL である。
const (
	testQueueName = "test-ses-events"
	testQueueURL  = "https://sqs.ap-northeast-1.amazonaws.com/000000000000/test-ses-events"
)

// fakeQueue は、受けた要求を記録し、決めた答えを返す偽の SQS である。
type fakeQueue struct {
	mu sync.Mutex
	// urlErrs は、GetQueueUrl が呼ばれた順に返す誤りである。使い切ったあとは testQueueURL を返す。
	urlErrs []error
	// batches は、ReceiveMessage が呼ばれた順に返すメッセージである。使い切ったあとは、ctx が終わるまで待つ。
	batches [][]sqstypes.Message
	// onBatch は、ReceiveMessage がメッセージを返す直前に呼ぶ関数である。
	onBatch func()
	// idle は、ReceiveMessage が batches を使い切って待ち始めたときに閉じる。
	idle     chan struct{}
	urlCalls []string
	receives []sqs.ReceiveMessageInput
	deleted  []string
}

func newFakeQueue(batches ...[]sqstypes.Message) *fakeQueue {
	return &fakeQueue{batches: batches, idle: make(chan struct{})}
}

func (f *fakeQueue) GetQueueUrl(_ context.Context, in *sqs.GetQueueUrlInput, _ ...func(*sqs.Options)) (*sqs.GetQueueUrlOutput, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.urlCalls = append(f.urlCalls, aws.ToString(in.QueueName))
	if len(f.urlErrs) > 0 {
		err := f.urlErrs[0]
		f.urlErrs = f.urlErrs[1:]
		return nil, err
	}
	return &sqs.GetQueueUrlOutput{QueueUrl: aws.String(testQueueURL)}, nil
}

func (f *fakeQueue) ReceiveMessage(ctx context.Context, in *sqs.ReceiveMessageInput, _ ...func(*sqs.Options)) (*sqs.ReceiveMessageOutput, error) {
	f.mu.Lock()
	f.receives = append(f.receives, *in)
	if len(f.batches) > 0 {
		batch := f.batches[0]
		f.batches = f.batches[1:]
		onBatch := f.onBatch
		f.mu.Unlock()
		if onBatch != nil {
			onBatch()
		}
		return &sqs.ReceiveMessageOutput{Messages: batch}, nil
	}
	select {
	case <-f.idle:
	default:
		close(f.idle)
	}
	f.mu.Unlock()
	<-ctx.Done()
	return nil, ctx.Err()
}

func (f *fakeQueue) DeleteMessage(_ context.Context, in *sqs.DeleteMessageInput, _ ...func(*sqs.Options)) (*sqs.DeleteMessageOutput, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.deleted = append(f.deleted, aws.ToString(in.ReceiptHandle))
	return &sqs.DeleteMessageOutput{}, nil
}

// Deleted は、消されたメッセージの ReceiptHandle を、消された順に返す。
func (f *fakeQueue) Deleted() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return slices.Clone(f.deleted)
}

// sqsMessage は、ReceiptHandle が receipt で本文が body のメッセージを作る。
func sqsMessage(receipt string, body []byte) sqstypes.Message {
	return sqstypes.Message{ReceiptHandle: aws.String(receipt), Body: aws.String(string(body))}
}

// queueConsumer は、偽の SQS q と、ログ logs と、キューの名前 name で EventConsumer を作る。
func queueConsumer(q *fakeQueue, logs *bytes.Buffer, name string) *EventConsumer {
	c := NewEventConsumer(New(Deps{
		Pool: testPool, Catalog: testCatalog(), Now: fixedNow(eventAt), Queue: q,
		Settings: config.Announcement{EventsQueueName: name}, Logger: slog.New(slog.NewJSONHandler(logs, nil)),
	}))
	c.retryWait = 10 * time.Millisecond
	return c
}

// runUntilIdle は、c.Run を動かし、偽の SQS が返すメッセージを使い切って待ち始めたら止め、Run が戻るのを待つ。
func runUntilIdle(t *testing.T, c *EventConsumer, q *fakeQueue) {
	t.Helper()
	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan struct{})
	go func() {
		defer close(done)
		c.Run(ctx)
	}()
	select {
	case <-q.idle:
	case <-done:
	case <-time.After(10 * time.Second):
		t.Error("10秒のあいだに、偽の SQS のメッセージを使い切りません")
	}
	cancel()
	select {
	case <-done:
	case <-time.After(10 * time.Second):
		t.Fatal("止める合図から10秒のあいだに Run が戻りません")
	}
}

func TestEventConsumer_Run(t *testing.T) {
	t.Run("キューの名前が空なら動かない", func(t *testing.T) {
		q := newFakeQueue()
		var logs bytes.Buffer
		done := make(chan struct{})
		go func() {
			defer close(done)
			queueConsumer(q, &logs, "").Run(t.Context())
		}()
		select {
		case <-done:
		case <-time.After(5 * time.Second):
			t.Fatal("キューの名前が空なのに、Run が戻りません")
		}
		if len(q.urlCalls) != 0 || len(q.receives) != 0 {
			t.Errorf("SQS の呼び出し = GetQueueUrl %d 回 ReceiveMessage %d 回, want どちらも0回", len(q.urlCalls), len(q.receives))
		}
	})

	t.Run("書き込みに成功したメッセージだけを消す", func(t *testing.T) {
		rows := eventRows(t, MailPending)
		q := newFakeQueue([]sqstypes.Message{
			sqsMessage("delivered", sesEventBody(t, "Delivery", rows[0], "a@example.com", "")),
			sqsMessage("broken", []byte(`{"detail":`)),
			sqsMessage("no-row", sesEventBody(t, "Delivery", uuid.New(), "a@example.com", "")),
			sqsMessage("unknown-type", sesEventBody(t, "Open", rows[0], "a@example.com", "")),
		})
		var logs bytes.Buffer
		runUntilIdle(t, queueConsumer(q, &logs, testQueueName), q)

		if got, want := q.Deleted(), []string{"delivered", "no-row"}; !slices.Equal(got, want) {
			t.Errorf("消したメッセージ = %v, want %v", got, want)
		}
		if status, _, _ := mailRow(t, rows[0]); status != string(MailDelivered) {
			t.Errorf("宛先の行 = %s, want delivered", status)
		}
		if !slices.Equal(q.urlCalls, []string{testQueueName}) {
			t.Errorf("GetQueueUrl の名前 = %v, want [%s]", q.urlCalls, testQueueName)
		}
		for i, in := range q.receives {
			if aws.ToString(in.QueueUrl) != testQueueURL || in.MaxNumberOfMessages != 10 || in.WaitTimeSeconds != 20 {
				t.Errorf("%d 回目の ReceiveMessage = URL %s 最大 %d 件 待ち %d 秒, want %s と10件と20秒",
					i+1, aws.ToString(in.QueueUrl), in.MaxNumberOfMessages, in.WaitTimeSeconds, testQueueURL)
			}
		}
		if n := strings.Count(logs.String(), `"level":"WARN","msg":"announcement_event_apply_failed"`); n != 2 {
			t.Errorf("読めないメッセージの WARN のログ = %d 件, want 2件\n%s", n, logs.String())
		}
	})

	t.Run("キューの URL が取れないときは ERROR のログを書き、取り直す", func(t *testing.T) {
		rows := eventRows(t, MailPending)
		q := newFakeQueue([]sqstypes.Message{sqsMessage("delivered", sesEventBody(t, "Delivery", rows[0], "a@example.com", ""))})
		q.urlErrs = []error{errors.New("AWS.SimpleQueueService.NonExistentQueue")}
		var logs bytes.Buffer
		runUntilIdle(t, queueConsumer(q, &logs, testQueueName), q)

		if len(q.urlCalls) != 2 {
			t.Errorf("GetQueueUrl = %d 回, want 取り直して2回", len(q.urlCalls))
		}
		if !strings.Contains(logs.String(), `"level":"ERROR","msg":"announcement_events_queue_url_failed"`) {
			t.Errorf("ERROR のログがありません\n%s", logs.String())
		}
		if got := q.Deleted(); !slices.Equal(got, []string{"delivered"}) {
			t.Errorf("取り直したあとに消したメッセージ = %v, want [delivered]", got)
		}
	})

	t.Run("止める合図を受けても、受け取ったメッセージを当てはめて消してから止まる", func(t *testing.T) {
		rows := eventRows(t, MailPending, MailPending)
		q := newFakeQueue([]sqstypes.Message{
			sqsMessage("first", sesEventBody(t, "Delivery", rows[0], "a@example.com", "")),
			sqsMessage("second", sesEventBody(t, "Delivery", rows[1], "b@example.com", "")),
		})
		ctx, cancel := context.WithCancel(t.Context())
		q.onBatch = cancel
		var logs bytes.Buffer
		done := make(chan struct{})
		go func() {
			defer close(done)
			queueConsumer(q, &logs, testQueueName).Run(ctx)
		}()
		select {
		case <-done:
		case <-time.After(10 * time.Second):
			t.Fatal("止める合図から10秒のあいだに Run が戻りません")
		}
		if got := q.Deleted(); !slices.Equal(got, []string{"first", "second"}) {
			t.Errorf("消したメッセージ = %v, want [first second]", got)
		}
		for i, id := range rows {
			if status, _, _ := mailRow(t, id); status != string(MailDelivered) {
				t.Errorf("%d 件目の宛先の行 = %s, want delivered", i, status)
			}
		}
		if len(q.receives) != 1 {
			t.Errorf("ReceiveMessage = %d 回, want 止めたあとは呼ばずに1回", len(q.receives))
		}
	})
}
