package users

import (
	"context"
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
)

const changedPhrase = "N3wPhrase456"

const wrongPhrase = "Wr0ngPhrase789"

// 期待の値は、処理の側の定数に頼らずに書く。
const (
	emailBlankMessage   = "メールアドレスが空です。"
	emailInvalidMessage = "メールアドレスの形式が不正です。"
)

func wantPhrase(t *testing.T, id uuid.UUID, phrase string, want bool) {
	t.Helper()
	ok, err := auth.PasswordMatches(phrase, loadUser(t, id).Row.Password)
	if err != nil {
		t.Fatal(err)
	}
	if ok != want {
		t.Errorf("パスワード %q と合う = %v、期待 = %v", phrase, ok, want)
	}
}

func wantUserGone(t *testing.T, err error) {
	t.Helper()
	var e *auth.Error
	if !errors.As(err, &e) {
		t.Fatalf("誤り = %v、期待 = 401 の誤り", err)
	}
	if e.Status != 401 || e.Message != "不正なアクセスです。" || len(e.Errors) != 0 || !e.ClearSession {
		t.Errorf("誤り = %d %q %v Cookie を消す=%v、期待 = 401 不正なアクセスです。 {} Cookie を消す", e.Status, e.Message, e.Errors, e.ClearSession)
	}
}

func wantPhraseChanged(t *testing.T, id uuid.UUID, before auth.StoredUser, pending pgtype.Text) {
	t.Helper()
	after := loadUser(t, id)
	if !strings.HasPrefix(after.Row.Password.String, "$2a$10$") {
		t.Errorf("パスワードのハッシュ = %q、期待 = $2a$10$ で始まる", after.Row.Password.String)
	}
	wantPhrase(t, id, changedPhrase, true)
	want := before
	want.Row.Password = after.Row.Password
	want.Row.UpdatedAt = dbWallClock(testNow)
	want.Row.PendingEmail = pending
	if !reflect.DeepEqual(after, want) {
		t.Errorf("変えたあとの行\n 得た: %+v\n 期待: %+v", after, want)
	}
}

func googleOnlyUser(t *testing.T) uuid.UUID {
	t.Helper()
	return insertUser(t, userRow{}, "google")
}

func TestChangePassword_Refuses(t *testing.T) {
	env := newDeleteEnv(t, nil)
	tests := []struct {
		name      string
		noPhrase  bool
		now, next string
		want      map[string][]string
	}{
		{"今のパスワードが合わない", false, wrongPhrase, changedPhrase, map[string][]string{"nowPassword": {MessageNowPhraseWrong}}},
		{"新しいパスワードが今のパスワードと同じ", false, deleteTestPassword, deleteTestPassword, map[string][]string{"newPassword": {MessageNewPhraseSameAsNow}}},
		{"新しいパスワードの形の誤り", false, deleteTestPassword, "short", map[string][]string{"newPassword": {MessageNewPhraseLength, MessageNewPhrasePattern}}},
		{"今のパスワードが空なら、新しいパスワードの誤りを返さない", false, "", "short", map[string][]string{"nowPassword": {MessageNowPhraseRequired}}},
		{"今のパスワードが合わなければ、新しいパスワードの形の誤りを返さない", false, wrongPhrase, "short", map[string][]string{"nowPassword": {MessageNowPhraseWrong}}},
		{"今のパスワードが合わなければ、新しいパスワードが今のパスワードと同じことを返さない", false, wrongPhrase, deleteTestPassword, map[string][]string{"nowPassword": {MessageNowPhraseWrong}}},
		{"パスワードの無い利用者では、どちらの照合も合わない", true, deleteTestPassword, deleteTestPassword, map[string][]string{"nowPassword": {MessageNowPhraseWrong}}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			id := verifiedUser(t)
			if tt.noPhrase {
				id = googleOnlyUser(t)
			}
			var sessions []auth.SessionTokens
			if !tt.noPhrase {
				sessions = append(sessions, login(t, env, id))
			}
			before := loadUser(t, id)

			wantInputErrors(t, env.users.ChangePassword(t.Context(), id, tt.now, tt.next), tt.want)

			wantUnchanged(t, id, before)
			// 断ったときは、ログインの状態を使えなくしない
			for _, s := range sessions {
				if _, err := env.auth.VerifyAccessToken(t.Context(), s.AccessToken); err != nil {
					t.Errorf("断ったのにログインの状態の値を使えない: %v", err)
				}
				if n := redisKeys(t, env, sessionKeys(id, s)...); n != 2 {
					t.Errorf("断ったのにログインを続けるための値が消えた: 残り %d 個、期待 = 2 個", n)
				}
			}
		})
	}
}

