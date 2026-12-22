package users

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
)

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
			t.Fatalf("先の書き換えを動かせません: %v\n%s", err, sql)
		}
	}
	result := make(chan error, 1)
	go func() { result <- operation() }()
	holder := tx.Conn().PgConn().PID()
	deadline := time.Now().Add(10 * time.Second)
	for waiting := false; !waiting; time.Sleep(5 * time.Millisecond) {
		if err := testPool.QueryRow(ctx,
			`SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE $1::int = ANY(pg_blocking_pids(pid)))`, int64(holder)).Scan(&waiting); err != nil {
			t.Fatalf("待つ接続を調べられません: %v", err)
		}
		if time.Now().After(deadline) {
			t.Fatal("10秒待っても、操作が先の書き換えの確定を待ちません")
		}
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatalf("先の書き換えを確定できません: %v", err)
	}
	return <-result
}

// TestUsers_KeepEarlierChange は、利用者の情報を書き換える操作が、先の書き換えの確定を待ち、その結果を残して書くことと、
// 先の退会の確定を待つと、利用者を作り直さずに、利用者が居ないときの誤りを返すことを確かめる。
func TestUsers_KeepEarlierChange(t *testing.T) {
	env := newDeleteEnv(t, newTestS3(t))
	operations := []struct {
		name string
		user func(t *testing.T) uuid.UUID
		run  func(ctx context.Context, id uuid.UUID) error
		// deletes は、操作が終わると利用者の行が無くなるかである。
		deletes bool
	}{
		{"情報の更新", verifiedUser, func(ctx context.Context, id uuid.UUID) error {
			return env.users.UpdateUserInfo(ctx, UpdateInput{UserID: id, TwoFactorAuthEnabled: boolPtr(true)})
		}, false},
		{"パスワードの変更", verifiedUser, func(ctx context.Context, id uuid.UUID) error {
			return env.users.ChangePassword(ctx, id, deleteTestPassword, changedPhrase)
		}, false},
		{"メールアドレスとパスワードの設定", phraseOnlyUser, func(ctx context.Context, id uuid.UUID) error {
			return env.users.SetEmailAndPassword(ctx, SetEmailAndPasswordInput{UserID: id, Password: changedPhrase, CurrentPassword: ptr(deleteTestPassword)})
		}, false},
		{"連携の解除", verifiedUser, func(ctx context.Context, id uuid.UUID) error {
			return env.users.RemoveAuthProvider(ctx, id, "google")
		}, false},
		{"退会", verifiedUser, env.users.DeleteUser, true},
	}
	for _, op := range operations {
		if !op.deletes {
			t.Run(op.name+"/先の書き換えが残る", func(t *testing.T) {
				id := op.user(t)
				rename := []string{`UPDATE users SET username = '先の人' WHERE id = $1::uuid`}
				if err := duringChange(t, id, rename, func() error { return op.run(t.Context(), id) }); err != nil {
					t.Fatalf("操作の誤り = %v", err)
				}
				after := loadUser(t, id)
				if after.Row.Username.String != "先の人" {
					t.Errorf("名前 = %q、期待 = 先の書き換えの名前", after.Row.Username.String)
				}
				if after.Row.UpdatedAt != dbWallClock(testNow) {
					t.Errorf("updated_at = %v、期待 = 操作の時刻", after.Row.UpdatedAt)
				}
			})
		}
		t.Run(op.name+"/先の退会", func(t *testing.T) {
			id := op.user(t)
			remove := []string{
				`DELETE FROM user_auth_providers WHERE user_id = $1::uuid`,
				`DELETE FROM user_roles WHERE user_id = $1::uuid`,
				`DELETE FROM users WHERE id = $1::uuid`,
			}
			wantUserGone(t, duringChange(t, id, remove, func() error { return op.run(t.Context(), id) }))
			wantAccountRows(t, accountRows{user: id}, 0)
			if len(env.mailer.got) != 0 {
				t.Errorf("居ない利用者の操作でメールを %d 通送った", len(env.mailer.got))
			}
		})
	}
}

// TestChangePassword_KeepsPhraseWhenSessionsRemain は、ログインを続けるための値を消せないときに、誤りを返し、
// パスワードも世代の番号も変えないことを確かめる。
func TestChangePassword_KeepsPhraseWhenSessionsRemain(t *testing.T) {
	env := newDeleteEnv(t, nil)
	id := verifiedUser(t)
	insertTokenVersion(t, env, id, 0)
	tokens := login(t, env, id)
	before := loadUser(t, id)
	if err := env.redis.Close(); err != nil {
		t.Fatal(err)
	}

	err := env.users.ChangePassword(t.Context(), id, deleteTestPassword, changedPhrase)

	var e *auth.Error
	if err == nil || errors.As(err, &e) {
		t.Errorf("ChangePassword の誤り = %v、期待 = Redis の誤り", err)
	}
	wantUnchanged(t, id, before)
	if _, err := env.auth.VerifyAccessToken(t.Context(), tokens.AccessToken); err != nil {
		t.Errorf("ログインの状態の値の確かめ = %v、期待 = 使えるまま", err)
	}
}
