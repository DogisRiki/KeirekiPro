package auth

import (
	"context"
	"crypto/rand"
	"errors"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// queryHook は、名前が name の sqlc の問い合わせが終わるたびに、run を動かす pgx の Tracer である。
// 操作の途中の決まった所に、ほかの操作の書き換えを差し込むために使う。run は、別の接続の束を使う。
type queryHook struct {
	name  string
	run   func()
	calls int
}

type queryHookKey struct{}

func (h *queryHook) TraceQueryStart(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryStartData) context.Context {
	return context.WithValue(ctx, queryHookKey{}, strings.HasPrefix(data.SQL, "-- name: "+h.name+" "))
}

func (h *queryHook) TraceQueryEnd(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryEndData) {
	if hit, _ := ctx.Value(queryHookKey{}).(bool); hit {
		h.calls++
		h.run()
	}
}

// newPool は、テストの Postgres につなぐ、接続の最大が size の接続の束を作る。hook が nil でなければ、問い合わせに付ける。
func newPool(t *testing.T, size int32, hook *queryHook) *pgxpool.Pool {
	t.Helper()
	cfg := testPool.Config()
	cfg.MaxConns = size
	if hook != nil {
		cfg.ConnConfig.Tracer = hook
	}
	pool, err := pgxpool.NewWithConfig(t.Context(), cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	return pool
}

// execSQL は、testPool で文を1つ動かす。
func execSQL(t *testing.T, sql string, args ...any) {
	t.Helper()
	if _, err := testPool.Exec(t.Context(), sql, args...); err != nil {
		t.Errorf("文を動かせない: %v\n%s", err, sql)
	}
}

// removeUser は、利用者 id の行を消す。
func removeUser(t *testing.T, id uuid.UUID) {
	t.Helper()
	for _, sql := range deleteUser {
		execSQL(t, sql, id.String())
	}
}

// duringChange は、ほかのプロセスの代わりに、statements($1 は利用者 id)を1つのトランザクションで動かしたまま
// operation を始め、operation がその確定を待つのを確かめてから確定し、operation の誤りを返す。
func duringChange(t *testing.T, id uuid.UUID, statements []string, operation func() error) error {
	t.Helper()
	ctx := t.Context()
	tx, err := testPool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(ctx)) }()
	for _, sql := range statements {
		if _, err := tx.Exec(ctx, sql, id.String()); err != nil {
			t.Fatalf("先の書き換えを動かせない: %v\n%s", err, sql)
		}
	}
	result := make(chan error, 1)
	go func() { result <- operation() }()
	holder := tx.Conn().PgConn().PID()
	waitFor(t, "操作が、先の書き換えの確定を待つ", func() bool {
		var waiting bool
		if err := testPool.QueryRow(ctx,
			`SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE $1::int = ANY(pg_blocking_pids(pid)))`, int64(holder)).Scan(&waiting); err != nil {
			t.Fatalf("待つ接続を調べられない: %v", err)
		}
		return waiting
	})
	if err := tx.Commit(ctx); err != nil {
		t.Fatalf("先の書き換えを確定できない: %v", err)
	}
	return <-result
}

// 先の書き換えの文である。$1 は利用者の ID である。
var (
	renameUser = []string{`UPDATE users SET username = '先の人' WHERE id = $1::uuid`}
	deleteUser = []string{
		`DELETE FROM user_auth_providers WHERE user_id = $1::uuid`,
		`DELETE FROM user_roles WHERE user_id = $1::uuid`,
		`DELETE FROM users WHERE id = $1::uuid`,
	}
)