func TestChangePassword_InvalidatesSessions(t *testing.T) {
	env := newDeleteEnv(t, nil)
	id := verifiedUser(t)
	insertTokenVersion(t, env, id, 0)
	sessions := []auth.SessionTokens{login(t, env, id), login(t, env, id)}
	before := loadUser(t, id)

	if err := env.users.ChangePassword(t.Context(), id, deleteTestPassword, changedPhrase); err != nil {
		t.Fatalf("ChangePassword: %v", err)
	}

	wantPhraseChanged(t, id, before, before.Row.PendingEmail)
	wantPhrase(t, id, deleteTestPassword, false)
	for i, s := range sessions {
		if _, err := env.auth.VerifyAccessToken(t.Context(), s.AccessToken); !errors.Is(err, auth.ErrInvalidToken) {
			t.Errorf("端末 %d のログインの状態の値の誤り = %v、期待 = %v", i, err, auth.ErrInvalidToken)
		}
		_, err := env.auth.Refresh(t.Context(), s.RefreshToken)
		var e *auth.Error
		if !errors.As(err, &e) || e.Status != 401 {
			t.Errorf("端末 %d のログインを続けるための値の誤り = %v、期待 = 401", i, err)
		}
	}
	if n := redisKeys(t, env, sessionKeys(id, sessions...)...); n != 0 {
		t.Errorf("ログインを続けるための値 = %d 個、期待 = 0 個", n)
	}
	r, err := env.auth.Login(t.Context(), before.Row.Email.String, changedPhrase)
	if err != nil {
		t.Fatalf("新しいパスワードでログインできません: %v", err)
	}
	if _, err := env.auth.VerifyAccessToken(t.Context(), r.Session.AccessToken); err != nil {
		t.Errorf("変えたあとのログインの状態の値を使えない: %v", err)
	}
}

// TestChangePassword_LocksAfterTooManyFailures は、今のパスワードの誤りを、本人の確かめ直しの誤りと合わせて20回まで数え、
// 上限に達すると、正しいパスワードでも変えられないことを確かめる。
func TestChangePassword_LocksAfterTooManyFailures(t *testing.T) {
	env := newDeleteEnv(t, nil)
	id := verifiedUser(t)
	insertTokenVersion(t, env, id, 0)
	before := loadUser(t, id)
	wrong := map[string][]string{"nowPassword": {MessageNowPhraseWrong}}

	for range 10 {
		wantInputErrors(t, env.users.ChangePassword(t.Context(), id, wrongPhrase, changedPhrase), wrong)
	}
	// 合ったときは数えない
	wantInputErrors(t, env.users.ChangePassword(t.Context(), id, deleteTestPassword, "short"),
		map[string][]string{"newPassword": {MessageNewPhraseLength, MessageNewPhrasePattern}})
	for range 9 {
		if _, err := env.auth.ReauthenticateWithPassword(t.Context(), id, wrongPhrase); err == nil {
			t.Fatal("誤ったパスワードで本人を確かめ直せた")
		}
	}
	wantInputErrors(t, env.users.ChangePassword(t.Context(), id, wrongPhrase, changedPhrase), wrong)

	locked := []string{"パスワードの誤りが上限に達しました。24時間たってからもう一度お試しください。"}
	wantInputErrors(t, env.users.ChangePassword(t.Context(), id, deleteTestPassword, changedPhrase), map[string][]string{"nowPassword": locked})
	wantUnchanged(t, id, before)
	_, err := env.auth.ReauthenticateWithPassword(t.Context(), id, deleteTestPassword)
	wantInputErrors(t, err, map[string][]string{"password": locked})
}

