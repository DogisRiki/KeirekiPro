package auth

import (
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

func uniqueResetToken() string {
	return "reset-" + uuid.NewString()
}

func mustGetRaw(t *testing.T, client redis.UniversalClient, key string) string {
	t.Helper()
	got, err := client.Get(t.Context(), key).Result()
	if err != nil {
		t.Fatalf("GET %s: %v", key, err)
	}
	return got
}

// 確認のリンクから再設定の値を作るときは、確認のリンクの残りの時間を渡すので、置き場は有効な時間を決め打ちにしない。
func TestPasswordResetToken_TTL10Minutes(t *testing.T) {
	if passwordResetTokenValidity != 10*time.Minute {
		t.Errorf("再設定の値の有効な時間 = %v, want 10m0s", passwordResetTokenValidity)
	}
	s, client := newRedisService(t)
	for _, ttl := range []time.Duration{passwordResetTokenValidity, 3 * time.Minute} {
		token := uniqueResetToken()
		if err := s.storePasswordResetToken(t.Context(), token, uuid.New(), ttl); err != nil {
			t.Fatalf("storePasswordResetToken(%v): %v", ttl, err)
		}
		assertTTL(t, client, "password-reset:"+token, ttl)
	}
}

func TestPasswordResetToken_ValueIsUserID(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)

	t.Run("置いた値が利用者の ID の文字列である", func(t *testing.T) {
		token := uniqueResetToken()
		userID := uuid.New()
		if err := s.storePasswordResetToken(ctx, token, userID, passwordResetTokenValidity); err != nil {
			t.Fatalf("storePasswordResetToken: %v", err)
		}
		if got, want := mustGetRaw(t, client, "password-reset:"+token), userID.String(); got != want {
			t.Errorf("置いた値 = %q, want %q", got, want)
		}
		got, ok, err := s.findPasswordResetUserID(ctx, token)
		if err != nil || !ok || got != userID {
			t.Errorf("findPasswordResetUserID = %v, %v, %v, want %v, true, nil", got, ok, err, userID)
		}
	})

	t.Run("記録が無い", func(t *testing.T) {
		got, ok, err := s.findPasswordResetUserID(ctx, uniqueResetToken())
		if err != nil || ok || got != uuid.Nil {
			t.Errorf("findPasswordResetUserID = %v, %v, %v, want 無い", got, ok, err)
		}
	})

	// uuid.Parse が読む形は、backend が書かない形でも読む
	for _, tc := range []struct {
		name string
		raw  string
	}{
		{name: "値がハイフンの無い UUID", raw: `0a0d6b7d385d45a0bdb3ede0e6f3ea5d`},
		{name: "値が大文字の UUID", raw: `0A0D6B7D-385D-45A0-BDB3-EDE0E6F3EA5D`},
		{name: "値が波括弧で囲んだ UUID", raw: `{0a0d6b7d-385d-45a0-bdb3-ede0e6f3ea5d}`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			token := uniqueResetToken()
			userID := uuid.MustParse("0a0d6b7d-385d-45a0-bdb3-ede0e6f3ea5d")
			if err := client.Set(ctx, "password-reset:"+token, tc.raw, time.Minute).Err(); err != nil {
				t.Fatal(err)
			}
			got, ok, err := s.findPasswordResetUserID(ctx, token)
			if err != nil || !ok || got != userID {
				t.Errorf("findPasswordResetUserID = %v, %v, %v, want %v, true, nil", got, ok, err, userID)
			}
		})
	}

	t.Run("消す", func(t *testing.T) {
		token := uniqueResetToken()
		if err := s.storePasswordResetToken(ctx, token, uuid.New(), passwordResetTokenValidity); err != nil {
			t.Fatal(err)
		}
		if err := s.removePasswordResetToken(ctx, token); err != nil {
			t.Fatalf("removePasswordResetToken: %v", err)
		}
		if keyExists(t, client, "password-reset:"+token) {
			t.Error("消したあとも記録が残った")
		}
		if _, ok, err := s.findPasswordResetUserID(ctx, token); err != nil || ok {
			t.Errorf("消したあとの findPasswordResetUserID = %v, %v, want 無い", ok, err)
		}
		if err := s.removePasswordResetToken(ctx, token); err != nil {
			t.Errorf("無い記録の removePasswordResetToken: %v", err)
		}
	})

	// 値が UUID として読めないときは、500 で答える
	for _, tc := range []struct {
		name string
		raw  string
	}{
		{name: "値が閉じていない JSON の文字列", raw: `"0a0d6b7d-385d-45a0-bdb3-ede0e6f3ea5d`},
		{name: "値が JSON のオブジェクト", raw: `{"userId":"0a0d6b7d-385d-45a0-bdb3-ede0e6f3ea5d"}`},
		{name: "値が UUID でない文字列", raw: `not-a-uuid`},
		{name: "値が空の文字列", raw: ``},
	} {
		t.Run(tc.name, func(t *testing.T) {
			token := uniqueResetToken()
			if err := client.Set(ctx, "password-reset:"+token, tc.raw, time.Minute).Err(); err != nil {
				t.Fatal(err)
			}
			got, ok, err := s.findPasswordResetUserID(ctx, token)
			if err == nil {
				t.Errorf("findPasswordResetUserID = %v, %v, nil, want 誤り", got, ok)
			}
		})
	}
}