// TestUserTurn_KeepsEarlierChange は、ほかのプロセスの書き換えの確定を待った操作が、その結果を残して書くことと、
// 先の退会の確定を待った操作が、利用者を作り直さずに、利用者が居ないときの誤りを返すことを確かめる。
func TestUserTurn_KeepsEarlierChange(t *testing.T) {
	ctx := t.Context()
	s, _, _ := newLoginService(t)
	operations := []struct {
		name string
		// start は、利用者の行 u を、操作を受けられる形に直し、操作を返す。
		start func(t *testing.T, id uuid.UUID, u *userRow) func() error
		gone  func(t *testing.T, err error)
	}{
		{
			"パスワードの再設定",
			func(t *testing.T, id uuid.UUID, _ *userRow) func() error {
				token := uuid.NewString()
				if err := s.storePasswordResetToken(ctx, token, id, time.Minute); err != nil {
					t.Fatal(err)
				}
				return func() error { return s.ResetPassword(ctx, token, "Changed-Phrase-2") }
			},
			func(t *testing.T, err error) {
				var e *Error
				if !errors.As(err, &e) || e.Status != 401 || e.Message != MessageInvalidAccess || !e.ClearSession {
					t.Errorf("誤り = %v, want Cookie を消させる 401", err)
				}
			},
		},
		{
			"メールアドレスの確認",
			func(_ *testing.T, id uuid.UUID, u *userRow) func() error {
				return func() error { return s.verifyAccountEmail(ctx, id, u.Email.String) }
			},
			func(t *testing.T, err error) { wantBusinessError(t, err, MessageInvalidVerificationLink) },
		},
		{
			"設定待ちのメールアドレスの確認",
			func(_ *testing.T, id uuid.UUID, u *userRow) func() error {
				email := uniqueEmail()
				*u, _ = pendingEmailUser(email)
				return func() error { return s.promotePendingEmail(ctx, id, email) }
			},
			func(t *testing.T, err error) { wantBusinessError(t, err, MessageInvalidVerificationLink) },
		},
	}
	for _, op := range operations {
		insert := func(t *testing.T) (uuid.UUID, func() error) {
			id := uuid.New()
			u, _ := accountEmailUser(uniqueEmail())
			run := op.start(t, id, &u)
			insertStoredUser(t, id, u, []string{"USER"}, nil, 0)
			return id, run
		}
		t.Run(op.name+"/先の書き換えが残る", func(t *testing.T) {
			id, run := insert(t)
			if err := duringChange(t, id, renameUser, run); err != nil {
				t.Fatalf("操作の誤り = %v", err)
			}
			got := readStoredRows(t, id)
			if got.User.Username.String != "先の人" {
				t.Errorf("名前 = %q, want 先の書き換えの名前", got.User.Username.String)
			}
			if got.User.UpdatedAt == oldStamp {
				t.Error("操作の書き換えが残っていない")
			}
		})
		t.Run(op.name+"/先の退会", func(t *testing.T) {
			id, run := insert(t)
			op.gone(t, duringChange(t, id, deleteUser, run))
			wantRows(t, id, noRows)
		})
	}
}

// TestUserTurn_WaitsWithoutConnection は、1人の利用者の操作が、接続の束の接続より多く順番を待つ間も、どの操作も
// 接続を取らず、ほかの利用者の操作が終わることを確かめる。
func TestUserTurn_WaitsWithoutConnection(t *testing.T) {
	ctx, cancel := context.WithTimeout(t.Context(), 20*time.Second)
	defer cancel()
	s, _, _ := newLoginService(t)
	s.deps.Pool = newPool(t, 2, nil)
	busy, other := insertTestUser(t, 0), insertTestUser(t, 0)
	write := func(id uuid.UUID) error {
		return s.inUserTransaction(ctx, id, func(q *sqlcgen.Queries) error { return s.BumpTokenVersion(ctx, q, id) })
	}

	done, err := s.turns.Wait(ctx, busy)
	if err != nil {
		t.Fatal(err)
	}
	const waiting = 10
	results := make(chan error, waiting)
	for i := range waiting {
		go func() {
			if i%2 == 0 {
				results <- write(busy)
				return
			}
			results <- s.invalidateSessions(ctx, busy)
		}()
	}
	waitFor(t, "すべての操作が順番待ちに入る", func() bool { return turnMembers(s.turns, busy) == waiting+1 })
	if n := s.deps.Pool.Stat().AcquiredConns(); n != 0 {
		t.Errorf("順番を待つ操作が取った接続 = %d 本, want 0", n)
	}
	if err := write(other); err != nil {
		t.Errorf("ほかの利用者の操作 = %v", err)
	}
	done()
	for range waiting {
		if err := <-results; err != nil {
			t.Errorf("順番を待った操作 = %v", err)
		}
	}
	if v, _, err := s.tokenState(ctx, busy); err != nil || v != waiting {
		t.Errorf("世代の番号 = %d, %v, want %d", v, err, waiting)
	}
}

