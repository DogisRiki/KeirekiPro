package auth

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

const (
	addressCountKey = "mail-send:address:"
	totalCountKey   = "mail-send:total"
)

// forgetMailTotal は、全体で送った数の記録を、今とテストの終わりに消す。
func forgetMailTotal(t *testing.T, client redis.UniversalClient) {
	t.Helper()
	if err := client.Del(t.Context(), totalCountKey).Err(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { client.Del(context.Background(), totalCountKey) })
}

// fillMailCount は、key に、age だけ前に送った数として n 通を置く。
func fillMailCount(t *testing.T, client redis.UniversalClient, key string, n int, age time.Duration) {
	t.Helper()
	members := make([]redis.Z, n)
	for i := range members {
		members[i] = redis.Z{Score: float64(time.Now().Add(-age).UnixMilli()), Member: i}
	}
	if err := client.ZAdd(t.Context(), key, members...).Err(); err != nil {
		t.Fatal(err)
	}
}

// wantMailCount は、key に数えた数が want であることを確かめる。
func wantMailCount(t *testing.T, client redis.UniversalClient, key string, want int64) {
	t.Helper()
	if got, err := client.ZCard(t.Context(), key).Result(); err != nil || got != want {
		t.Errorf("%s に数えた数 = %d, %v, want %d", key, got, err, want)
	}
}

// TestMailLimit_AddressHourly は、3種類のメールを、大文字小文字と「+」から後ろだけが違う宛先も合わせて、同じ宛先へ1時間に5通まで送り、
// 6通目は、登録と再設定の申し込みでは誤りを返さずに送らず、送り直しでは1時間の上限の文言で断ることを確かめる。
func TestMailLimit_AddressHourly(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	name := "limit-" + uuid.NewString()
	registered, unverified, unknown := name+"@example.com", name+"+b@example.com", strings.ToUpper(name)+"@example.com"
	insertAccount(t, testAccount{email: registered, hash: hashOf(t, registerPhrase), verified: true, version: -1})
	insertAccount(t, testAccount{email: unverified, hash: hashOf(t, registerPhrase), version: -1})
	key := addressCountKey + registered

	for i, send := range []func() error{
		func() error { return s.Register(ctx, registered, nil) },
		func() error { return s.Register(ctx, unknown, nil) },
		func() error { return s.RequestPasswordReset(ctx, registered) },
		func() error { return s.RequestPasswordReset(ctx, unverified) },
		func() error { return s.ResendEmailVerificationForLogin(ctx, unverified, registerPhrase) },
	} {
		// 1分の上限は、宛先の書き方が違っても、合わせて数える
		if err := send(); err != nil || len(mailer.got) != i+1 {
			t.Fatalf("%d 通目 = %v, 送ったメール = %d 通, want nil と %d 通", i+1, err, len(mailer.got), i+1)
		}
		if err := s.Register(ctx, unknown, nil); err != nil || len(mailer.got) != i+1 {
			t.Fatalf("1分のあいだの登録 = %v, 送ったメール = %d 通, want nil と %d 通", err, len(mailer.got), i+1)
		}
		releaseRate(t, client, registered)
	}
	wantMailCount(t, client, key, 5)
	wantMailCount(t, client, totalCountKey, 5)
	assertTTL(t, client, key, time.Hour)

	for _, email := range []string{registered, unverified, unknown} {
		if err := s.Register(ctx, email, nil); err != nil {
			t.Errorf("上限に達したあとの Register = %v, want nil", err)
		}
		if err := s.RequestPasswordReset(ctx, email); err != nil {
			t.Errorf("上限に達したあとの RequestPasswordReset = %v, want nil", err)
		}
	}
	wantStatusError(t, s.ResendEmailVerificationForLogin(ctx, unverified, registerPhrase), 400, MessageMailAddressLimited, "")
	if len(mailer.got) != 5 {
		t.Errorf("送ったメール = %d 通, want 5通", len(mailer.got))
	}
	wantMailCount(t, client, totalCountKey, 5)

	// 1時間より前に送った分は、数に入れない
	if err := client.Del(ctx, key).Err(); err != nil {
		t.Fatal(err)
	}
	fillMailCount(t, client, key, 5, time.Hour+time.Minute)
	if err := s.ResendEmailVerificationForLogin(ctx, unverified, registerPhrase); err != nil || len(mailer.got) != 6 {
		t.Errorf("1時間が過ぎたあとの送り直し = %v, 送ったメール = %d 通, want nil と6通", err, len(mailer.got))
	}
}

