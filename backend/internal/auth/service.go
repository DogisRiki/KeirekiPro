// Package auth は、ログインと登録とパスキーの操作の処理を行う。
// このパッケージは HTTP の要求と応答を扱わない。HTTP の受け口は internal/httpapi が受け持つ。
package auth

import (
	"context"
	"crypto/rand"
	"io/fs"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/aws/aws-sdk-go-v2/service/ses"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

const oidcHTTPTimeout = 10 * time.Second

// SESClient は、Service がメールを送るのに使う SES のクライアントである。
// *ses.Client がこのインタフェースを満たす。単体テストでは、偽の送り先に差し替える。
type SESClient interface {
	SendEmail(ctx context.Context, params *ses.SendEmailInput, optFns ...func(*ses.Options)) (*ses.SendEmailOutput, error)
}

// Deps は、Service が使う部品の束である。
type Deps struct {
	// Pool は、データベースの接続の束である。sqlcgen の Queries とトランザクションに使う。
	Pool *pgxpool.Pool
	// Redis は、要求をまたぐ記録を置く Redis のクライアントである。
	Redis redis.UniversalClient
	// SES は、メールを送る SES のクライアントである。
	SES SESClient
	// App と JWT と OIDC は、設定の値である。
	App  config.App
	JWT  config.JWT
	OIDC config.OIDC
	// MailTemplates は、メールのひな形のファイルを読む fs.FS である(backend.MailTemplates の結果)。
	MailTemplates fs.FS
	// HTTPClient は、Google と GitHub を呼び出す HTTP のクライアントである。
	// nil のとき、New は、打ち切りを10秒にしたクライアントを使う。
	HTTPClient *http.Client
	// Now は、今の時刻を返す関数である。nil のとき、New は time.Now を使う。
	Now func() time.Time
	// Random は、乱数でバイトの並びを埋める関数である。nil のとき、New は crypto/rand.Read を使う。
	Random func([]byte) (int, error)
	// Logger は、ログの書き手である。nil のとき、New は、どこにも書かない書き手を使う。
	Logger *slog.Logger
}

// Service は、認証の操作の処理の入口である。要求をまたいで覚える値をメモリに持たず、
// Redis とデータベースに置くか、署名して利用者のブラウザかメールに渡す。そのため、入れ替えの途中で古い版と新しい版が
// 同じ Redis とデータベースを使っても、利用者は版をまたいで手順を続けられる。メモリに持つのは、利用者ごとの順番待ちと、答えたあとに動かしている処理だけである。
type Service struct {
	deps  Deps
	turns *UserTurns
	// background は、要求に答えたあとも動く処理である。
	background               *sync.WaitGroup
	passwordResetMailTimeout time.Duration
}

// New は、部品の束から Service を作る。時刻と乱数と HTTP のクライアントを渡さなければ、本番の値を使う。
// ログの書き手を渡さなければ、ログを書かない。
func New(d Deps) *Service {
	if d.HTTPClient == nil {
		d.HTTPClient = &http.Client{Timeout: oidcHTTPTimeout}
	}
	if d.Now == nil {
		d.Now = time.Now
	}
	if d.Random == nil {
		d.Random = rand.Read
	}
	if d.Logger == nil {
		d.Logger = slog.New(slog.DiscardHandler)
	}
	return &Service{
		deps:                     d,
		turns:                    NewUserTurns(),
		background:               &sync.WaitGroup{},
		passwordResetMailTimeout: passwordResetMailTimeout,
	}
}

// Wait は、要求に答えたあとに動かしている処理が、すべて終わるまで待つ。
// 待っているあいだに新しい要求を受けないように、HTTP の受け口を止めてから呼ぶ。
func (s *Service) Wait() {
	s.background.Wait()
}