// TestResetPassword_SameLinkTwice は、同じ再設定のリンクの要求が2つ同時に届くと、先の1つだけがパスワードを変え、
// 後の1つをリンクの無効の文言で断ることを確かめる。
func TestResetPassword_SameLinkTwice(t *testing.T) {
	ctx := t.Context()
	s, _, _ := newLoginService(t)
	id := insertAccount(t, testAccount{email: uniqueEmail(), hash: hashOf(t, javaSamplePhrase), verified: true, version: 0})
	token := uuid.NewString()
	if err := s.storePasswordResetToken(ctx, token, id, time.Minute); err != nil {
		t.Fatal(err)
	}

	done, err := s.turns.Wait(ctx, id)
	if err != nil {
		t.Fatal(err)
	}
	type reset struct {
		phrase string
		err    error
	}
	results := make(chan reset, 2)
	for _, phrase := range []string{"First-Phrase-2", "Second-Phrase-3"} {
		go func() { results <- reset{phrase, s.ResetPassword(ctx, token, phrase)} }()
	}
	waitFor(t, "2つの再設定が順番待ちに入る", func() bool { return turnMembers(s.turns, id) == 3 })
	done()

	first, second := <-results, <-results
	if first.err != nil {
		first, second = second, first
	}
	if first.err != nil {
		t.Fatalf("2つとも断られた: %v, %v", first.err, second.err)
	}
	wantBusinessError(t, second.err, MessageInvalidResetLink)
	wantResetHash(t, storedPasswordHash(t, id), first.phrase)
}

// TestLogin_AccountChangedMeanwhile は、ログインの処理の途中でパスワードの変更か退会が終わると、パスワードが違うときと
// 同じ文言で断ることと、読み直したあとにログインの状態がすべて使えなくなると、発行した値も使えないことを確かめる。
func TestLogin_AccountChangedMeanwhile(t *testing.T) {
	newLogin := func(t *testing.T, query string, change func(id uuid.UUID)) (*Service, string) {
		s, _, _ := newLoginService(t)
		email := uniqueEmail()
		id := insertAccount(t, testAccount{email: email, hash: hashOf(t, javaSamplePhrase), verified: true, roles: []string{"USER"}, version: 0})
		s.deps.Pool = newPool(t, 2, &queryHook{name: query, run: func() { change(id) }})
		return s, email
	}
	for _, tc := range []struct {
		name   string
		change func(id uuid.UUID)
	}{
		{"パスワードの変更", func(id uuid.UUID) {
			execSQL(t, `UPDATE users SET password = $2 WHERE id = $1::uuid`, id.String(), *hashOf(t, "Changed-Phrase-2"))
		}},
		{"退会", func(id uuid.UUID) { removeUser(t, id) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s, email := newLogin(t, "GetUserRowsByEmail", tc.change)
			res, err := s.Login(t.Context(), email, javaSamplePhrase)
			wantBusinessError(t, err, MessageLoginFailed)
			if res != (LoginResult{}) {
				t.Errorf("Login の結果 = %+v, want 空", res)
			}
		})
	}
	t.Run("読み直したあとにログインの状態をすべて使えなくする", func(t *testing.T) {
		s, email := newLogin(t, "GetUserRowsByID", func(id uuid.UUID) {
			execSQL(t, `UPDATE user_token_versions SET token_version = token_version + 1 WHERE user_id = $1::uuid`, id.String())
		})
		res, err := s.Login(t.Context(), email, javaSamplePhrase)
		if err != nil {
			t.Fatalf("Login: %v", err)
		}
		if _, err := s.VerifyAccessToken(t.Context(), res.Session.AccessToken); !errors.Is(err, ErrInvalidToken) {
			t.Errorf("ログインの状態の値の確かめ = %v, want ErrInvalidToken", err)
		}
		_, err = s.Refresh(t.Context(), res.Session.RefreshToken)
		wantStatusError(t, err, 401, MessageUnauthenticated, "")
	})
}

