package auth

import (
	"errors"
	"slices"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
)

// twoFactorWrongCode は、確認のコードと必ず違う文字列である。確認のコードは数字だけなので、数字でない字にする。
const twoFactorWrongCode = "wrong!"

// twoFactorUser は、2段階認証が有効なテストの利用者である。
type twoFactorUser struct {
	id    uuid.UUID
	email string
	hash  string
}

// insertTwoFactorUser は、パスワードが javaSamplePhrase で、2段階認証が有効な利用者をデータベースに足す。
func insertTwoFactorUser(t *testing.T) twoFactorUser {
	t.Helper()
	email, hash := uniqueEmail(), hashOf(t, javaSamplePhrase)
	id := insertAccount(t, testAccount{email: email, hash: hash, twoFactor: true, verified: true, roles: []string{"USER"}, version: 0})
	return twoFactorUser{id: id, email: email, hash: *hash}
}

// startTwoFactor は、利用者 u の2段階認証のログインを始め、途中の記録の値を返す。
func startTwoFactor(t *testing.T, s *Service, u twoFactorUser) string {
	t.Helper()
	token, err := s.issueTwoFactor(t.Context(), u.id, u.email, u.hash)
	if err != nil {
		t.Fatalf("issueTwoFactor: %v", err)
	}
	return token
}

// failTwoFactor は、利用者 u の確認のコードを、新しいログインを始めながら合わせて n 回誤る。
func failTwoFactor(t *testing.T, s *Service, u twoFactorUser, n int) {
	t.Helper()
	var token string
	for i := range n {
		if i%twoFactorMaxAttempts == 0 {
			token = startTwoFactor(t, s, u)
		}
		want := MessageInvalidTwoFactorCode
		if i%twoFactorMaxAttempts == twoFactorMaxAttempts-1 {
			want = MessageTwoFactorAttemptsExceeded
		}
		_, err := s.VerifyTwoFactor(t.Context(), token, twoFactorWrongCode)
		wantBusinessError(t, err, want)
	}
}

// failuresKeyOf は、利用者 u のアカウントごとの誤りの回数のキーを返す。
func failuresKeyOf(s *Service, u twoFactorUser) string {
	return "2fa:failures:" + u.id.String() + ":" + s.twoFactorPasswordCheck(u.hash)
}

// verifyTogether は、途中の記録の値 tokens のそれぞれに、コード code の確認を each 個ずつ同時に届け、誤りを集めて返す。
func verifyTogether(t *testing.T, s *Service, tokens []string, code string, each int) []error {
	t.Helper()
	errs := make([]error, len(tokens)*each)
	begin := make(chan struct{})
	var wg sync.WaitGroup
	for i := range errs {
		wg.Go(func() {
			<-begin
			_, errs[i] = s.VerifyTwoFactor(t.Context(), tokens[i%len(tokens)], code)
		})
	}
	close(begin)
	wg.Wait()
	return errs
}

// TestTwoFactorLimit_ConcurrentAttempts は、1回のログインに多くの誤ったコードが同時に届いても、照らすのは5回までで、
// そのログインを打ち切ることを確かめる。照らした誤りはアカウントごとの回数に入るので、その回数で数える。
func TestTwoFactorLimit_ConcurrentAttempts(t *testing.T) {
	s, client, _ := newLoginService(t)
	u := insertTwoFactorUser(t)
	token := startTwoFactor(t, s, u)

	for _, err := range verifyTogether(t, s, []string{token}, twoFactorWrongCode, 40) {
		var e *Error
		if !errors.As(err, &e) || e.Status != 400 {
			t.Errorf("誤り = %v, want 400 の *Error", err)
		}
	}
	checked, err := strconv.Atoi(rawValue(t, client, failuresKeyOf(s, u)))
	if err != nil || checked < 1 || checked > 5 {
		t.Errorf("照らした回数 = %d(%v), want 1以上5以下", checked, err)
	}
	_, err = s.VerifyTwoFactor(t.Context(), token, twoFactorTestCode)
	wantBusinessError(t, err, MessageInvalidTwoFactorSession)
}

