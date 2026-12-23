package auth

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// このファイルは、確認のメールと、パスワードの再設定のメールと、パスキーの再登録のメールと、アカウントがすでにあることを
// 知らせるメールと、メールアドレスを設定できないことを知らせるメールの、送信数の上限を扱う。5種類のメールは、宛先ごとにも
// 全体でも、合わせて数える。2段階認証の確認のコードと、登録の完了と、退会の完了と、パスキーの登録と削除を知らせるメールは、
// 数えず、上限に達していても送る。
//
// 宛先は、mailLimitAddress でそろえた形で数える。Redis には、次の3つのキーを置く。
//   - email-verification:rate:<宛先>: 同じ宛先へ1分に1通までの記録。"1" を60秒置く
//   - mail-send:address:<宛先>: 同じ宛先へ直前の1時間に送った数。1通を1つの要素にした、時刻の順の集合で置く
//   - mail-send:total: 全体で直前の1時間に送った数。置き方は、宛先ごとの数と同じにする

const (
	emailVerificationRateKeyPrefix = "email-verification:rate:"
	mailAddressCountKeyPrefix      = "mail-send:address:"
	mailTotalCountKey              = "mail-send:total"

	// mailSendInterval は、同じ宛先へ次のメールを送れるまでの間隔である。
	mailSendInterval = 60 * time.Second
	mailCountWindow  = time.Hour
	// mailAddressLimit と mailTotalLimit は、mailCountWindow のあいだに送れる、同じ宛先への数と、全体の数である。
	mailAddressLimit = 5
	mailTotalLimit   = 300
)

// mailLimitAddress は、送信数を数えるときの宛先の形を返す。大文字と小文字の違い、@ の前の「+」から後ろの違い、@ の前を囲む
// 「"」の有無、ドメインの書き方の違いだけの宛先を、同じ形にする。ほかの処理は、この形を使わない。
func mailLimitAddress(email string) string {
	local, domain := strings.ToLower(email), ""
	if at := strings.LastIndexByte(local, '@'); at >= 0 {
		local, domain = local[:at], local[at+1:]
	}
	local, _, _ = strings.Cut(strings.ReplaceAll(local, `"`, ""), "+")
	if ascii, err := storedIDNA.ToASCII(domain); err == nil {
		domain = ascii
	}
	return local + "@" + domain
}

// sendLimitedMail は、email 宛てのメールを1通数えてから、send でメールを送る。
//   - 全体の上限に達していれば、宛先ごとの上限に達しているかによらず、ログを書いて MessageMailBusy の誤りを返す
//   - 宛先ごとの上限に達していれば、send を呼ばずに、送り直しを求めた利用者に見せる文言を refusal に入れて返す
//   - send が誤りを返せば、届かなかったメールのために次のメールを待たせないよう、数えた1通を戻してから、その誤りを返す
//
// 送ったときは、空の refusal を返す。
func (s *Service) sendLimitedMail(ctx context.Context, email string, send func() error) (refusal string, err error) {
	c, refusal, err := s.countMail(ctx, email)
	if err != nil || refusal != "" {
		return refusal, err
	}
	return "", s.sendCountedMail(ctx, c, send)
}

// countedMail は、送信数に数えた1通である。address はそろえた宛先、member は数えた名前である。
type countedMail struct {
	address, member string
}

// countMail は、email 宛てのメールを、全体と宛先ごとの送信数に1通数える。上限に達しているときの動きは sendLimitedMail のとおりで、
// そのときは数えない。
func (s *Service) countMail(ctx context.Context, email string) (c countedMail, refusal string, err error) {
	c = countedMail{address: mailLimitAddress(email), member: uuid.NewString()}
	ok, err := s.countInWindow(ctx, mailTotalCountKey, c.member, mailTotalLimit, mailCountWindow)
	if err != nil {
		return countedMail{}, "", err
	}
	if !ok {
		s.deps.Logger.LogAttrs(ctx, slog.LevelWarn, "mail_total_limit_reached", slog.Int("limit", mailTotalLimit))
		return countedMail{}, "", errBusiness(MessageMailBusy)
	}
	refusal, err = s.acquireMailAddress(ctx, c.address, c.member)
	if err != nil || refusal != "" {
		return countedMail{}, refusal, errors.Join(err, s.uncountInWindow(ctx, mailTotalCountKey, c.member))
	}
	return c, "", nil
}

// sendCountedMail は、countMail で数えた1通 c を send で送る。send が誤りを返せば、数えた1通を戻してから、その誤りを返す。
func (s *Service) sendCountedMail(ctx context.Context, c countedMail, send func() error) error {
	if err := send(); err != nil {
		return errors.Join(err,
			s.uncountInWindow(ctx, mailTotalCountKey, c.member),
			s.uncountInWindow(ctx, mailAddressCountKeyPrefix+c.address, c.member),
			s.releaseMailInterval(ctx, c.address))
	}
	return nil
}

// acquireMailAddress は、そろえた宛先 address へ送る1通を、member の名前で数える。上限に達していれば、数えずに、
// 送り直しを求めた利用者に見せる文言を返す。
func (s *Service) acquireMailAddress(ctx context.Context, address, member string) (refusal string, err error) {
	key := mailAddressCountKeyPrefix + address
	ok, err := s.countInWindow(ctx, key, member, mailAddressLimit, mailCountWindow)
	if err != nil {
		return "", err
	}
	if !ok {
		return MessageMailAddressLimited, nil
	}
	ok, err = s.setTextNX(ctx, emailVerificationRateKeyPrefix+address, "1", mailSendInterval)
	if err != nil {
		return "", errors.Join(err, s.uncountInWindow(ctx, key, member))
	}
	if !ok {
		return MessageResendRateLimited, s.uncountInWindow(ctx, key, member)
	}
	return "", nil
}

func (s *Service) releaseMailInterval(ctx context.Context, address string) error {
	return s.deleteKey(ctx, emailVerificationRateKeyPrefix+address)
}

// countInWindow は、直前の window のあいだに key に数えた数が limit より少ないときだけ、member の名前で1つ数える。
// 数えたら真を返す。
func (s *Service) countInWindow(ctx context.Context, key, member string, limit int, window time.Duration) (bool, error) {
	n, err := redisstore.CountInWindow.Run(ctx, s.deps.Redis, []string{key}, limit, window.Milliseconds(), member).Int()
	if err != nil {
		return false, fmt.Errorf("auth: Redis に送信数を数えられない: %w", err)
	}
	return n == 1, nil
}

func (s *Service) uncountInWindow(ctx context.Context, key, member string) error {
	if err := s.deps.Redis.ZRem(ctx, key, member).Err(); err != nil {
		return fmt.Errorf("auth: Redis の送信数を戻せない: %w", err)
	}
	return nil
}
