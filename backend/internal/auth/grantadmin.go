package auth

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// ErrGrantAdminUserNotFound は、管理者にするメールアドレスの利用者が居ないことを表す。
var ErrGrantAdminUserNotFound = errors.New("auth: このメールアドレスの利用者が居ないので、管理者にしない")

// ErrGrantAdminNeedsTwoFactor は、管理者にする利用者の2段階認証が無効なことを表す。2段階認証が無効な管理者は
// ログインを断られる(loadAccountByEmail)ので、役割を付けると、その利用者がログインできなくなる。
var ErrGrantAdminNeedsTwoFactor = errors.New("auth: 利用者の2段階認証が無効なので、管理者にしない。画面の設定で2段階認証を有効にしてから付け直してください")

// GrantAdminResult は、GrantAdmin が役割を付けた結果である。
type GrantAdminResult struct {
	// UserID は、管理者にした利用者の ID である。
	UserID uuid.UUID
	// Granted は、役割をこの呼び出しで付けたときに真、すでに付いていたときに偽である。
	Granted bool
}

// GrantAdmin は、メールアドレスが email の利用者に、役割 ADMIN を付ける。メールアドレスは、ログインと同じく、そのまま照らす。
//   - すでに ADMIN を持つ利用者なら、何も変えずに Granted を偽で返す
//   - 利用者が居ないときは ErrGrantAdminUserNotFound を、2段階認証が無効なときは ErrGrantAdminNeedsTwoFactor を返し、何も変えない
//
// 返す誤りには、メールアドレスを書かない。
func GrantAdmin(ctx context.Context, pool *pgxpool.Pool, email string) (GrantAdminResult, error) {
	tx, err := pool.Begin(ctx)
	if err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: トランザクションを始められない: %w", err)
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(ctx)) }()
	q := sqlcgen.New(tx)

	found, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: email, Valid: true})
	if err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	if len(found) == 0 {
		return GrantAdminResult{}, ErrGrantAdminUserNotFound
	}
	id := found[0].UID
	// ロックと読み取りを別の文にする。ロックを待ったあとの文は、先の操作が確定した行を読むためである。
	if err := q.LockUser(ctx, id); err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: 利用者の行をロックできない: %w", err)
	}
	rows, err := q.GetUserRowsByID(ctx, id)
	if err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	if len(rows) == 0 {
		return GrantAdminResult{}, ErrGrantAdminUserNotFound
	}
	result := GrantAdminResult{UserID: id.Bytes}
	for _, r := range rows {
		if r.RName.Valid && r.RName.String == adminRole {
			return result, nil
		}
	}
	if !rows[0].UTwoFactorAuthEnabled {
		return GrantAdminResult{}, ErrGrantAdminNeedsTwoFactor
	}
	if err := q.InsertUserRole(ctx, sqlcgen.InsertUserRoleParams{UserID: id, RoleName: adminRole}); err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: 役割を付けられない: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: トランザクションを確定できない: %w", err)
	}
	result.Granted = true
	return result, nil
}