// TestTwoFactorLimit_AccountLocked は、アカウントの誤りが合わせて20回に達すると、20回目の確認と、先に始めていた
// 別のログインの正しいコードと、正しいパスワードのログインを、上限の文言で断り、メールを送らないことを確かめる。
// パスワードが違うログインの文言と、ほかの利用者のログインは変わらない。
func TestTwoFactorLimit_AccountLocked(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newLoginService(t)
	u := insertTwoFactorUser(t)
	earlier := startTwoFactor(t, s, u)
	failTwoFactor(t, s, u, 19)

	last := startTwoFactor(t, s, u)
	_, err := s.VerifyTwoFactor(ctx, last, twoFactorWrongCode)
	wantBusinessError(t, err, MessageTwoFactorLocked)
	if keyExists(t, client, twoFactorChallengeKeyPrefix+last) || keyExists(t, client, twoFactorCodeKeyPrefix+u.id.String()) {
		t.Error("上限に達したあとに、途中の記録か確認のコードが残った")
	}

	// 上限に達するのと同時に送られたコードが残っていても、照らさずに断る
	if err := client.Set(ctx, twoFactorCodeKeyPrefix+u.id.String(), twoFactorTestCode, time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	_, err = s.VerifyTwoFactor(ctx, earlier, twoFactorTestCode)
	wantBusinessError(t, err, MessageTwoFactorLocked)

	sent := len(mailer.got)
	res, err := s.Login(ctx, u.email, javaSamplePhrase)
	wantBusinessError(t, err, MessageTwoFactorLocked)
	if res != (LoginResult{}) || len(mailer.got) != sent {
		t.Errorf("ログインの結果 = %+v、送ったメール = %d 通, want 空と0通", res, len(mailer.got)-sent)
	}
	_, err = s.Login(ctx, u.email, "wrong")
	wantBusinessError(t, err, MessageLoginFailed)

	other := insertTwoFactorUser(t)
	if res, err := s.Login(ctx, other.email, javaSamplePhrase); err != nil || res.TwoFactorChallenge == "" {
		t.Errorf("ほかの利用者のログイン = %+v, %v, want 途中の記録の値", res, err)
	}
}

// TestTwoFactorLimit_WindowFromFirstFailure は、アカウントごとの回数の有効な時間が、最初の誤りから24時間で、
// あとの誤りでは延びず、終わるとログインできることを確かめる。
func TestTwoFactorLimit_WindowFromFirstFailure(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	u := insertTwoFactorUser(t)
	key := failuresKeyOf(s, u)

	failTwoFactor(t, s, u, 1)
	assertTTL(t, client, key, 24*time.Hour)
	if err := client.Expire(ctx, key, time.Hour).Err(); err != nil {
		t.Fatal(err)
	}
	failTwoFactor(t, s, u, 18)
	_, err := s.VerifyTwoFactor(ctx, startTwoFactor(t, s, u), twoFactorWrongCode)
	wantBusinessError(t, err, MessageTwoFactorLocked)
	assertTTL(t, client, key, time.Hour)

	if err := client.PExpire(ctx, key, time.Millisecond).Err(); err != nil {
		t.Fatal(err)
	}
	time.Sleep(20 * time.Millisecond)
	if res, err := s.Login(ctx, u.email, javaSamplePhrase); err != nil || res.TwoFactorChallenge == "" {
		t.Errorf("24時間が終わったあとのログイン = %+v, %v, want 途中の記録の値", res, err)
	}
}

// TestTwoFactorLimit_SuccessKeepsCount は、ログインに成功しても、アカウントごとの回数が減らず、増えもしないことを確かめる。
func TestTwoFactorLimit_SuccessKeepsCount(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	u := insertTwoFactorUser(t)
	key := failuresKeyOf(s, u)
	login := func() {
		t.Helper()
		token := startTwoFactor(t, s, u)
		if _, err := s.VerifyTwoFactor(ctx, token, rawValue(t, client, twoFactorCodeKeyPrefix+u.id.String())); err != nil {
			t.Fatalf("VerifyTwoFactor: %v", err)
		}
	}

	login()
	if keyExists(t, client, key) {
		t.Error("誤っていないのに回数のキーがある")
	}
	failTwoFactor(t, s, u, 3)
	login()
	if got := rawValue(t, client, key); got != "3" {
		t.Errorf("成功したあとの回数 = %s, want 3", got)
	}
}

// TestTwoFactorLimit_PasswordChangeResets は、上限に達したアカウントが、パスワードの再設定のあとに、
// 新しいパスワードで再びログインでき、回数を0から数え直すことを確かめる。
func TestTwoFactorLimit_PasswordChangeResets(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	u := insertTwoFactorUser(t)
	failTwoFactor(t, s, u, 19)
	_, err := s.VerifyTwoFactor(ctx, startTwoFactor(t, s, u), twoFactorWrongCode)
	wantBusinessError(t, err, MessageTwoFactorLocked)

	const newPhrase = "Reset-Phrase-2"
	reset := uuid.NewString()
	if err := s.storePasswordResetToken(ctx, reset, u.id, time.Minute); err != nil {
		t.Fatal(err)
	}
	if err := s.ResetPassword(ctx, reset, newPhrase); err != nil {
		t.Fatalf("ResetPassword: %v", err)
	}

	res, err := s.Login(ctx, u.email, newPhrase)
	if err != nil {
		t.Fatalf("再設定のあとの Login: %v", err)
	}
	_, err = s.VerifyTwoFactor(ctx, res.TwoFactorChallenge, twoFactorWrongCode)
	wantBusinessError(t, err, MessageInvalidTwoFactorCode)
	if _, err := s.VerifyTwoFactor(ctx, res.TwoFactorChallenge, rawValue(t, client, twoFactorCodeKeyPrefix+u.id.String())); err != nil {
		t.Errorf("再設定のあとの VerifyTwoFactor: %v", err)
	}
}

// TestTwoFactorLimit_CodeSingleUse は、同じ確認のコードが、2つのログインに同時に届いても、終えられるログインは
// 1回だけで、残りを誤りの回数に数えないことを確かめる。
func TestTwoFactorLimit_CodeSingleUse(t *testing.T) {
	s, client, _ := newLoginService(t)
	u := insertTwoFactorUser(t)
	tokens := []string{startTwoFactor(t, s, u), startTwoFactor(t, s, u)}
	code := rawValue(t, client, twoFactorCodeKeyPrefix+u.id.String())

	errs := verifyTogether(t, s, tokens, code, 5)
	if got := len(errs) - len(slices.DeleteFunc(slices.Clone(errs), func(err error) bool { return err == nil })); got != 1 {
		t.Errorf("終えられたログイン = %d 回, want 1 回", got)
	}
	for _, err := range errs {
		var e *Error
		if err != nil && (!errors.As(err, &e) || (e.Message != MessageInvalidTwoFactorCode && e.Message != MessageInvalidTwoFactorSession)) {
			t.Errorf("誤り = %v, want コードか途中の記録が無効の文言", err)
		}
	}
	if keyExists(t, client, failuresKeyOf(s, u)) {
		t.Error("使い終わったコードを誤りの回数に数えた")
	}
}

// TestTwoFactorLimit_BrokenCount は、アカウントごとの回数を読めないときに、確認とログインを通さず、
// 業務の誤りでない誤りを返すことを確かめる。
func TestTwoFactorLimit_BrokenCount(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newLoginService(t)
	for name, put := range map[string]func(key string) *redis.StatusCmd{
		"数でない値": func(key string) *redis.StatusCmd { return client.Set(ctx, key, "x", time.Minute) },
		"文字列でない値": func(key string) *redis.StatusCmd {
			return redis.NewStatusResult("", client.RPush(ctx, key, "1").Err())
		},
	} {
		t.Run(name, func(t *testing.T) {
			u := insertTwoFactorUser(t)
			token := startTwoFactor(t, s, u)
			sent := len(mailer.got)
			if err := put(failuresKeyOf(s, u)).Err(); err != nil {
				t.Fatal(err)
			}
			var e *Error
			_, err := s.VerifyTwoFactor(ctx, token, rawValue(t, client, twoFactorCodeKeyPrefix+u.id.String()))
			if err == nil || errors.As(err, &e) {
				t.Errorf("VerifyTwoFactor の誤り = %v, want 業務の誤りでない誤り", err)
			}
			_, err = s.Login(ctx, u.email, javaSamplePhrase)
			if err == nil || errors.As(err, &e) {
				t.Errorf("Login の誤り = %v, want 業務の誤りでない誤り", err)
			}
			if len(mailer.got) != sent {
				t.Error("回数を読めないのにメールを送った")
			}
		})
	}
}
