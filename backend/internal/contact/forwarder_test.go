package contact

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"mime"
	"net/mail"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go-v2/aws"
	"github.com/aws/aws-sdk-go-v2/service/s3"
	"github.com/aws/aws-sdk-go-v2/service/ses"
	"github.com/aws/aws-sdk-go-v2/service/sqs"
	sqstypes "github.com/aws/aws-sdk-go-v2/service/sqs/types"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

const (
	testFrom   = "info@example.com"
	testOwner  = "owner@example.net"
	testSender = "taro@example.org"
	// 日本の携帯電話会社の古いアドレスには、@ の前に点が続くものや、@ の直前が点のものがある。
	// どちらもメールの決まりに反するので、net/mail は読めない。返信の宛先に書くときは、@ の前を引用符で囲む
	dottedSender = "taro..yamada@example.org"
	dottedReply  = `"taro..yamada"@example.org`
	testBucket   = "test-bucket"
	testQueue    = "test-contact"
	testURL      = "https://sqs.example/test-contact"
)

type fakeQueue struct {
	mu       sync.Mutex
	urlErrs  []error
	bodies   []string
	onBatch  func()
	idle     chan struct{}
	names    []string
	receives []sqs.ReceiveMessageInput
	deleted  []string
}

func (f *fakeQueue) GetQueueUrl(_ context.Context, in *sqs.GetQueueUrlInput, _ ...func(*sqs.Options)) (*sqs.GetQueueUrlOutput, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.names = append(f.names, aws.ToString(in.QueueName))
	if len(f.urlErrs) > 0 {
		err := f.urlErrs[0]
		f.urlErrs = f.urlErrs[1:]
		return nil, err
	}
	return &sqs.GetQueueUrlOutput{QueueUrl: aws.String(testURL)}, nil
}