// TestVerifyTwoFactor_PasswordChangedMeanwhile は、確認のコードを待つ間にパスワードが変わると、正しいコードでも
// 途中の記録の無効の文言で断ることと、ほかの端末のログアウトと、照合用の値の無い途中の記録では断らないことを確かめる。
func TestVerifyTwoFactor_PasswordChangedMeanwhile(t *testing.T) {
	ctx := t.Context()
	start := func(t *testing.T) (*Service, uuid.UUID, string) {
		s, _, _ := newLoginService(t)
		email := uniqueEmail()
		id := insertAccount(t, testAccount{email: email, hash: hashOf(t, javaSamplePhrase), twoFactor: true, verified: true, roles: []string{"USER"}, version: 0})
		res, err := s.Login(ctx, email, javaSamplePhrase)
		if err != nil {
			t.Fatalf("Login: %v", err)
		}
		return s, id, res.TwoFactorChallenge
	}
	t.Run("パスワードの変更", func(t *testing.T) {
		s, id, challenge := start(t)
		// 同じ文字列から作り直したハッシュでも、変更として扱う
		execSQL(t, `UPDATE users SET password = $2 WHERE id = $1::uuid`, id.String(), *hashOf(t, javaSamplePhrase))
		tokens, err := s.VerifyTwoFactor(ctx, challenge, twoFactorTestCode)
		wantBusinessError(t, err, MessageInvalidTwoFactorSession)
		if tokens != (SessionTokens{}) {
			t.Errorf("ログインの状態の値 = %+v, want 空", tokens)
		}
	})
	t.Run("ほかの端末のログアウト", func(t *testing.T) {
		s, id, challenge := start(t)
		if err := s.invalidateSessions(ctx, id); err != nil {
			t.Fatal(err)
		}
		tokens, err := s.VerifyTwoFactor(ctx, challenge, twoFactorTestCode)
		if err != nil {
			t.Fatalf("VerifyTwoFactor: %v", err)
		}
		wantSession(t, s, tokens, id, []string{"USER"}, 1)
	})
	t.Run("照合用の値の無い途中の記録", func(t *testing.T) {
		s, id, _ := start(t)
		old := strings.ReplaceAll(uuid.NewString(), "-", "")
		if err := s.putTwoFactorChallenge(ctx, old, twoFactorChallenge{UserID: id}, time.Minute); err != nil {
			t.Fatal(err)
		}
		tokens, err := s.VerifyTwoFactor(ctx, old, twoFactorTestCode)
		if err != nil {
			t.Fatalf("VerifyTwoFactor: %v", err)
		}
		wantSession(t, s, tokens, id, []string{"USER"}, 0)
	})
}

// TestRefresh_InvalidatedMeanwhile は、世代の番号を照らしたあとにログインの状態がすべて使えなくなると、発行した値も
// 使えないことと、利用者が居なければ、値を消してから 401 で断ることを確かめる。
func TestRefresh_InvalidatedMeanwhile(t *testing.T) {
	ctx := t.Context()
	s, client, _ := newLoginService(t)
	start := func(t *testing.T) (uuid.UUID, string) {
		id := insertTestUser(t, 0)
		value, err := s.issueRefreshToken(ctx, id, []string{"USER"}, 0)
		if err != nil {
			t.Fatal(err)
		}
		return id, value
	}
	t.Run("番号を照らしたあとに、ログインの状態をすべて使えなくする", func(t *testing.T) {
		id, value := start(t)
		changed := *s
		changed.deps.Pool = newPool(t, 2, &queryHook{name: "GetExistingUserTokenVersion", run: func() {
			execSQL(t, `UPDATE user_token_versions SET token_version = token_version + 1 WHERE user_id = $1::uuid`, id.String())
		}})
		access, err := changed.Refresh(ctx, value)
		if err != nil {
			t.Fatalf("Refresh: %v", err)
		}
		if _, err := s.VerifyAccessToken(ctx, access); !errors.Is(err, ErrInvalidToken) {
			t.Errorf("ログインの状態の値の確かめ = %v, want ErrInvalidToken", err)
		}
	})
	t.Run("利用者が居ない", func(t *testing.T) {
		id, value := start(t)
		removeUser(t, id)
		_, err := s.Refresh(ctx, value)
		wantStatusError(t, err, 401, MessageUnauthenticated, "")
		if keyExists(t, client, refreshTokenKeyPrefix+value) {
			t.Error("居ない利用者の値が残っている")
		}
	})
}

