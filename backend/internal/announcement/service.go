// Package announcement は、管理者が送るメールとお知らせの処理を行う。
// 送信とテンプレートの読み書き、送り先の決定、メールを1通ずつ送る処理、SES の送った結果の当てはめ、
// 利用者のお知らせを受け持つ。このパッケージは HTTP の要求と応答を扱わない。HTTP の受け口は internal/httpapi が受け持つ。
package announcement

import (
	"log/slog"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

// Channel は、送る手段である。
type Channel string

const (
	// ChannelMail は、メールだけを送る送信である。
	ChannelMail Channel = "mail"
	// ChannelNotice は、お知らせだけを出す送信である。
	ChannelNotice Channel = "notice"
	// ChannelBoth は、メールとお知らせの両方の送信である。
	ChannelBoth Channel = "both"
)

// AudienceKind は、送り先の決め方である。
type AudienceKind string

const (
	// AudienceAll は、すべての利用者に送る決め方である。
	AudienceAll AudienceKind = "all"
	// AudienceSelected は、管理者が選んだ利用者に送る決め方である。
	AudienceSelected AudienceKind = "selected"
	// AudienceFilter は、Catalog の条件で絞った利用者に送る決め方である。
	AudienceFilter AudienceKind = "filter"
)

// Status は、送信の行の状態である。
type Status string

const (
	StatusScheduled Status = "scheduled"
	StatusSending   Status = "sending"
	StatusSent      Status = "sent"
	StatusCancelled Status = "cancelled"
)

// MailStatus は、宛先の行のメールの状態である。お知らせだけの送信の宛先の行では使わない。
type MailStatus string

const (
	MailQueued    MailStatus = "queued"
	MailSending   MailStatus = "sending"
	MailPending   MailStatus = "pending"
	MailDelivered MailStatus = "delivered"
	MailFailed    MailStatus = "failed"
	MailUnknown   MailStatus = "unknown"
	MailNotSent   MailStatus = "not_sent"
)

// NotSentReason は、宛先にメールを送らなかった理由である。
type NotSentReason string

const (
	// ReasonWithdrawn は、選んだ利用者が送る前に退会していたときである。
	ReasonWithdrawn NotSentReason = "withdrawn"
	// ReasonNoVerifiedEmail は、確認を済ませたメールアドレスが無いときである。
	ReasonNoVerifiedEmail NotSentReason = "no_verified_email"
	// ReasonSuppressed は、メールアドレスが届かないと分かっているときである。
	ReasonSuppressed NotSentReason = "suppressed"
	// ReasonOptedOut は、重要でない連絡で、利用者が受信を止めているときである。
	ReasonOptedOut NotSentReason = "opted_out"
)

// Recipient は、宛先の利用者である。差し込みの項目は、この値から宛先ごとの値を作る。
type Recipient struct {
	UserID   uuid.UUID
	Username string
	Email    string
}

// Deps は、Service が使う部品と設定の束である。
type Deps struct {
	// Pool は、データベースの接続の束である。sqlcgen の Queries とトランザクションに使う。
	Pool *pgxpool.Pool
	// Catalog は、用途、差し込みの項目、絞り込みの条件の一覧である。本番では DefaultCatalog() を渡す。
	Catalog Catalog
	// Mailer は、メールを1通送る部品である。
	Mailer Mailer
	// Now は、今の時刻を返す関数である。nil のとき、New は time.Now を使う。SQL の中では now() を使わず、この時刻を渡す。
	Now func() time.Time
	// Settings は、送る処理と結果の受け取りの設定である。
	Settings config.Announcement
	// FrontendBaseURL は、メールの末尾の文に書くユーザー設定の画面の URL の元である(設定 App.FrontendBaseURL の値)。
	FrontendBaseURL string
	// Logger は、Dispatcher と EventConsumer が誤りを書くログである。nil のとき、New は何も書かないログを使う。
	Logger *slog.Logger
	// Queue は、SES の送った結果が届く SQS のキューを読むクライアントである。EventConsumer が使う。
	Queue QueueClient
}

// Service は、管理者が送るメールとお知らせの処理の入口である。
type Service struct {
	deps Deps
	// wake は、Dispatcher を起こす合図である。容量を1にし、Service は合図を置けないときに捨てる。
	// 捨てても、Dispatcher は60秒ごとの処理で送り始める。
	wake chan struct{}
}

// New は、部品の束から Service を作る。時刻の関数を渡さなければ time.Now を、ログを渡さなければ何も書かないログを使う。
func New(d Deps) *Service {
	if d.Now == nil {
		d.Now = time.Now
	}
	if d.Logger == nil {
		d.Logger = slog.New(slog.DiscardHandler)
	}
	return &Service{deps: d, wake: make(chan struct{}, 1)}
}

// toUUIDs は、データベースから読んだ ID の並びを uuid.UUID の並びにする。
func toUUIDs(ids []pgtype.UUID) []uuid.UUID {
	out := make([]uuid.UUID, 0, len(ids))
	for _, id := range ids {
		out = append(out, uuid.UUID(id.Bytes))
	}
	return out
}
