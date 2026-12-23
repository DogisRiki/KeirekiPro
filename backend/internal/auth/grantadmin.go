package auth

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// ErrGrantAdminUserNotFound は、管理者の役割を付けるか外すメールアドレスの利用者が居ないことを表す。
var ErrGrantAdminUserNotFound = errors.New("auth: このメールアドレスの利用者が居ないので、何も変えない")

// ErrGrantAdminNeedsPasskey は、管理者にする利用者がパスキーを登録していないことを表す。管理者はパスキーでしか
// ログインできないので、役割を付けると、その利用者がログインできなくなる。
var ErrGrantAdminNeedsPasskey = errors.New("auth: 利用者がパスキーを登録していないので、管理者にしない。画面の設定でパスキーを登録してから付け直してください")

// GrantAdminResult は、GrantAdmin が役割を付けた結果である。
type GrantAdminResult struct {
	// UserID は、管理者にした利用者の ID である。
	UserID uuid.UUID
	// Granted は、役割をこの呼び出しで付けたときに真、すでに付いていたときに偽である。
	Granted bool
}

// GrantAdmin は、メールアドレスが email の利用者に、役割 ADMIN を付ける。メールアドレスは、ログインと同じく、そのまま照らす。
// 役割を付けたら、それまでのログインの状態をすべて使えなくする。Google と GitHub でログインした状態のまま、管理者の操作をさせないためである。
//   - すでに ADMIN を持つ利用者なら、何も変えずに Granted を偽で返す
//   - 利用者が居ないときは ErrGrantAdminUserNotFound を、パスキーが無いときは ErrGrantAdminNeedsPasskey を返し、何も変えない
//
// 返す誤りには、メールアドレスを書かない。
func GrantAdmin(ctx context.Context, pool *pgxpool.Pool, email string) (GrantAdminResult, error) {
	tx, err := pool.Begin(ctx)
	if err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: トランザクションを始められない: %w", err)
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(ctx)) }()
	q := sqlcgen.New(tx)

	rows, err := lockUserByEmail(ctx, q, email)
	if err != nil {
		return GrantAdminResult{}, err
	}
	id := rows[0].UID
	result := GrantAdminResult{UserID: id.Bytes}
	if hasAdminRole(rows) {
		return result, nil
	}
	if !rows[0].UHasPasskey {
		return GrantAdminResult{}, ErrGrantAdminNeedsPasskey
	}
	if err := q.InsertUserRole(ctx, sqlcgen.InsertUserRoleParams{UserID: id, RoleName: adminRole}); err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: 役割を付けられない: %w", err)
	}
	if err := q.IncrementTokenVersion(ctx, sqlcgen.IncrementTokenVersionParams{
		UserID: id, UpdatedAt: pgtype.Timestamp{Time: time.Now().In(japanZone), Valid: true},
	}); err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: ログインの状態を使えなくできない: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return GrantAdminResult{}, fmt.Errorf("auth: トランザクションを確定できない: %w", err)
	}
	result.Granted = true
	return result, nil
}

func lockUserByEmail(ctx context.Context, q *sqlcgen.Queries, email string) ([]sqlcgen.GetUserRowsByIDRow, error) {
	found, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: email, Valid: true})
	if err != nil {
		return nil, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	if len(found) == 0 {
		return nil, ErrGrantAdminUserNotFound
	}
	id := found[0].UID
	// ロックと読み取りを別の文にする。ロックを待ったあとの文は、先の操作が確定した行を読むためである。
	if err := q.LockUser(ctx, id); err != nil {
		return nil, fmt.Errorf("auth: 利用者の行をロックできない: %w", err)
	}
	rows, err := q.GetUserRowsByID(ctx, id)
	if err != nil {
		return nil, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	if len(rows) == 0 {
		return nil, ErrGrantAdminUserNotFound
	}
	return rows, nil
}

func hasAdminRole(rows []sqlcgen.GetUserRowsByIDRow) bool {
	return slices.ContainsFunc(rows, func(r sqlcgen.GetUserRowsByIDRow) bool {
		return r.RName.Valid && r.RName.String == adminRole
	})
}

// RevokeAdminResult は、RevokeAdmin の結果である。
type RevokeAdminResult struct {
	// UserID は、役割 ADMIN を外した利用者の ID である。メールアドレスの代わりにログに書く。
	UserID uuid.UUID
	// Revoked は、役割 ADMIN を持っていたかである。偽のときは、何も変えていない。
	Revoked bool
}

// RevokeAdmin は、メールアドレスが email の利用者から、役割 ADMIN とパスキーをすべて外し、ログインの状態をすべて使えなくする。
// パスキーをすべて失った管理者は、画面からもメールからも登録し直せない。この処理で一般の利用者に戻してから、本人が
// メールのリンクで登録し直し、GrantAdmin で役割を付け直す。パスキーを登録する前にパスワードを忘れた管理者も、
// メールから再設定できないので、同じように戻す。利用者が居ないときは ErrGrantAdminUserNotFound を返す。
// 消したパスキーは、本人にメールで知らせる。メールを送れないときは、何も変えずに誤りを返す。
// GrantAdmin と同じく、返す誤りにメールアドレスを書かない。
func (s *Service) RevokeAdmin(ctx context.Context, email string) (RevokeAdminResult, error) {
	var result RevokeAdminResult
	err := s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
		rows, err := lockUserByEmail(ctx, q, email)
		if err != nil {
			return err
		}
		id := rows[0].UID
		result.UserID = id.Bytes
		if !hasAdminRole(rows) {
			return nil
		}
		result.Revoked = true
		if err := q.DeleteUserRoles(ctx, id); err != nil {
			return fmt.Errorf("auth: 役割を外せない: %w", err)
		}
		for _, r := range rows {
			if !r.RName.Valid || r.RName.String == adminRole {
				continue
			}
			if err := q.InsertUserRole(ctx, sqlcgen.InsertUserRoleParams{UserID: id, RoleName: r.RName.String}); err != nil {
				return fmt.Errorf("auth: 残す役割を付け直せない: %w", err)
			}
		}
		deleted, err := deleteAllPasskeys(ctx, q, id.Bytes)
		if err != nil {
			return err
		}
		if err := s.BumpTokenVersion(ctx, q, id.Bytes); err != nil {
			return err
		}
		u, err := loadStoredUserOr(ctx, q, id.Bytes, ErrGrantAdminUserNotFound)
		if err != nil {
			return err
		}
		return s.sendPasskeyDeletedMail(ctx, u.Row, deleted, s.dbNow())
	})
	if err != nil {
		return RevokeAdminResult{}, err
	}
	return result, nil
}