// TestHandleOIDCCallback_AccountChangedMeanwhile は、外部のログインが、アカウントの先の書き換えの確定を待ち、
// その結果を残してログインを終えることと、待つ間に退会が終わると新しいアカウントでログインすることと、
// 探し直すたびに別のアカウントになれば、失敗にすることを確かめる。
func TestHandleOIDCCallback_AccountChangedMeanwhile(t *testing.T) {
	start := func(t *testing.T) (*Service, uuid.UUID, string, func() OIDCCallbackResult) {
		s, _, _, f := newOIDCCallbackService(t, rand.Read)
		id, email, sub := uuid.New(), uniqueEmail(), uuid.NewString()
		u, _ := accountEmailUser(email)
		u.TwoFactor, u.EmailVerifiedAt = false, oldStamp
		insertStoredUser(t, id, u, []string{"USER"}, []providerRow{{
			ID: uuid.New(), Name: "google", ProviderUserID: sub, CreatedAt: oldStamp, UpdatedAt: oldStamp,
		}}, 3)
		f.reply("/google/token", jsonReply(oidcGrantReply))
		f.reply("/google/userinfo", jsonReply(googleUserInfo(sub, email)))
		state := putOIDCSession(t, s, "google")
		return s, id, sub, func() OIDCCallbackResult { return callback(t, s, state) }
	}
	t.Run("先の書き換えが残る", func(t *testing.T) {
		s, id, _, run := start(t)
		var got OIDCCallbackResult
		statements := append(slices.Clone(renameUser), `UPDATE user_token_versions SET token_version = token_version + 1 WHERE user_id = $1::uuid`)
		if err := duringChange(t, id, statements, func() error { got = run(); return got.Cause }); err != nil {
			t.Fatalf("外部のログインの誤り = %v", err)
		}
		wantLoggedIn(t, s, got, id, []string{"USER"}, 4)
		if name := readStoredRows(t, id).User.Username.String; name != "先の人" {
			t.Errorf("名前 = %q, want 先の書き換えの名前", name)
		}
	})
	t.Run("先の退会", func(t *testing.T) {
		s, id, sub, run := start(t)
		var got OIDCCallbackResult
		if err := duringChange(t, id, deleteUser, func() error { got = run(); return got.Cause }); err != nil {
			t.Fatalf("外部のログインの誤り = %v", err)
		}
		wantRows(t, id, noRows)
		var created string
		if err := testPool.QueryRow(t.Context(), `SELECT user_id::text FROM user_auth_providers WHERE provider_user_id = $1`, sub).Scan(&created); err != nil {
			t.Fatalf("新しいアカウントの連携を読めない: %v", err)
		}
		wantLoggedIn(t, s, got, uuid.MustParse(created), []string{"USER"}, 0)
	})
	t.Run("探し直すたびに別のアカウントになる", func(t *testing.T) {
		s, id, sub, run := start(t)
		owners := []uuid.UUID{insertTestUser(t, 0), id}
		hook := &queryHook{name: "LockUser"}
		hook.run = func() {
			execSQL(t, `UPDATE user_auth_providers SET user_id = $1::uuid WHERE provider_user_id = $2`, owners[(hook.calls-1)%2].String(), sub)
		}
		s.deps.Pool = newPool(t, 2, hook)
		wantFailure(t, run(), loginFailedURL(t))
		if hook.calls != oidcLoginAttempts {
			t.Errorf("アカウントを探した回数 = %d, want %d", hook.calls, oidcLoginAttempts)
		}
	})
}
