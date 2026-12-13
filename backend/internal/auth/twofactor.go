package auth

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
)

// このファイルは、2段階認証の確認のコードと途中の記録を発行し、照らし、Redis に読み書きする。
// 確認のコードは、キー 2fa:<利用者の ID> に、6桁の数字で置く。
// 途中の記録は、キー 2fa:challenge:<値> に、{"userId":"…","attempts":n} の JSON で置く。
// どちらも有効な時間は10分である。
//
// 途中の記録は、encoding/json で読み、読めない記録と、利用者の ID の無い記録は、見つからないとする。
//
// 途中の記録の値は、乱数の値と、ログインのときに照らしたパスワードのハッシュの照合用の値を、twoFactorSeparator で
// つないだ文字列である。確認のコードが合ったあとに、照合用の値で、パスワードが変わっていないかを確かめる。

const (
	twoFactorCodeKeyPrefix      = "2fa:"
	twoFactorChallengeKeyPrefix = "2fa:challenge:"
	// twoFactorLifetime は、確認のコードと途中の記録の有効な時間である。
	twoFactorLifetime = 10 * time.Minute
	// twoFactorMaxAttempts は、確認のコードを誤ってよい回数の上限である。
	twoFactorMaxAttempts = 5
	// twoFactorSeparator は、途中の記録の値の、乱数の値と照合用の値の間の字である。どちらの値も base64url なので、この字を含まない。
	twoFactorSeparator = "."
	// twoFactorPasswordLabel は、照合用の値を作るときに先頭に付ける文字列である。同じ鍵のほかの署名と重ならないようにする。
	twoFactorPasswordLabel = "2fa:password:"
)

// twoFactorChallenge は、途中の記録である。
type twoFactorChallenge struct {
	UserID   uuid.UUID `json:"userId"`
	Attempts int       `json:"attempts"`
}

// issueTwoFactor は、6桁の確認のコードを置き、途中の記録を置き、
// 確認のコードのメールを email へ送って、途中の記録の値を返す。メールを送れないときは、置いた値を残したまま誤りを返す。
// passwordHash には、ログインのときに照らしたパスワードのハッシュを渡す。
func (s *Service) issueTwoFactor(ctx context.Context, userID uuid.UUID, email, passwordHash string) (string, error) {
	code, err := randomCode(s.deps.Random)
	if err != nil {
		return "", err
	}
	if err := s.setText(ctx, twoFactorCodeKeyPrefix+userID.String(), code, twoFactorLifetime); err != nil {
		return "", err
	}
	random, err := randomToken(s.deps.Random)
	if err != nil {
		return "", err
	}
	token := random + twoFactorSeparator + s.twoFactorPasswordCheck(passwordHash)
	if err := s.putTwoFactorChallenge(ctx, token, twoFactorChallenge{UserID: userID}, twoFactorLifetime); err != nil {
		return "", err
	}
	if err := s.sendMail(ctx, email, twoFactorCodeMail(s.deps.App, code)); err != nil {
		return "", err
	}
	return token, nil
}