func TestPasswordResetToken_Errors(t *testing.T) {
	ctx := t.Context()
	t.Run("有効な時間が0以下", func(t *testing.T) {
		// 確認のリンクから再設定の値を作るときは、確認のリンクの残りの時間を渡すので、0以下の時間が届きうる。
		// そのときは、記録を置かずに誤りを返す
		s, client := newRedisService(t)
		for _, ttl := range []time.Duration{0, -time.Second} {
			token := uniqueResetToken()
			if err := s.storePasswordResetToken(ctx, token, uuid.New(), ttl); err == nil {
				t.Errorf("storePasswordResetToken(%v) が誤りを返さない", ttl)
			}
			if keyExists(t, client, "password-reset:"+token) {
				t.Errorf("有効な時間 %v で記録が置かれた", ttl)
			}
		}
	})
	t.Run("Redis", func(t *testing.T) {
		closed := redisstore.New(redisstore.Options{Addr: testRedisAddr})
		if err := closed.Close(); err != nil {
			t.Fatal(err)
		}
		s := New(Deps{Redis: closed})
		if err := s.storePasswordResetToken(ctx, "v", uuid.New(), passwordResetTokenValidity); err == nil {
			t.Error("storePasswordResetToken が誤りを返さない")
		}
		if _, _, err := s.findPasswordResetUserID(ctx, "v"); err == nil {
			t.Error("findPasswordResetUserID が誤りを返さない")
		}
		if err := s.removePasswordResetToken(ctx, "v"); err == nil {
			t.Error("removePasswordResetToken が誤りを返さない")
		}
	})
}

const resetLinkPrefix = "http://localhost:5173/password/reset/"

func mailedResetToken(t *testing.T, mailer *fakeSES, i int) string {
	t.Helper()
	body := mailedBody(t, mailer, i)
	_, rest, ok := strings.Cut(body, resetLinkPrefix)
	if !ok {
		t.Fatalf("本文 %q に再設定のリンクが無い", body)
	}
	token, _, _ := strings.Cut(rest, "\n")
	return strings.TrimSpace(token)
}

func storedPasswordHash(t *testing.T, id uuid.UUID) string {
	t.Helper()
	return readStoredRows(t, id).User.Password.String
}

func wantResetHash(t *testing.T, hash, phrase string) {
	t.Helper()
	cost, err := bcrypt.Cost([]byte(hash))
	if err != nil || cost != 10 || !strings.HasPrefix(hash, "$2a$10$") {
		t.Errorf("ハッシュ %q の強さ = %d, %v, want $2a$ の10", hash, cost, err)
	}
	if err := bcrypt.CompareHashAndPassword([]byte(hash), []byte(phrase)); err != nil {
		t.Errorf("ハッシュ %q が新しいパスワードと合わない: %v", hash, err)
	}
}

