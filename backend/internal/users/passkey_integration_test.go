package users

import (
	"reflect"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
)

func insertPasskey(t *testing.T, id uuid.UUID, name string, createdAt, lastUsedAt pgtype.Timestamp) uuid.UUID {
	t.Helper()
	passkeyID, credentialID := uuid.New(), uuid.New()
	if _, err := testPool.Exec(t.Context(),
		`INSERT INTO user_passkeys (id, user_id, credential_id, public_key, algorithm, sign_count, transports, aaguid, backup_eligible, backup_state, name, created_at, last_used_at)
		 VALUES ($1::uuid, $2::uuid, $3, '\x00', -7, 0, '{}', $3, false, false, $4, $5, $6)`,
		passkeyID.String(), id.String(), credentialID[:], name, createdAt, lastUsedAt); err != nil {
		t.Fatalf("パスキーの行を足せません: %v", err)
	}
	return passkeyID
}

// TestGetUserInfo_Passkeys は、本人のパスキーだけを、登録した順に返すことを確かめる。
func TestGetUserInfo_Passkeys(t *testing.T) {
	first, second := dbWallClock(testNow.Add(-48*time.Hour)), dbWallClock(testNow.Add(-24*time.Hour))
	id := insertUser(t, userRow{Email: someText("a@example.com"), EmailVerifiedAt: oldStamp})
	newer := insertPasskey(t, id, "iPhone の Safari", second, pgtype.Timestamp{})
	older := insertPasskey(t, id, "Windows の Chrome", first, second)
	insertPasskey(t, insertUser(t, userRow{}), "Mac の Safari", first, pgtype.Timestamp{})

	got, err := userInfoService(t).GetUserInfo(t.Context(), id)
	if err != nil {
		t.Fatalf("GetUserInfo: %v", err)
	}
	if len(got.Passkeys) != 2 {
		t.Fatalf("パスキー = %+v、期待 = 2つ", got.Passkeys)
	}
	a, b := got.Passkeys[0], got.Passkeys[1]
	if a.ID != older || a.Name != "Windows の Chrome" || !a.CreatedAt.Equal(first.Time) || a.LastUsedAt == nil || !a.LastUsedAt.Equal(second.Time) {
		t.Errorf("1つ目 = %+v、期待 = 先に登録した、使ったことのあるパスキー", a)
	}
	if b.ID != newer || b.Name != "iPhone の Safari" || !b.CreatedAt.Equal(second.Time) || b.LastUsedAt != nil {
		t.Errorf("2つ目 = %+v、期待 = 後に登録した、使ったことの無いパスキー", b)
	}
}

// TestRemoveAuthProvider_WithPasskey は、パスキーを、最後の連携を解除するための条件ではパスワードの代わりに数え、
// 失くしたときに登録し直せる確認済みのメールアドレスが無ければ、解除を断ることを確かめる。
func TestRemoveAuthProvider_WithPasskey(t *testing.T) {
	s := providerService()
	id := insertUser(t, userRow{Email: someText("a@example.com"), EmailVerifiedAt: oldStamp}, "google")
	insertPasskey(t, id, "Mac の Safari", oldStamp, pgtype.Timestamp{})
	if err := s.RemoveAuthProvider(t.Context(), id, "google"); err != nil {
		t.Errorf("確認済みのメールアドレスとパスキーがある利用者の解除 = %v、期待 = nil", err)
	}
	if names := providerNames(loadUser(t, id)); len(names) != 0 {
		t.Errorf("残った連携 = %v、期待 = 無し", names)
	}

	unverified := insertUser(t, userRow{Email: someText("a@example.com")}, "google")
	insertPasskey(t, unverified, "Mac の Safari", oldStamp, pgtype.Timestamp{})
	before := loadUser(t, unverified)
	wantFieldError(t, s.RemoveAuthProvider(t.Context(), unverified, "google"), MessageProviderLastOne)
	wantUnchanged(t, unverified, before)
}

// TestUpdateUserInfo_TwoFactorWithPasskey は、パスキーを登録した管理者が2段階認証を使わない設定を送れることと、
// パスワードが無いので使う設定にはできないことを確かめる。
func TestUpdateUserInfo_TwoFactorWithPasskey(t *testing.T) {
	s := userInfoService(t)
	id := adminUser(t)
	insertPasskey(t, id, "Mac の Safari", oldStamp, pgtype.Timestamp{})
	if _, err := testPool.Exec(t.Context(), `UPDATE users SET password = NULL, two_factor_auth_enabled = false WHERE id = $1::uuid`, id.String()); err != nil {
		t.Fatal(err)
	}
	if err := s.UpdateUserInfo(t.Context(), UpdateInput{UserID: id, TwoFactorAuthEnabled: boolPtr(false)}); err != nil {
		t.Errorf("使わない設定 = %v、期待 = nil", err)
	}
	before := loadUser(t, id)
	err := s.UpdateUserInfo(t.Context(), UpdateInput{UserID: id, TwoFactorAuthEnabled: boolPtr(true)})
	wantInputErrors(t, err, map[string][]string{"twoFactorAuthEnabled": {MessageTwoFactorPrerequisiteMissing}})
	if after := loadUser(t, id); !reflect.DeepEqual(after, before) {
		t.Errorf("断ったのに行が変わった\n 前: %+v\n 後: %+v", before, after)
	}
}