// twoFactorPasswordCheck は、パスワードのハッシュ passwordHash の照合用の値を作る。値は利用者の Cookie に入るので、
// ハッシュを推測する手掛かりにならないように、設定の鍵を使う HMAC-SHA256 の base64url にする。
func (s *Service) twoFactorPasswordCheck(passwordHash string) string {
	mac := hmac.New(sha256.New, []byte(s.deps.JWT.Secret))
	mac.Write([]byte(twoFactorPasswordLabel + passwordHash))
	return base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

// twoFactorPasswordUnchanged は、途中の記録の値 token を作ったときから、パスワードのハッシュが passwordHash のまま
// 変わっていないかを返す。token は、途中の記録が見つかった値に限る。照合用の値の無い token は、照合用の値を付けない
// 前の版が作った値なので、変わっていないとする。途中の記録は10分で消えるので、前の版の値は入れ替えのあとに残らない。
func (s *Service) twoFactorPasswordUnchanged(token, passwordHash string) bool {
	_, check, ok := strings.Cut(token, twoFactorSeparator)
	return !ok || hmac.Equal([]byte(check), []byte(s.twoFactorPasswordCheck(passwordHash)))
}

// checkTwoFactor は、途中の記録の値 token と確認のコード code を照らし、合えば途中の記録と確認のコードを消して、
// 利用者の ID を返す。断るときの文言は変えない。画面は、この文言をそのまま利用者に見せるためである。
func (s *Service) checkTwoFactor(ctx context.Context, token, code string) (uuid.UUID, error) {
	if !notBlank(token) {
		return uuid.Nil, errBusiness(MessageInvalidTwoFactorSession)
	}
	challenge, ok, err := s.findTwoFactorChallenge(ctx, token)
	if err != nil {
		return uuid.Nil, err
	}
	if !ok {
		return uuid.Nil, errBusiness(MessageInvalidTwoFactorSession)
	}
	challengeKey := twoFactorChallengeKeyPrefix + token
	codeKey := twoFactorCodeKeyPrefix + challenge.UserID.String()
	saved, ok, err := s.findTwoFactorCode(ctx, codeKey)
	if err != nil {
		return uuid.Nil, err
	}
	if !ok {
		if err := s.deleteKey(ctx, challengeKey); err != nil {
			return uuid.Nil, err
		}
		return uuid.Nil, errBusiness(MessageInvalidTwoFactorCode)
	}
	if saved != code {
		attempts, err := s.incrementTwoFactorAttempts(ctx, token)
		if err != nil {
			return uuid.Nil, err
		}
		if attempts >= twoFactorMaxAttempts {
			if err := s.deleteKey(ctx, challengeKey); err != nil {
				return uuid.Nil, err
			}
			if err := s.deleteKey(ctx, codeKey); err != nil {
				return uuid.Nil, err
			}
			return uuid.Nil, errBusiness(MessageTwoFactorAttemptsExceeded)
		}
		return uuid.Nil, errBusiness(MessageInvalidTwoFactorCode)
	}
	if err := s.deleteKey(ctx, challengeKey); err != nil {
		return uuid.Nil, err
	}
	if err := s.deleteKey(ctx, codeKey); err != nil {
		return uuid.Nil, err
	}
	return challenge.UserID, nil
}

// incrementTwoFactorAttempts は、途中の記録を読み直して回数を1つ増やし、
// 残りの有効な時間のまま置き直して、増やしたあとの回数を返す。残りの有効な時間が0以下なら10分にする。
// 途中の記録が無いときは、何も置かずに0を返す。
func (s *Service) incrementTwoFactorAttempts(ctx context.Context, token string) (int, error) {
	challenge, ok, err := s.findTwoFactorChallenge(ctx, token)
	if err != nil || !ok {
		return 0, err
	}
	challenge.Attempts++
	key := twoFactorChallengeKeyPrefix + token
	ttl, err := s.deps.Redis.TTL(ctx, key).Result()
	if err != nil {
		return 0, fmt.Errorf("auth: 2段階認証の途中の記録の有効な時間を読めない: %w", err)
	}
	if ttl <= 0 {
		ttl = twoFactorLifetime
	}
	if err := s.putTwoFactorChallenge(ctx, token, challenge, ttl); err != nil {
		return 0, err
	}
	return challenge.Attempts, nil
}

// putTwoFactorChallenge は、途中の記録を JSON にして置く。
func (s *Service) putTwoFactorChallenge(ctx context.Context, token string, c twoFactorChallenge, ttl time.Duration) error {
	return s.setRecord(ctx, twoFactorChallengeKeyPrefix+token, c, ttl)
}

// findTwoFactorChallenge は、途中の記録を読む。キーが無いときと、記録を JSON として読めないときと、
// 記録に利用者の ID が無いときは、見つからないとする。
func (s *Service) findTwoFactorChallenge(ctx context.Context, token string) (twoFactorChallenge, bool, error) {
	text, ok, err := s.getText(ctx, twoFactorChallengeKeyPrefix+token)
	if err != nil || !ok {
		return twoFactorChallenge{}, false, err
	}
	var c twoFactorChallenge
	if json.Unmarshal([]byte(text), &c) != nil || c.UserID == uuid.Nil {
		return twoFactorChallenge{}, false, nil
	}
	return c, true, nil
}

// findTwoFactorCode は、確認のコードを読む。キーが無いときは、見つからないとする。
func (s *Service) findTwoFactorCode(ctx context.Context, key string) (string, bool, error) {
	return s.getText(ctx, key)
}

// deleteKey は、キーを消す。キーが無くても誤りにしない。
func (s *Service) deleteKey(ctx context.Context, key string) error {
	if err := s.deps.Redis.Del(ctx, key).Err(); err != nil {
		return fmt.Errorf("auth: Redis の値を消せない: %w", err)
	}
	return nil
}