// TestMailLimit_Total は、3種類のメールが全体で1時間に300通に達していると、アカウントの有無と、宛先ごとの上限に達しているかに
// よらず、同じ誤りで断り、メールアドレスを含まないログを書くことを確かめる。
func TestMailLimit_Total(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	var log bytes.Buffer
	s.deps.Logger = slog.New(slog.NewJSONHandler(&log, nil))
	for _, tc := range registerCases {
		t.Run(tc.name, func(t *testing.T) {
			email := uniqueEmail()
			if tc.account != nil {
				a := *tc.account
				a.email, a.hash = email, hashOf(t, registerPhrase)
				insertAccount(t, a)
			}
			forgetMailTotal(t, client)
			fillMailCount(t, client, totalCountKey, 299, 0)
			if err := s.Register(ctx, email, nil); err != nil {
				t.Fatalf("300通目の Register = %v, want nil", err)
			}
			if log.Len() != 0 {
				t.Errorf("上限に達する前のログ = %s, want 無し", log.String())
			}
			before := len(mailer.got)

			// 1回目は、宛先の1分の上限にも達している
			for range 2 {
				wantStatusError(t, s.Register(ctx, email, nil), 400, MessageMailBusy, "")
				wantStatusError(t, s.RequestPasswordReset(ctx, email), 400, MessageMailBusy, "")
				releaseRate(t, client, email)
			}
			if tc.account != nil && !tc.account.verified {
				wantStatusError(t, s.ResendEmailVerificationForLogin(ctx, email, registerPhrase), 400, MessageMailBusy, "")
			}
			if len(mailer.got) != before {
				t.Errorf("送ったメール = %d 通, want %d 通のまま", len(mailer.got), before)
			}
			wantMailCount(t, client, totalCountKey, 300)
			wantMailCount(t, client, addressCountKey+email, 1)
			if got := log.String(); !strings.Contains(got, `"level":"WARN","msg":"mail_total_limit_reached","limit":300`) || strings.Contains(got, email) {
				t.Errorf("ログ = %s, want メールアドレスを含まない mail_total_limit_reached", got)
			}
			log.Reset()

			if err := client.Del(ctx, totalCountKey).Err(); err != nil {
				t.Fatal(err)
			}
			fillMailCount(t, client, totalCountKey, 300, time.Hour+time.Minute)
			if err := s.Register(ctx, email, nil); err != nil || len(mailer.got) != before+1 {
				t.Errorf("1時間が過ぎたあとの Register = %v, 送ったメール = %d 通, want nil と %d 通", err, len(mailer.got), before+1)
			}
		})
	}
}

// TestMailLimit_CountsResetWithoutAccount は、アカウントの無いメールアドレスの再設定の申し込みも、メールを送らずに、
// 送ったときと同じだけ数えることを確かめる。
func TestMailLimit_CountsResetWithoutAccount(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	for range 2 {
		if err := s.RequestPasswordReset(t.Context(), email); err != nil {
			t.Fatalf("RequestPasswordReset = %v, want nil", err)
		}
	}
	wantMailCount(t, client, totalCountKey, 1)
	wantMailCount(t, client, addressCountKey+email, 1)
	assertTTL(t, client, "email-verification:rate:"+email, time.Minute)
	if len(mailer.got) != 0 {
		t.Errorf("送ったメール = %d 通, want 0通", len(mailer.got))
	}
}

// TestMailLimit_MailFailure は、メールを送れなかった1通を、宛先ごとにも全体でも数に残さないことを確かめる。
func TestMailLimit_MailFailure(t *testing.T) {
	s, client, mailer := newEmailVerificationService(t, completionNow, nil)
	email := uniqueEmail()
	mailer.err = errors.New("SES が断った")
	if err := s.Register(t.Context(), email, nil); !errors.Is(err, mailer.err) {
		t.Fatalf("Register = %v, want メールの誤り", err)
	}
	for _, key := range []string{totalCountKey, addressCountKey + email, "email-verification:rate:" + email} {
		if keyExists(t, client, key) {
			t.Errorf("%s が残った", key)
		}
	}
}

// TestMailLimit_OtherMails は、2段階認証の確認のコードと、登録の完了と、退会の完了のメールを、上限に達していても送り、
// 数えないことを確かめる。
func TestMailLimit_OtherMails(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newLoginService(t)
	email := uniqueEmail()
	insertAccount(t, testAccount{email: email, hash: hashOf(t, registerPhrase), twoFactor: true, verified: true, roles: []string{"USER"}, version: 0})
	registering, token := requestRegistration(t, s, mailer)
	fillMailCount(t, client, totalCountKey, 299, 0)
	fillMailCount(t, client, addressCountKey+email, 5, 0)
	fillMailCount(t, client, addressCountKey+registering, 4, 0)

	for i, send := range []func() error{
		func() error { _, err := s.Login(ctx, email, registerPhrase); return err },
		func() error {
			_, err := s.CompleteRegistration(ctx, CompleteRegistrationInput{Token: token, Username: "taro", Password: registerPhrase})
			return err
		},
		func() error { return s.SendUserDeletedMail(ctx, email, pgtype.Text{String: "taro", Valid: true}) },
	} {
		if err := send(); err != nil || len(mailer.got) != i+2 {
			t.Errorf("%d つ目のメール = %v, 送ったメール = %d 通, want nil と %d 通", i+1, err, len(mailer.got), i+2)
		}
	}
	wantMailCount(t, client, totalCountKey, 300)
	wantMailCount(t, client, addressCountKey+email, 5)
}

// TestMailLimit_RedisErrors は、送信数を数えられないときに、メールを送らずに誤りを返すことを確かめる。
func TestMailLimit_RedisErrors(t *testing.T) {
	closed := redisstore.New(redisstore.Options{Addr: testRedisAddr})
	if err := closed.Close(); err != nil {
		t.Fatal(err)
	}
	s := New(Deps{Redis: closed})
	send := func() error {
		t.Error("数えられないのに、メールを送った")
		return nil
	}
	if refusal, err := s.sendLimitedMail(t.Context(), "taro@example.com", send); err == nil || refusal != "" {
		t.Errorf("sendLimitedMail = %q, %v, want 誤り", refusal, err)
	}
	if ok, err := s.countInWindow(t.Context(), totalCountKey, "m", mailTotalLimit, mailCountWindow); err == nil || ok {
		t.Errorf("countInWindow = %v, %v, want 誤り", ok, err)
	}
	if refusal, err := s.acquireMailAddress(t.Context(), "taro@example.com", "m"); err == nil || refusal != "" {
		t.Errorf("acquireMailAddress = %q, %v, want 誤り", refusal, err)
	}
	if err := s.uncountInWindow(t.Context(), totalCountKey, "m"); err == nil {
		t.Error("uncountInWindow が誤りを返さない")
	}
}