func wantClearSessionError(t *testing.T, err error, message string) {
	t.Helper()
	var e *Error
	if !errors.As(err, &e) {
		t.Fatalf("誤り = %v, want 401 の *Error", err)
	}
	if e.Status != 401 || e.Message != message || !e.ClearSession || e.Errors == nil || len(e.Errors) != 0 {
		t.Errorf("誤り = %+v, want 401 と文言 %q と Cookie を消させる印", e, message)
	}
}

func TestPasswordReset_ThenLogin(t *testing.T) {
	ctx := t.Context()
	s, client, mailer := newLoginService(t)
	email := uniqueEmail()
	oldPhrase, newPhrase := "Old-Phrase-1", "N3w-Phrase-2"
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, oldPhrase), verified: true, roles: []string{"USER"}, version: 0})

	if err := s.RequestPasswordReset(ctx, email); err != nil {
		t.Fatalf("RequestPasswordReset: %v", err)
	}
	if len(mailer.got) != 1 {
		t.Fatalf("メールの送り出し = %d 回, want 1 回", len(mailer.got))
	}
	if got := strings.Join(mailer.got[0].Destination.ToAddresses, ","); got != email {
		t.Errorf("宛先 = %q, want %q", got, email)
	}
	if got, want := deref(mailer.got[0].Message.Subject.Data), passwordResetMail(s.deps.App, "").subject; got != want {
		t.Errorf("件名 = %q, want %q", got, want)
	}
	token := mailedResetToken(t, mailer, 0)
	assertTTL(t, client, passwordResetKeyPrefix+token, 10*time.Minute)
	if got, ok, err := s.findPasswordResetUserID(ctx, token); err != nil || !ok || got != id {
		t.Fatalf("再設定の値の記録 = %s, %v, %v, want %s", got, ok, err, id)
	}

	if err := s.VerifyPasswordResetToken(ctx, token); err != nil {
		t.Fatalf("VerifyPasswordResetToken: %v", err)
	}
	if err := s.ResetPassword(ctx, token, newPhrase); err != nil {
		t.Fatalf("ResetPassword: %v", err)
	}
	wantResetHash(t, storedPasswordHash(t, id), newPhrase)

	res, err := s.Login(ctx, email, newPhrase)
	if err != nil {
		t.Fatalf("新しいパスワードの Login: %v", err)
	}
	wantSession(t, s, res.Session, id, []string{"USER"}, 1)
	_, err = s.Login(ctx, email, oldPhrase)
	wantStatusError(t, err, 400, MessageLoginFailed, "")
}

func TestPasswordReset_KeepsOtherColumns(t *testing.T) {
	ctx := t.Context()
	s, _, _ := newEmailVerificationService(t, completionNow, nil)
	id := uuid.New()
	u, providers := accountEmailUser(uniqueEmail())
	u.EmailVerifiedAt = oldStamp
	u.PendingEmail = someText(uniqueEmail())
	insertStoredUser(t, id, u, []string{"USER", "ADMIN"}, providers, 5)
	want := readStoredRows(t, id)
	token := "keep-" + uuid.NewString()
	if err := s.storePasswordResetToken(ctx, token, id, time.Minute); err != nil {
		t.Fatal(err)
	}

	if err := s.ResetPassword(ctx, token, "Kept-Columns-3"); err != nil {
		t.Fatalf("ResetPassword: %v", err)
	}
	got := readStoredRows(t, id)
	wantResetHash(t, got.User.Password.String, "Kept-Columns-3")
	now := dbWallClock(completionNow)
	want.User.Password = got.User.Password
	want.User.UpdatedAt = now
	want.Version = 6
	want.VersionAt = now.Time
	wantRows(t, id, want)
}