func TestChangePassword_UserGone(t *testing.T) {
	env := newDeleteEnv(t, nil)
	wantUserGone(t, env.users.ChangePassword(t.Context(), uuid.New(), deleteTestPassword, changedPhrase))
}

func newAddress(t *testing.T, e verificationEnv, id uuid.UUID) string {
	t.Helper()
	address := uuid.NewString() + "-new@example.com"
	e.forgetRecords(t, id, address)
	return address
}

func reauthenticated(t *testing.T, client redis.UniversalClient, id uuid.UUID, scope string) string {
	t.Helper()
	value := uuid.NewString()
	record := `{"userId":"` + id.String() + `","version":0,"scope":"` + scope + `"}`
	if err := client.Set(t.Context(), "reauthentication:"+value, record, time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	return value
}

func wantEmailPending(t *testing.T, id uuid.UUID, before auth.StoredUser, address string) {
	t.Helper()
	want := before
	want.Row.PendingEmail = someText(address)
	want.Row.UpdatedAt = dbWallClock(testNow)
	wantUnchanged(t, id, want)
}

// TestSetEmail_NeedsReauthentication は、本人を確かめ直していないとき、メールアドレスを設定せず、メールも送らないことを確かめる。
// ログインの状態を盗んだ人が自分のメールアドレスを設定し、そこへ届くリンクでアカウントを乗っ取るのを防ぐ。
func TestSetEmail_NeedsReauthentication(t *testing.T) {
	e := newVerificationEnv(t)
	id := googleOnlyUser(t)
	address := newAddress(t, e, id)
	usedAddress := loadUser(t, verifiedUser(t)).Row.Email.String
	before := loadUser(t, id)
	for name, value := range map[string]string{
		"値が無い":        "",
		"記録が無い":       uuid.NewString(),
		"別の利用者の記録":    reauthenticated(t, e.redis, googleOnlyUser(t), "full"),
		"ログインした直後の記録": reauthenticated(t, e.redis, id, "login"),
	} {
		t.Run(name, func(t *testing.T) {
			for _, target := range []string{address, usedAddress} {
				err := e.users.SetEmail(t.Context(), id, value, target)
				var refused *auth.Error
				if !errors.As(err, &refused) || refused.Status != 403 || refused.Message != auth.MessageReauthenticationRequired {
					t.Errorf("誤り = %v、期待 = 403 %q", err, auth.MessageReauthenticationRequired)
				}
			}
			wantUnchanged(t, id, before)
			if len(e.mailer.got) != 0 {
				t.Errorf("断ったのにメールを %d 通送った", len(e.mailer.got))
			}
		})
	}
}

func TestSetEmail_Refuses(t *testing.T) {
	e := newVerificationEnv(t)
	fields := func(messages ...string) func(t *testing.T, err error) {
		return func(t *testing.T, err error) {
			t.Helper()
			wantInputErrors(t, err, map[string][]string{"email": messages})
		}
	}
	tests := []struct {
		name  string
		user  func(t *testing.T) uuid.UUID
		email string
		check func(t *testing.T, err error)
	}{
		{"空白だけ", googleOnlyUser, "  ", fields(emailBlankMessage)},
		{"形の誤り", googleOnlyUser, "not-an-address", fields(emailInvalidMessage)},
		{"メールアドレスを持つ利用者", verifiedUser, uuid.NewString() + "@example.com", fields(MessageEmailAlreadySet)},
		{"メールアドレスを持つ利用者に空のメールアドレス", verifiedUser, "", fields(emailBlankMessage, MessageEmailAlreadySet)},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			id := tt.user(t)
			before := loadUser(t, id)
			value := reauthenticated(t, e.redis, id, "full")

			tt.check(t, e.users.SetEmail(t.Context(), id, value, tt.email))

			wantUnchanged(t, id, before)
			if len(e.mailer.got) != 0 {
				t.Errorf("断ったのにメールを %d 通送った", len(e.mailer.got))
			}
			if n := e.redis.Exists(t.Context(), "reauthentication:"+value).Val(); n != 1 {
				t.Error("断ったのに、本人を確かめ直した記録を使い切った")
			}
		})
	}
}

