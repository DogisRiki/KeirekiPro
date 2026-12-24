package auth

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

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
	// MailSent は、管理者にしたことを本人に知らせるメールを送れたかである。Granted が偽のときは送らないので、偽である。
	MailSent bool
}

// GrantAdmin は、メールアドレスが email の利用者に、役割 ADMIN を付ける。メールアドレスは、ログインと同じく、そのまま照らす。
// 役割を付けたら、CompleteAdminGrant と同じく、それまでのログインの状態をすべて使えなくし、変更履歴に残し、本人にメールで知らせる。
// メールを送れなくても、付けた役割は取り消さない。
//   - すでに ADMIN を持つ利用者なら、何も変えずに Granted を偽で返す
//   - 利用者が居ないときは ErrGrantAdminUserNotFound を、パスキーが無いときは ErrGrantAdminNeedsPasskey を返し、何も変えない
//
// 返す誤りには、メールアドレスを書かない。
func (s *Service) GrantAdmin(ctx context.Context, email string) (GrantAdminResult, error) {
	var result GrantAdminResult
	var target sqlcgen.UpsertUserParams
	at := s.dbNow()
	err := s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
		u, err := lockUserByEmail(ctx, q, email)
		if err != nil {
			return err
		}
		target = u.Row
		result.UserID = target.ID.Bytes
		if slices.Contains(u.Roles, adminRole) {
			return nil
		}
		if !u.HasPasskey {
			return ErrGrantAdminNeedsPasskey
		}
		result.Granted = true
		return s.grantAdminRole(ctx, q, target.ID, AdminChangeGrantCommand, pgtype.UUID{}, at)
	})
	if err != nil {
		return GrantAdminResult{}, err
	}
	if result.Granted {
		result.MailSent = s.sendAdminMail(ctx, target, adminGrantedMail(s.deps.App, mailUserName(target.Username), at.Time))
	}
	return result, nil
}

// lockUserByEmail は、利用者の行をロックして読む。画面の操作と違い、ログインを断る状態の管理者も戻せるように、
// accountFromRows の決まりに反する利用者も読む。
func lockUserByEmail(ctx context.Context, q *sqlcgen.Queries, email string) (StoredUser, error) {
	found, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: email, Valid: true})
	if err != nil {
		return StoredUser{}, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	if len(found) == 0 {
		return StoredUser{}, ErrGrantAdminUserNotFound
	}
	id := found[0].UID
	// ロックと読み取りを別の文にする。ロックを待ったあとの文は、先の操作が確定した行を読むためである。
	if err := q.LockUser(ctx, id); err != nil {
		return StoredUser{}, fmt.Errorf("auth: 利用者の行をロックできない: %w", err)
	}
	rows, err := q.GetUserRowsByID(ctx, id)
	if err != nil {
		return StoredUser{}, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	if len(rows) == 0 {
		return StoredUser{}, ErrGrantAdminUserNotFound
	}
	first := rows[0]
	u := StoredUser{
		Row:        sqlcgen.UpsertUserParams{ID: id, Email: first.UEmail, Username: first.UUsername, EmailVerifiedAt: first.UEmailVerifiedAt},
		HasPasskey: first.UHasPasskey,
	}
	for _, r := range rows {
		if r.RName.Valid && !slices.Contains(u.Roles, r.RName.String) {
			u.Roles = append(u.Roles, r.RName.String)
		}
	}
	return u, nil
}

// RevokeAdminResult は、RevokeAdmin の結果である。
type RevokeAdminResult struct {
	// UserID は、役割 ADMIN を外した利用者の ID である。メールアドレスの代わりにログに書く。
	UserID uuid.UUID
	// Revoked は、役割 ADMIN を持っていたかである。偽のときは、何も変えていない。
	Revoked bool
	// MailSent は、解除と、消したパスキーを、本人に知らせるメールをすべて送れたかである。Revoked が偽のときは送らないので、偽である。
	MailSent bool
}

// RevokeAdmin は、メールアドレスが email の利用者から、役割 ADMIN とパスキーをすべて外し、ログインの状態をすべて使えなくする。
// パスキーをすべて失った管理者は、画面からもメールからも登録し直せない。この処理で一般の利用者に戻してから、本人が
// メールのリンクで登録し直し、GrantAdmin で役割を付け直す。パスキーを登録する前にパスワードを忘れた管理者も、
// メールから再設定できないので、同じように戻す。最後の1人の管理者も戻せる。利用者が居ないときは ErrGrantAdminUserNotFound を返す。
// 変更履歴に残し、解除と、消したパスキーを、本人にメールで知らせる。メールを送れなくても、外した役割は取り消さない。
// GrantAdmin と同じく、返す誤りにメールアドレスを書かない。
func (s *Service) RevokeAdmin(ctx context.Context, email string) (RevokeAdminResult, error) {
	var result RevokeAdminResult
	var target sqlcgen.UpsertUserParams
	var deleted []string
	at := s.dbNow()
	err := s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
		u, err := lockUserByEmail(ctx, q, email)
		if err != nil {
			return err
		}
		target = u.Row
		result.UserID = target.ID.Bytes
		if err := lockAdminRole(ctx, q); err != nil {
			return err
		}
		if !slices.Contains(u.Roles, adminRole) {
			return nil
		}
		result.Revoked = true
		if err := revokeAdminRole(ctx, q, u, AdminChangeRevokeCommand, pgtype.UUID{}, at); err != nil {
			return err
		}
		if deleted, err = deleteAllPasskeys(ctx, q, target.ID.Bytes); err != nil {
			return err
		}
		return s.BumpTokenVersion(ctx, q, target.ID.Bytes)
	})
	if err != nil {
		return RevokeAdminResult{}, err
	}
	if result.Revoked {
		name := mailUserName(target.Username)
		result.MailSent = s.sendAdminMail(ctx, target, adminRevokedMail(s.deps.App, name, at.Time))
		if len(deleted) > 0 {
			sent := s.sendAdminMail(ctx, target, passkeyDeletedMail(s.deps.App, name, strings.Join(deleted, "、"), at.Time))
			result.MailSent = result.MailSent && sent
		}
	}
	return result, nil
}