func TestPasswordReset_TokenSingleUse(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, "First-Phrase-1"), verified: true, version: 0})
	token := "once-" + uuid.NewString()
	if err := s.storePasswordResetToken(ctx, token, id, time.Minute); err != nil {
		t.Fatal(err)
	}
	if err := s.ResetPassword(ctx, token, "First-Phrase-2"); err != nil {
		t.Fatalf("1回目の ResetPassword: %v", err)
	}
	if keyExists(t, client, passwordResetKeyPrefix+token) {
		t.Error("使った再設定の値の記録が残った")
	}
	firstHash := storedPasswordHash(t, id)

	for _, tok := range []string{token, "never-" + uuid.NewString(), ""} {
		wantStatusError(t, s.VerifyPasswordResetToken(ctx, tok), 400, MessageInvalidResetLink, "")
		wantStatusError(t, s.ResetPassword(ctx, tok, "Second-Phrase-3"), 400, MessageInvalidResetLink, "")
	}
	if got := storedPasswordHash(t, id); got != firstHash {
		t.Errorf("断った再設定でハッシュが変わった: %q, want %q", got, firstHash)
	}
}

func TestPasswordReset_InvalidatesAllSessions(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	email := uniqueEmail()
	id := insertAccount(t, testAccount{email: email, hash: hashOf(t, "Device-Phrase-1"), verified: true, roles: []string{"USER"}, version: 4})
	var sessions []SessionTokens
	for range 2 {
		res, err := s.Login(ctx, email, "Device-Phrase-1")
		if err != nil {
			t.Fatalf("Login: %v", err)
		}
		sessions = append(sessions, res.Session)
	}
	token := "sessions-" + uuid.NewString()
	if err := s.storePasswordResetToken(ctx, token, id, time.Minute); err != nil {
		t.Fatal(err)
	}

	if err := s.ResetPassword(ctx, token, "Device-Phrase-2"); err != nil {
		t.Fatalf("ResetPassword: %v", err)
	}
	if v, _, found := tokenVersionRow(t, id); !found || v != 5 {
		t.Errorf("世代の番号 = %d, %v, want 5", v, found)
	}
	if keyExists(t, client, userRefreshKeyPrefix+id.String()) {
		t.Error("ログインを続けるための値の集合が残った")
	}
	for i, sess := range sessions {
		if keyExists(t, client, refreshTokenKeyPrefix+sess.RefreshToken) {
			t.Errorf("%d 台目のログインを続けるための値の記録が残った", i+1)
		}
		_, err := s.Refresh(ctx, sess.RefreshToken)
		wantStatusError(t, err, 401, MessageUnauthenticated, "")
		if _, err := s.VerifyAccessToken(ctx, sess.AccessToken); err == nil {
			t.Errorf("%d 台目のログインの状態の値がまだ使える", i+1)
		}
	}
}

func TestPasswordReset_RequestSame204(t *testing.T) {
	ctx := t.Context()

	t.Run("アカウントが無い", func(t *testing.T) {
		s, _, mailer := newLoginService(t)
		if err := s.RequestPasswordReset(ctx, uniqueEmail()); err != nil {
			t.Fatalf("RequestPasswordReset = %v, want nil", err)
		}
		if len(mailer.got) != 0 {
			t.Errorf("メールの送り出し = %d 回, want 0 回", len(mailer.got))
		}
	})

	t.Run("確認の済んでいないアカウント", func(t *testing.T) {
		s, _, mailer := newLoginService(t)
		email := uniqueEmail()
		id := insertAccount(t, testAccount{email: email, hash: hashOf(t, "Unverified-1"), version: -1})
		for range 2 {
			if err := s.RequestPasswordReset(ctx, email); err != nil {
				t.Fatalf("RequestPasswordReset = %v, want nil", err)
			}
		}
		if len(mailer.got) != 1 {
			t.Fatalf("メールの送り出し = %d 回, want 1 回(2回目は送り直せる間隔の中)", len(mailer.got))
		}
		if got := strings.Join(mailer.got[0].Destination.ToAddresses, ","); got != email {
			t.Errorf("宛先 = %q, want %q", got, email)
		}
		c, ok := s.readEmailVerificationToken(mailedToken(t, mailer, 0))
		if !ok || c.Purpose != purposePasswordReset || c.SubjectID != id || c.Email != email {
			t.Errorf("確認のリンク = %+v, %v, want 目的 PASSWORD_RESET と利用者 %s と %s", c, ok, id, email)
		}
		if strings.Contains(mailedBody(t, mailer, 0), resetLinkPrefix) {
			t.Error("確認の済んでいないアカウントに再設定のリンクを送った")
		}
	})
}