// ReceiveMessage は、bodies を1件ずつ返す。受け取りの印は、何件目かを表す数字である。使い切ったあとは ctx が終わるまで待つ。
func (f *fakeQueue) ReceiveMessage(ctx context.Context, in *sqs.ReceiveMessageInput, _ ...func(*sqs.Options)) (*sqs.ReceiveMessageOutput, error) {
	f.mu.Lock()
	n := len(f.receives)
	f.receives = append(f.receives, *in)
	if n < len(f.bodies) {
		body := f.bodies[n]
		f.mu.Unlock()
		if f.onBatch != nil {
			f.onBatch()
		}
		return &sqs.ReceiveMessageOutput{Messages: []sqstypes.Message{
			{Body: aws.String(body), ReceiptHandle: aws.String(fmt.Sprint(n))},
		}}, nil
	}
	if n == len(f.bodies) {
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

type fakeObjects map[string][]byte

func (f fakeObjects) GetObject(_ context.Context, in *s3.GetObjectInput, _ ...func(*s3.Options)) (*s3.GetObjectOutput, error) {
	data, ok := f[aws.ToString(in.Bucket)+"/"+aws.ToString(in.Key)]
	if !ok {
		return nil, errors.New("NoSuchKey")
	}
	return &s3.GetObjectOutput{Body: io.NopCloser(bytes.NewReader(data))}, nil
}

type fakeMail struct {
	err  error
	sent []ses.SendRawEmailInput
}

func (f *fakeMail) SendRawEmail(ctx context.Context, in *ses.SendRawEmailInput, _ ...func(*ses.Options)) (*ses.SendRawEmailOutput, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if f.err != nil {
		return nil, f.err
	}
	f.sent = append(f.sent, *in)
	return &ses.SendRawEmailOutput{MessageId: aws.String("m-1")}, nil
}

type rejected struct{}

func (rejected) Error() string {
	return "MessageRejected: Email address is not verified: " + testOwner
}
func (rejected) ErrorCode() string { return "MessageRejected" }

type rig struct {
	queue   *fakeQueue
	objects fakeObjects
	mail    *fakeMail
	logs    bytes.Buffer
	f       *Forwarder
}

// newRig は、mails を保存した S3 と、その知らせが順に入ったキューで動く Forwarder を作る。
func newRig(mails ...string) *rig {
	r := &rig{queue: &fakeQueue{idle: make(chan struct{})}, objects: fakeObjects{}, mail: &fakeMail{}}
	for i, m := range mails {
		key := fmt.Sprintf("contact-mail/m%d", i)
		r.objects[testBucket+"/"+key] = []byte(m)
		r.queue.bodies = append(r.queue.bodies, notice(key))
	}
	r.f = NewForwarder(Deps{
		Queue: r.queue, Objects: r.objects, Mail: r.mail, Bucket: testBucket, From: testFrom,
		Settings: config.Contact{QueueName: testQueue, ForwardTo: testOwner},
		Logger:   slog.New(slog.NewJSONHandler(&r.logs, nil)),
	})
	r.f.retryWait = 10 * time.Millisecond
	return r
}

func notice(key string) string {
	return `{"Records":[{"eventName":"ObjectCreated:Put","s3":{"bucket":{"name":"` + testBucket + `"},"object":{"key":"` + key + `","size":1}}}]}`
}

func (r *rig) run(t *testing.T) {
	t.Helper()
	ctx, cancel := context.WithCancel(t.Context())
	done := make(chan struct{})
	go func() {
		defer close(done)
		r.f.Run(ctx)
	}()
	select {
	case <-r.queue.idle:
	case <-done:
	case <-time.After(10 * time.Second):
		t.Error("10秒のあいだに、偽の SQS の知らせを使い切りません")
	}
	cancel()
	select {
	case <-done:
	case <-time.After(10 * time.Second):
		t.Fatal("止める合図から10秒のあいだに Run が戻りません")
	}
}

func (r *rig) only(t *testing.T) *mail.Message {
	t.Helper()
	r.run(t)
	if len(r.mail.sent) != 1 {
		t.Fatalf("送ったメール = %d 通, want 1通\n%s", len(r.mail.sent), r.logs.String())
	}
	in := r.mail.sent[0]
	if aws.ToString(in.Source) != testFrom || !slices.Equal(in.Destinations, []string{testOwner}) {
		t.Errorf("送り主と宛先 = %s %v, want %s [%s]", aws.ToString(in.Source), in.Destinations, testFrom, testOwner)
	}
	m, err := mail.ReadMessage(bytes.NewReader(in.RawMessage.Data))
	if err != nil {
		t.Fatalf("送ったメールを読めません: %v", err)
	}
	return m
}

func lines(l ...string) string { return strings.Join(l, "\r\n") }

// received は、SES が保存する形のメールである。SES は、判定のヘッダを、送った人のヘッダより前に足す。
func received(headers, body string) string {
	return lines("Return-Path: <"+testSender+">", "Received: from mail.example.org by inbound-smtp.example",
		"X-SES-Spam-Verdict: PASS", "X-SES-Virus-Verdict: PASS", headers, "", body)
}

func plain(from string) string {
	return received(lines("From: "+from, "To: "+testFrom, "Subject: question", "Content-Type: text/plain"), "hello")
}

func TestForwarder_KeepsSubjectBodyAndAttachment(t *testing.T) {
	const body = "--b\r\nContent-Type: text/plain\r\n\r\nhello\r\n--b\r\nContent-Disposition: attachment; filename=a.pdf\r\n\r\n%PDF\r\n--b--\r\n"
	const subject = "=?UTF-8?B?44GK5ZWP44GE5ZCI44KP44Gb?="
	r := newRig(received(lines("DKIM-Signature: v=1; d=example.org", "From: Taro <"+testSender+">", "To: "+testFrom, "Cc: other@example.org",
		"Bcc: hidden@example.org", "Subject: "+subject, "MIME-Version: 1.0", "Content-Type: multipart/mixed;", "\tboundary=b"), body))
	m := r.only(t)

	if got := m.Header.Get("Subject"); got != subject {
		t.Errorf("Subject = %q, want %q", got, subject)
	}
	if _, params, err := mime.ParseMediaType(m.Header.Get("Content-Type")); err != nil || params["boundary"] != "b" {
		t.Errorf("Content-Type = %q", m.Header.Get("Content-Type"))
	}
	if got, _ := io.ReadAll(m.Body); string(got) != body {
		t.Errorf("本文 = %q, want %q", got, body)
	}
	if got := m.Header.Get("To"); got != "<"+testOwner+">" {
		t.Errorf("To = %q", got)
	}
	for _, name := range []string{"DKIM-Signature", "Return-Path", "Received", "Cc", "Bcc", "X-SES-Spam-Verdict"} {
		if m.Header.Get(name) != "" {
			t.Errorf("%s が残っています: %q", name, m.Header.Get(name))
		}
	}
	if !slices.Equal(r.queue.deleted, []string{"0"}) {
		t.Errorf("消した知らせ = %v, want [0]", r.queue.deleted)
	}
}

func TestForwarder_SenderAndReplyTo(t *testing.T) {
	long := strings.Repeat("あ", 300)
	for name, tc := range map[string]struct {
		headers   string
		wantName  string
		wantReply string
	}{
		"名前とアドレスを出す":              {"From: Taro <" + testSender + ">", "Taro (" + testSender + ")", testSender},
		"名前が無ければアドレスだけを出す":        {"From: " + testSender, testSender, testSender},
		"ISO-2022-JP の名前を読む":      {"From: =?ISO-2022-JP?B?GyRCOzNFRBsoQg==?= <" + testSender + ">", "山田 (" + testSender + ")", testSender},
		"Reply-To があれば返信の宛先にする":   {lines("From: Taro <"+testSender+">", "Reply-To: r@example.org"), "Taro (" + testSender + ")", "r@example.org"},
		"From を読めなければ送信元のアドレスを使う": {"From: broken", testSender, testSender},
		"@ の前に点が続くアドレスを読む":        {"From: Taro <" + dottedSender + ">", "Taro (" + dottedSender + ")", dottedReply},
		"@ の直前が点のアドレスを名前なしで読む":    {"From: taro.@example.org", "taro.@example.org", `"taro."@example.org`},
		"Reply-To の @ の前に点が続いても返信の宛先にする": {
			lines("From: Taro <"+testSender+">", "Reply-To: "+dottedSender), "Taro (" + testSender + ")", dottedReply,
		},
		"cp932 の名前を読む": {"From: =?cp932?B?jlKTYw==?= <" + testSender + ">", "山田 (" + testSender + ")", testSender},
		"知らない文字コードの名前は除き、From のアドレスを使う": {
			"From: =?x-unknown?B?jlKTYw==?= <other@example.org>", "other@example.org", "other@example.org",
		},
		"長い名前は縮める": {
			"From: " + mime.BEncoding.Encode("UTF-8", long) + " <" + testSender + ">",
			strings.Repeat("あ", maxNameRunes) + " (" + testSender + ")", testSender,
		},
		"名前に改行を入れてもヘッダは増えない": {
			"From: =?UTF-8?Q?a=0D=0ABcc=3A_x=40example.org?= <" + testSender + ">",
			"a\r\nBcc: x@example.org (" + testSender + ")", testSender,
		},
	} {
		t.Run(name, func(t *testing.T) {
			r := newRig(received(lines(tc.headers, "Subject: s"), "hello"))
			m := r.only(t)
			from, err := mail.ParseAddress(m.Header.Get("From"))
			if err != nil {
				t.Fatalf("From %q を読めません: %v", m.Header.Get("From"), err)
			}
			if from.Address != testFrom || from.Name != tc.wantName {
				t.Errorf("From = %q <%s>, want %q <%s>", from.Name, from.Address, tc.wantName, testFrom)
			}
			if got := m.Header.Get("Reply-To"); got != "<"+tc.wantReply+">" {
				t.Errorf("Reply-To = %q, want <%s>", got, tc.wantReply)
			}
			if m.Header.Get("Bcc") != "" {
				t.Errorf("Bcc が足されました: %q", m.Header.Get("Bcc"))
			}
			for line := range strings.SplitSeq(string(r.mail.sent[0].RawMessage.Data), "\r\n") {
				if len(line) > 998 {
					t.Errorf("1行が %d 文字あります", len(line))
				}
			}
		})
	}
}

func TestForwarder_UnknownSender(t *testing.T) {
	r := newRig(lines("X-SES-Spam-Verdict: PASS", "Subject: s", "", "hello"))
	m := r.only(t)
	from, err := mail.ParseAddress(m.Header.Get("From"))
	if err != nil || from.Name != unknownSenderName {
		t.Errorf("From = %v (%v), want %s", from, err, unknownSenderName)
	}
	if _, ok := m.Header["Reply-To"]; ok {
		t.Errorf("Reply-To = %q, want 無し", m.Header.Get("Reply-To"))
	}
}

func TestForwarder_Skips(t *testing.T) {
	const from = "From: Taro <" + testSender + ">"
	for name, tc := range map[string]struct {
		mail   string
		reason skipReason
	}{
		"迷惑メール":  {lines("X-SES-Spam-Verdict: FAIL", "X-SES-Virus-Verdict: PASS", from, "", "x"), skipSpam},
		"ウイルス入り": {lines("X-SES-Spam-Verdict: PASS", "X-SES-Virus-Verdict: FAIL", from, "", "x"), skipVirus},
		"送った人が合格の判定を付けている":  {lines("X-SES-Spam-Verdict: FAIL", from, "X-SES-Spam-Verdict: PASS", "", "x"), skipSpam},
		"返す先が空の通知":          {lines("Return-Path: <>", from, "", "x"), skipNotDelivered},
		"配送の結果の形の通知":        {received(lines(from, "Content-Type: multipart/report; report-type=delivery-status; boundary=b"), "x"), skipNotDelivered},
		"MAILER-DAEMON の通知": {plain("MAILER-DAEMON@example.org"), skipNotDelivered},
		"不在の自動返信":           {received(lines(from, "Auto-Submitted: auto-replied (vacation)"), "x"), skipAutoReply},
		"古い形の自動返信":          {received(lines(from, "Precedence: auto_reply"), "x"), skipAutoReply},
		"X-Autoreply の自動返信": {received(lines(from, "X-Autoreply: yes"), "x"), skipAutoReply},
	} {
		t.Run(name, func(t *testing.T) {
			r := newRig(tc.mail)
			r.run(t)
			if len(r.mail.sent) != 0 {
				t.Errorf("送ったメール = %d 通, want 0通", len(r.mail.sent))
			}
			if !slices.Equal(r.queue.deleted, []string{"0"}) {
				t.Errorf("消した知らせ = %v, want [0]", r.queue.deleted)
			}
			if !strings.Contains(r.logs.String(), `"reason":"`+string(tc.reason)+`"`) {
				t.Errorf("理由 %s のログがありません\n%s", tc.reason, r.logs.String())
			}
		})
	}
}

// 利用者のメールを間違って除くと問い合わせに気づけないので、除くものに似たメールを転送することを確かめる。
func TestForwarder_DoesNotSkipSimilarMail(t *testing.T) {
	const from = "From: Taro <" + testSender + ">"
	for name, mail := range map[string]string{
		"灰色の判定": lines("X-SES-Spam-Verdict: GRAY", "X-SES-Virus-Verdict: PROCESSING_FAILED", from, "", "x"),
		"送った人が不合格の判定を付けている": received(lines(from, "X-SES-Spam-Verdict: FAIL"), "x"),
		"人が送ったという値":         received(lines(from, "Auto-Submitted: no"), "x"),
		"崩れたヘッダの行":          received(lines("broken line", " folded", from), "x"),
	} {
		t.Run(name, func(t *testing.T) { newRig(mail).only(t) })
	}
}

func TestForwarder_TooLarge(t *testing.T) {
	fill := func(size int) string {
		head := plain("Taro <" + testSender + ">")
		return head + strings.Repeat("x", size-len(head))
	}
	for name, size := range map[string]int{
		"受け取ったメールが上限を超える": maxMessageBytes + 1,
		// SES が足したヘッダを外しても、差出人の書き換えで増えた分で上限を超える
		"書き換えたあとに上限を超える": maxMessageBytes,
	} {
		t.Run(name, func(t *testing.T) {
			raw := fill(size)
			if size == maxMessageBytes {
				raw = lines("From: Taro <"+testSender+">", "", "")
				raw += strings.Repeat("x", size-len(raw))
			}
			r := newRig(raw)
			m := r.only(t)
			if n := len(r.mail.sent[0].RawMessage.Data); n > 10_000 {
				t.Errorf("知らせのメール = %d バイト, 元の本文が入っています", n)
			}
			subject, err := new(mime.WordDecoder).DecodeHeader(m.Header.Get("Subject"))
			if err != nil || subject != "【KeirekiPro】転送できなかったメールのお知らせ" {
				t.Errorf("Subject = %q (%v)", subject, err)
			}
			if got := m.Header.Get("Reply-To"); got != "<"+testSender+">" {
				t.Errorf("Reply-To = %q", got)
			}
		})
	}

	t.Run("@ の前に点が続くアドレスの差出人を書く", func(t *testing.T) {
		head := plain("Taro <" + dottedSender + ">")
		r := newRig(head + strings.Repeat("x", maxMessageBytes+1-len(head)))
		body, err := io.ReadAll(base64.NewDecoder(base64.StdEncoding, r.only(t).Body))
		if err != nil {
			t.Fatalf("本文を読めません: %v", err)
		}
		if want := "差出人: Taro (" + dottedSender + ")"; !strings.Contains(string(body), want) {
			t.Errorf("本文に %q がありません\n%s", want, body)
		}
	})

	t.Run("差出人と件名と理由を書く", func(t *testing.T) {
		r := newRig(fill(maxMessageBytes + 1))
		body, err := io.ReadAll(base64.NewDecoder(base64.StdEncoding, r.only(t).Body))
		if err != nil {
			t.Fatalf("本文を読めません: %v", err)
		}
		for _, want := range []string{"10MBを超えているため転送できませんでした", "差出人: Taro (" + testSender + ")", "件名: question", "保存先: contact-mail/m0"} {
			if !strings.Contains(string(body), want) {
				t.Errorf("本文に %q がありません\n%s", want, body)
			}
		}
	})
	t.Run("上限ちょうどのメールは転送する", func(t *testing.T) {
		r := newRig(fill(maxMessageBytes))
		if got := r.only(t).Header.Get("Subject"); got != "question" {
			t.Errorf("Subject = %q, want question", got)
		}
	})
}

func TestForwarder_IgnoresNoticesWithoutMail(t *testing.T) {
	r := newRig()
	r.queue.bodies = []string{`{"Service":"Amazon S3","Event":"s3:TestEvent","Bucket":"b"}`, notice("contact-mail/AMAZON_SES_SETUP_NOTIFICATION")}
	r.run(t)
	if len(r.mail.sent) != 0 || !slices.Equal(r.queue.deleted, []string{"0", "1"}) {
		t.Errorf("送ったメール = %d 通, 消した知らせ = %v, want 0通と [0 1]", len(r.mail.sent), r.queue.deleted)
	}
}

func TestForwarder_KeepsNoticeOnFailure(t *testing.T) {
	t.Run("SES が断ったら知らせを残し、メールアドレスをログに書かない", func(t *testing.T) {
		r := newRig(plain(testSender))
		r.mail.err = rejected{}
		r.run(t)
		if len(r.queue.deleted) != 0 {
			t.Errorf("消した知らせ = %v, want 無し", r.queue.deleted)
		}
		logs := r.logs.String()
		if !strings.Contains(logs, "contact_mail_forward_failed") || !strings.Contains(logs, "MessageRejected") {
			t.Errorf("失敗のログがありません\n%s", logs)
		}
		if strings.Contains(logs, testOwner) || strings.Contains(logs, testSender) {
			t.Errorf("ログにメールアドレスがあります\n%s", logs)
		}
	})
	t.Run("メールを取り出せない知らせと読めない知らせを残し、次のメールを転送する", func(t *testing.T) {
		r := newRig(plain(testSender))
		r.queue.bodies = append([]string{notice("contact-mail/none"), `{"Records":`, `{}`, notice("%zz")}, r.queue.bodies...)
		r.only(t)
		if !slices.Equal(r.queue.deleted, []string{"4"}) {
			t.Errorf("消した知らせ = %v, want [4]", r.queue.deleted)
		}
	})
}

func TestForwarder_DecodesKey(t *testing.T) {
	r := newRig()
	r.objects[testBucket+"/contact-mail/a b"] = []byte(plain(testSender))
	r.queue.bodies = []string{notice("contact-mail%2Fa+b")}
	r.only(t)
}

func TestForwarder_Run(t *testing.T) {
	t.Run("キューの名前か転送先が空なら動かない", func(t *testing.T) {
		for _, s := range []config.Contact{{QueueName: testQueue}, {ForwardTo: testOwner}} {
			r := newRig(plain(testSender))
			r.f.deps.Settings = s
			r.run(t)
			if len(r.queue.names) != 0 {
				t.Errorf("設定 %+v で SQS を呼びました", s)
			}
		}
	})
	t.Run("キューの URL が取れないときは取り直す", func(t *testing.T) {
		r := newRig(plain(testSender))
		r.queue.urlErrs = []error{errors.New("NonExistentQueue")}
		r.only(t)
		if !slices.Equal(r.queue.names, []string{testQueue, testQueue}) {
			t.Errorf("GetQueueUrl の名前 = %v, want %s を2回", r.queue.names, testQueue)
		}
		if in := r.queue.receives[0]; aws.ToString(in.QueueUrl) != testURL || in.MaxNumberOfMessages != 1 || in.WaitTimeSeconds != 20 {
			t.Errorf("ReceiveMessage = %+v", in)
		}
	})
	t.Run("止める合図を受けても、受け取ったメールを転送してから止まる", func(t *testing.T) {
		r := newRig(plain(testSender), plain(testSender))
		ctx, cancel := context.WithCancel(t.Context())
		r.queue.onBatch = cancel
		done := make(chan struct{})
		go func() {
			defer close(done)
			r.f.Run(ctx)
		}()
		select {
		case <-done:
		case <-time.After(10 * time.Second):
			t.Fatal("止める合図から10秒のあいだに Run が戻りません")
		}
		if len(r.mail.sent) != 1 || !slices.Equal(r.queue.deleted, []string{"0"}) {
			t.Errorf("送ったメール = %d 通, 消した知らせ = %v, want 1通と [0]", len(r.mail.sent), r.queue.deleted)
		}
	})
}