// TestSetEmail_InUseLooksTheSame は、ほかの利用者が使っているメールアドレスを設定しても、使われていないメールアドレスを
// 設定したときと、答えと、保存する値と、確かめ直した記録の使い切りが同じことを確かめる。違うのは、届くメールだけである。
func TestSetEmail_InUseLooksTheSame(t *testing.T) {
	e := newVerificationEnv(t)
	id := googleOnlyUser(t)
	previous := newAddress(t, e, id)
	if refusal, err := e.auth.SendEmailVerification(t.Context(), previous, id, auth.PendingEmail); err != nil || refusal != "" {
		t.Fatalf("前のリンクを送れません: 断った文言=%q 誤り=%v", refusal, err)
	}
	owner := verifiedUser(t)
	address := loadUser(t, owner).Row.Email.String
	e.forgetRecords(t, owner, address)
	before, ownerBefore := loadUser(t, id), loadUser(t, owner)
	value := reauthenticated(t, e.redis, id, "full")

	if err := e.users.SetEmail(t.Context(), id, value, address); err != nil {
		t.Fatalf("SetEmail: %v", err)
	}

	wantEmailPending(t, id, before, address)
	wantUnchanged(t, owner, ownerBefore)
	if n := e.redis.Exists(t.Context(), "reauthentication:"+value).Val(); n != 0 {
		t.Error("本人を確かめ直した記録が残り、同じ記録でほかのメールアドレスも調べられる")
	}
	if n := e.redis.Exists(t.Context(), "email-verification:current:"+id.String()).Val(); n != 0 {
		t.Error("前に送ったリンクを使えるまま残した")
	}
	if len(e.mailer.got) != 2 {
		t.Fatalf("メールを %d 通送った、期待 = 前のリンクと知らせるメールの 2 通", len(e.mailer.got))
	}
	e.wantNotSettableMail(t, 1, address)
}

func TestSetEmail_SendsPendingEmailVerification(t *testing.T) {
	e := newVerificationEnv(t)

	t.Run("設定待ちにして確認のメールを送り、確かめ直した記録を使い切る", func(t *testing.T) {
		e.mailer.got = nil
		id := googleOnlyUser(t)
		address := newAddress(t, e, id)
		before := loadUser(t, id)
		value := reauthenticated(t, e.redis, id, "full")

		if err := e.users.SetEmail(t.Context(), id, value, address); err != nil {
			t.Fatalf("SetEmail: %v", err)
		}

		wantEmailPending(t, id, before, address)
		if len(e.mailer.got) != 1 {
			t.Fatalf("メールを %d 通送った、期待 = 1 通", len(e.mailer.got))
		}
		e.wantLink(t, 0, linkClaims{Purpose: "PENDING_EMAIL", Email: address, Subject: id.String()})
		if got := e.mailedTo(t, 0); !reflect.DeepEqual(got, []string{address}) {
			t.Errorf("宛先 = %v、期待 = %v", got, []string{address})
		}
		if n := e.redis.Exists(t.Context(), "reauthentication:"+value).Val(); n != 0 {
			t.Error("本人を確かめ直した記録が残った")
		}
	})

	t.Run("送り直せる間隔の中でも誤りにせず、前のリンクを使えなくする", func(t *testing.T) {
		e.mailer.got = nil
		id := googleOnlyUser(t)
		address := newAddress(t, e, id)
		refusal, err := e.auth.SendEmailVerification(t.Context(), address, id, auth.PendingEmail)
		if err != nil || refusal != "" {
			t.Fatalf("前のリンクを送れません: 断った文言=%q 誤り=%v", refusal, err)
		}
		before := loadUser(t, id)

		if err := e.users.SetEmail(t.Context(), id, reauthenticated(t, e.redis, id, "full"), address); err != nil {
			t.Fatalf("SetEmail: %v", err)
		}

		wantEmailPending(t, id, before, address)
		if len(e.mailer.got) != 1 {
			t.Fatalf("メールを %d 通送った、期待 = 前のリンクの 1 通だけ", len(e.mailer.got))
		}
		e.wantVerifyResult(t, e.mailedToken(t, 0), "EXPIRED")
	})

	t.Run("同じ宛先への1時間の上限に達していても、設定を保存し、メールを送らない", func(t *testing.T) {
		e.mailer.got = nil
		id := googleOnlyUser(t)
		address := newAddress(t, e, id)
		before := loadUser(t, id)
		e.fillMailCount(t, "mail-send:address:"+address, 5)

		if err := e.users.SetEmail(t.Context(), id, reauthenticated(t, e.redis, id, "full"), address); err != nil {
			t.Fatalf("SetEmail: %v", err)
		}

		wantEmailPending(t, id, before, address)
		if len(e.mailer.got) != 0 {
			t.Errorf("メールを %d 通送った、期待 = 0 通", len(e.mailer.got))
		}
	})

	t.Run("全体の上限に達していると、設定を保存せずに断り、前のリンクを残す", func(t *testing.T) {
		e.mailer.got = nil
		id := googleOnlyUser(t)
		address := newAddress(t, e, id)
		if refusal, err := e.auth.SendEmailVerification(t.Context(), address, id, auth.PendingEmail); err != nil || refusal != "" {
			t.Fatalf("前のリンクを送れません: 断った文言=%q 誤り=%v", refusal, err)
		}
		before := loadUser(t, id)
		current := "email-verification:current:" + id.String()
		link := e.redis.Get(t.Context(), current).Val()
		e.fillMailCount(t, "mail-send:total", 300)

		err := e.users.SetEmail(t.Context(), id, reauthenticated(t, e.redis, id, "full"), address)

		wantBusinessError(t, err, auth.MessageMailBusy)
		wantUnchanged(t, id, before)
		if got := e.redis.Get(t.Context(), current).Val(); link == "" || got != link {
			t.Errorf("今のリンクの記録 = %q、期待 = 前のリンクの %q のまま", got, link)
		}
		if len(e.mailer.got) != 1 {
			t.Errorf("メールを %d 通送った、期待 = 前のリンクの 1 通だけ", len(e.mailer.got))
		}
	})
}