func TestPasswordReset_UserGoneClearSession(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	token := "gone-" + uuid.NewString()
	if err := s.storePasswordResetToken(ctx, token, uuid.New(), time.Minute); err != nil {
		t.Fatal(err)
	}
	if err := s.VerifyPasswordResetToken(ctx, token); err != nil {
		t.Errorf("VerifyPasswordResetToken = %v, want nil", err)
	}
	wantClearSessionError(t, s.ResetPassword(ctx, token, "Gone-Phrase-1"), MessageInvalidAccess)
	if !keyExists(t, client, passwordResetKeyPrefix+token) {
		t.Error("断った再設定で値の記録が消えた")
	}
}

func TestPasswordReset_StoredUserRejected(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, "Admin-Phrase-1"), verified: true, roles: []string{"ADMIN"}, version: 0})
	before := storedPasswordHash(t, id)
	token := "admin-" + uuid.NewString()
	if err := s.storePasswordResetToken(ctx, token, id, time.Minute); err != nil {
		t.Fatal(err)
	}
	var e *Error
	if err := s.ResetPassword(ctx, token, "Admin-Phrase-2"); !errors.As(err, &e) || e.Status != 400 {
		t.Fatalf("ResetPassword = %v, want 400 の *Error", err)
	}
	if got := storedPasswordHash(t, id); got != before {
		t.Errorf("ハッシュが変わった: %q, want %q", got, before)
	}
	if !keyExists(t, client, passwordResetKeyPrefix+token) {
		t.Error("断った再設定で値の記録が消えた")
	}
}

func TestPasswordReset_RollsBackWhenSessionsRemain(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, "Rollback-1"), verified: true, version: 7})
	before := storedPasswordHash(t, id)
	// 集合のキーに文字列を置き、集合として読めなくする
	if err := client.Set(ctx, userRefreshKeyPrefix+id.String(), "not-a-set", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	token := "rollback-" + uuid.NewString()
	if err := s.storePasswordResetToken(ctx, token, id, time.Minute); err != nil {
		t.Fatal(err)
	}
	if err := s.ResetPassword(ctx, token, "Rollback-2"); err == nil {
		t.Fatal("ResetPassword が誤りを返さない")
	}
	if got := storedPasswordHash(t, id); got != before {
		t.Errorf("ハッシュが取り消されない: %q, want %q", got, before)
	}
	if v, _, _ := tokenVersionRow(t, id); v != 7 {
		t.Errorf("世代の番号 = %d, want 7(取り消し)", v)
	}
	if keyExists(t, client, passwordResetKeyPrefix+token) {
		t.Error("再設定の値の記録が残った(消したままにする)")
	}
}

func TestPasswordReset_BrokenRecord(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	token := "broken-" + uuid.NewString()
	if err := client.Set(ctx, passwordResetKeyPrefix+token, `"not-a-uuid"`, time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	var e *Error
	for name, err := range map[string]error{
		"VerifyPasswordResetToken": s.VerifyPasswordResetToken(ctx, token),
		"ResetPassword":            s.ResetPassword(ctx, token, "Broken-Phrase-1"),
	} {
		if !errors.Is(err, errPasswordResetUserID) || errors.As(err, &e) {
			t.Errorf("%s = %v, want 500 になる誤り", name, err)
		}
	}
}

func TestPasswordReset_MailFailure(t *testing.T) {
	ctx := t.Context()
	s, _, mailer := newLoginService(t)
	email := uniqueEmail()
	insertAccount(t, testAccount{email: email, hash: hashOf(t, "Mail-Phrase-1"), verified: true, version: 0})
	mailer.err = errors.New("SES が断った")
	if err := s.RequestPasswordReset(ctx, email); err == nil {
		t.Fatal("RequestPasswordReset が誤りを返さない")
	}
	if len(mailer.got) != 1 {
		t.Errorf("メールの送り出し = %d 回, want 1 回", len(mailer.got))
	}
}
