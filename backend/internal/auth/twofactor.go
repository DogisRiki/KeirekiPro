package auth

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
)

// このファイルは、2段階認証の確認のコードと途中の記録を発行し、照らし、Redis に読み書きする。
// 確認のコードは、キー 2fa:<利用者の ID> に、6桁の数字で置く。
// 途中の記録は、キー 2fa:challenge:<値> に、{"userId":"…","attempts":n} の JSON で置く。
// どちらも有効な時間は10分である。途中の記録の attempts は、照らすコードを受け付けた回数である。
// アカウントごとの誤りの回数は、キー 2fa:failures:<利用者の ID>:<照合用の値> に数で置き、最初に誤ってから24時間で消える。
//
// 途中の記録は、encoding/json で読み、読めない記録と、利用者の ID の無い記録は、見つからないとする。
//
// 途中の記録の値は、乱数の値と、ログインのときに照らしたパスワードのハッシュの照合用の値を、twoFactorSeparator で
// つないだ文字列である。確認のコードが合ったあとに、照合用の値で、パスワードが変わっていないかを確かめる。

const (
	twoFactorCodeKeyPrefix      = "2fa:"
	twoFactorChallengeKeyPrefix = "2fa:challenge:"
	twoFactorFailuresKeyPrefix  = "2fa:failures:"
	// twoFactorLifetime は、確認のコードと途中の記録の有効な時間である。
	twoFactorLifetime = 10 * time.Minute
	// twoFactorMaxAttempts は、1回のログインで確認のコードを照らす回数の上限である。
	twoFactorMaxAttempts = 5
	// twoFactorMaxFailures は、1つのアカウントで、twoFactorFailuresLifetime のうちに確認のコードを誤る回数の上限である。
	twoFactorMaxFailures = 20
	// twoFactorFailuresLifetime は、アカウントごとの誤りの回数を、最初の誤りから数え続ける時間である。
	twoFactorFailuresLifetime = 24 * time.Hour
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
// 回数は、照らす前に増やす。照らしたあとに増やすと、同時に届いたコードを上限より多く照らすためである。
func (s *Service) checkTwoFactor(ctx context.Context, token, code string) (uuid.UUID, error) {
	if !notBlank(token) {
		return uuid.Nil, errBusiness(MessageInvalidTwoFactorSession)
	}
	challenge, err := s.takeTwoFactorAttempt(ctx, token)
	if err != nil {
		return uuid.Nil, err
	}
	challengeKey := twoFactorChallengeKeyPrefix + token
	codeKey := twoFactorCodeKeyPrefix + challenge.UserID.String()
	saved, ok, err := s.findTwoFactorCode(ctx, codeKey)
	if err != nil {
		return uuid.Nil, err
	}
	if !ok {
		return uuid.Nil, s.rejectTwoFactor(ctx, MessageInvalidTwoFactorCode, challengeKey)
	}
	_, check, _ := strings.Cut(token, twoFactorSeparator)
	failuresKey := twoFactorFailuresKey(challenge.UserID, check)
	failures, err := s.countUpTo(ctx, failuresKey, twoFactorMaxFailures, twoFactorFailuresLifetime)
	if err != nil {
		return uuid.Nil, err
	}
	if failures == 0 {
		return uuid.Nil, errBusiness(MessageTwoFactorLocked)
	}
	if saved != code {
		switch {
		case failures >= twoFactorMaxFailures:
			return uuid.Nil, s.rejectTwoFactor(ctx, MessageTwoFactorLocked, challengeKey, codeKey)
		case challenge.Attempts >= twoFactorMaxAttempts:
			return uuid.Nil, s.rejectTwoFactor(ctx, MessageTwoFactorAttemptsExceeded, challengeKey, codeKey)
		}
		return uuid.Nil, errBusiness(MessageInvalidTwoFactorCode)
	}
	if err := s.uncount(ctx, failuresKey); err != nil {
		return uuid.Nil, err
	}
	// 同じコードが同時に届いたら、確認のコードを消せた1つだけを通す。
	consumed, err := s.consumeTextIfEqual(ctx, codeKey, code)
	if err != nil {
		return uuid.Nil, err
	}
	if !consumed {
		return uuid.Nil, s.rejectTwoFactor(ctx, MessageInvalidTwoFactorCode, challengeKey)
	}
	if err := s.deleteKey(ctx, challengeKey); err != nil {
		return uuid.Nil, err
	}
	return challenge.UserID, nil
}

// rejectTwoFactor は、キー keys を消してから、文言 message で断る誤りを返す。消せなければ、消せない誤りを返す。
func (s *Service) rejectTwoFactor(ctx context.Context, message string, keys ...string) error {
	for _, key := range keys {
		if err := s.deleteKey(ctx, key); err != nil {
			return err
		}
	}
	return errBusiness(message)
}

// takeTwoFactorAttempt は、途中の記録の回数を1つ増やし、残りの有効な時間のまま置き直して、増やしたあとの途中の記録を返す。
// 有効な時間の無い途中の記録には、10分を付ける。途中の記録が無いときと、回数が上限に達しているときは断る。
// 読んだあとに別の要求が回数を増やしていたら、読み直す。回数は上限より増えないので、読み直しは必ず終わる。
func (s *Service) takeTwoFactorAttempt(ctx context.Context, token string) (twoFactorChallenge, error) {
	for {
		challenge, text, ok, err := s.findTwoFactorChallenge(ctx, token)
		if err != nil {
			return twoFactorChallenge{}, err
		}
		if !ok {
			return twoFactorChallenge{}, errBusiness(MessageInvalidTwoFactorSession)
		}
		if challenge.Attempts >= twoFactorMaxAttempts {
			return twoFactorChallenge{}, errBusiness(MessageTwoFactorAttemptsExceeded)
		}
		challenge.Attempts++
		replaced, err := s.replaceRecordIfEqual(ctx, twoFactorChallengeKeyPrefix+token, text, challenge, twoFactorLifetime)
		if err != nil {
			return twoFactorChallenge{}, err
		}
		if replaced {
			return challenge, nil
		}
	}
}

// twoFactorLocked は、今のパスワードのハッシュが passwordHash の利用者の、確認のコードの誤りが上限に達しているかを返す。
func (s *Service) twoFactorLocked(ctx context.Context, userID uuid.UUID, passwordHash string) (bool, error) {
	text, ok, err := s.getText(ctx, twoFactorFailuresKey(userID, s.twoFactorPasswordCheck(passwordHash)))
	if err != nil || !ok {
		return false, err
	}
	failures, err := strconv.Atoi(text)
	if err != nil {
		return false, errors.New("auth: 2段階認証の誤りの回数が数でない")
	}
	return failures >= twoFactorMaxFailures, nil
}

// twoFactorFailuresKey は、アカウントごとの確認のコードの誤りの回数のキーを作る。check は、パスワードのハッシュの
// 照合用の値である。キーに入れるので、パスワードが変わると、回数は0から数え直しになる。
func twoFactorFailuresKey(userID uuid.UUID, check string) string {
	return twoFactorFailuresKeyPrefix + userID.String() + ":" + check
}

// putTwoFactorChallenge は、途中の記録を JSON にして置く。
func (s *Service) putTwoFactorChallenge(ctx context.Context, token string, c twoFactorChallenge, ttl time.Duration) error {
	return s.setRecord(ctx, twoFactorChallengeKeyPrefix+token, c, ttl)
}

// findTwoFactorChallenge は、途中の記録と、Redis に置かれたままの文字列を読む。キーが無いときと、記録を JSON として
// 読めないときと、記録に利用者の ID が無いときは、見つからないとする。
func (s *Service) findTwoFactorChallenge(ctx context.Context, token string) (twoFactorChallenge, string, bool, error) {
	text, ok, err := s.getText(ctx, twoFactorChallengeKeyPrefix+token)
	if err != nil || !ok {
		return twoFactorChallenge{}, "", false, err
	}
	var c twoFactorChallenge
	if json.Unmarshal([]byte(text), &c) != nil || c.UserID == uuid.Nil {
		return twoFactorChallenge{}, "", false, nil
	}
	return c, text, true, nil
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