// TestSetEmail_OneConnection は、使える DB の接続が1本だけでも、設定が最後まで終わることを確かめる。
func TestSetEmail_OneConnection(t *testing.T) {
	config := testPool.Config()
	config.MaxConns = 1
	pool, err := pgxpool.NewWithConfig(t.Context(), config)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	e := newVerificationEnvWithPool(t, pool)
	id := googleOnlyUser(t)
	address := newAddress(t, e, id)
	before := loadUser(t, id)
	ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
	defer cancel()

	if err := e.users.SetEmail(ctx, id, reauthenticated(t, e.redis, id, "full"), address); err != nil {
		t.Fatalf("SetEmail: %v", err)
	}

	wantEmailPending(t, id, before, address)
	if len(e.mailer.got) != 1 {
		t.Fatalf("メールを %d 通送った、期待 = 1 通", len(e.mailer.got))
	}
	e.wantLink(t, 0, linkClaims{Purpose: "PENDING_EMAIL", Email: address, Subject: id.String()})
}

func TestSetEmail_MailFailureRollsBack(t *testing.T) {
	e := newVerificationEnv(t)
	sesErr := errors.New("SES が断った")
	e.mailer.err = sesErr
	id := googleOnlyUser(t)
	address := newAddress(t, e, id)
	before := loadUser(t, id)

	err := e.users.SetEmail(t.Context(), id, reauthenticated(t, e.redis, id, "full"), address)

	if !errors.Is(err, sesErr) {
		t.Fatalf("誤り = %v、期待 = %v を包んだ誤り", err, sesErr)
	}
	var ae *auth.Error
	if errors.As(err, &ae) {
		t.Errorf("誤り = %d %q、期待 = 500 にする誤り", ae.Status, ae.Message)
	}
	wantUnchanged(t, id, before)
}

func TestSetEmail_UserGone(t *testing.T) {
	e := newVerificationEnv(t)
	wantUserGone(t, e.users.SetEmail(t.Context(), uuid.New(), "", "gone@example.com"))
	if len(e.mailer.got) != 0 {
		t.Errorf("メールを %d 通送った、期待 = 0 通", len(e.mailer.got))
	}
}
