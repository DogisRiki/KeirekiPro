package auth

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
)

// AdminChangeType は、管理者権限の変更履歴に残す操作の種類である。値はデータベースと API の両方に出るので変えない。
type AdminChangeType string

const (
	// AdminChangeGrant は、画面での付与である。
	AdminChangeGrant AdminChangeType = "grant"
	// AdminChangeRevoke は、画面での解除である。
	AdminChangeRevoke AdminChangeType = "revoke"
	// AdminChangeGrantCommand は、コマンド grant-admin での付与である。
	AdminChangeGrantCommand AdminChangeType = "grant_command"
	// AdminChangeRevokeCommand は、コマンド revoke-admin での解除である。
	AdminChangeRevokeCommand AdminChangeType = "revoke_command"
)

func (t AdminChangeType) byCommand() bool {
	return t == AdminChangeGrantCommand || t == AdminChangeRevokeCommand
}

// adminMailTimeout は、権限が変わったことを知らせるメールを送り終えるのを待つ最大の時間である。
// 操作した管理者の画面は、送り終えるまで待つ。
const adminMailTimeout = 10 * time.Second

// Admin は、管理者の一覧の1行である。登録していない名前とメールアドレスは空である。
type Admin struct {
	ID         uuid.UUID
	Username   string
	Email      string
	GrantedAt  time.Time
	HasPasskey bool
}

// AdminPage は、管理者の一覧の1ページと、管理者の数である。
type AdminPage struct {
	Items []Admin
	Total int
}

// AdminCandidate は、管理者にする利用者を探した結果の1行である。登録していない名前とメールアドレスは空である。
type AdminCandidate struct {
	ID               uuid.UUID
	Username         string
	Email            string
	CreatedAt        time.Time
	HasPasskey       bool
	HasVerifiedEmail bool
	IsAdmin          bool
}

// AdminChangePersonKind は、変更履歴の操作者と対象者の種類である。
type AdminChangePersonKind string

const (
	// AdminChangeUser は、登録中の利用者である。
	AdminChangeUser AdminChangePersonKind = "user"
	// AdminChangeWithdrawn は、退会した人である。
	AdminChangeWithdrawn AdminChangePersonKind = "withdrawn"
	// AdminChangeCommand は、コマンドである。
	AdminChangeCommand AdminChangePersonKind = "command"
)

// AdminChangePerson は、変更履歴の操作者か対象者である。名前とメールアドレスは今の値で、Kind が AdminChangeUser のときだけ入る。
type AdminChangePerson struct {
	Kind     AdminChangePersonKind
	Username string
	Email    string
}

// AdminRoleChange は、変更履歴の1行である。
type AdminRoleChange struct {
	ID        uuid.UUID
	Type      AdminChangeType
	ChangedAt time.Time
	Actor     AdminChangePerson
	Target    AdminChangePerson
}

// AdminRoleChangePage は、変更履歴の1ページと、変更の数である。
type AdminRoleChangePage struct {
	Items []AdminRoleChange
	Total int
}

// 表の日時は時差を持たない日本の時刻の見た目なので、日本の時差を付けて読む。
func japanTimestamp(ts pgtype.Timestamp) time.Time {
	t := ts.Time
	return time.Date(t.Year(), t.Month(), t.Day(), t.Hour(), t.Minute(), t.Second(), t.Nanosecond(), japanZone)
}

// ListAdmins は、管理者を、権限を付けた日時の古い順に返す。page は0から数える。
func (s *Service) ListAdmins(ctx context.Context, page, size int) (AdminPage, error) {
	q := sqlcgen.New(s.deps.Pool)
	total, err := q.CountAdmins(ctx)
	if err != nil {
		return AdminPage{}, fmt.Errorf("auth: 管理者を数えられない: %w", err)
	}
	rows, err := q.ListAdmins(ctx, sqlcgen.ListAdminsParams{PageSize: int64(size), PageOffset: int64(page) * int64(size)})
	if err != nil {
		return AdminPage{}, fmt.Errorf("auth: 管理者を読めない: %w", err)
	}
	items := make([]Admin, len(rows))
	for i, r := range rows {
		items[i] = Admin{
			ID: r.ID.Bytes, Username: r.Username.String, Email: r.Email.String,
			GrantedAt: japanTimestamp(r.GrantedAt), HasPasskey: r.HasPasskey,
		}
	}
	return AdminPage{Items: items, Total: int(total)}, nil
}

// ILIKE の % と _ と \ を、文字として探せるようにする。
var adminQueryEscaper = strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)

// SearchAdminCandidates は、名前かメールアドレスに query を含む利用者を、名前の順に最大50件返す。大文字と小文字は区別しない。
// query が空白だけのときは 400 の誤りを返す。
func (s *Service) SearchAdminCandidates(ctx context.Context, query string) ([]AdminCandidate, error) {
	query = strings.TrimSpace(query)
	if query == "" {
		return nil, errInvalidInput(map[string][]string{"query": {MessageAdminQueryRequired}})
	}
	rows, err := sqlcgen.New(s.deps.Pool).SearchAdminCandidates(ctx, adminQueryEscaper.Replace(query))
	if err != nil {
		return nil, fmt.Errorf("auth: 利用者を探せない: %w", err)
	}
	items := make([]AdminCandidate, len(rows))
	for i, r := range rows {
		items[i] = AdminCandidate{
			ID: r.ID.Bytes, Username: r.Username.String, Email: r.Email.String, CreatedAt: japanTimestamp(r.CreatedAt),
			HasPasskey: r.HasPasskey, HasVerifiedEmail: r.HasVerifiedEmail, IsAdmin: r.IsAdmin,
		}
	}
	return items, nil
}

// ListAdminRoleChanges は、管理者権限の変更履歴を、新しい順に返す。page は0から数える。
func (s *Service) ListAdminRoleChanges(ctx context.Context, page, size int) (AdminRoleChangePage, error) {
	q := sqlcgen.New(s.deps.Pool)
	total, err := q.CountAdminRoleChanges(ctx)
	if err != nil {
		return AdminRoleChangePage{}, fmt.Errorf("auth: 変更履歴を数えられない: %w", err)
	}
	rows, err := q.ListAdminRoleChanges(ctx, sqlcgen.ListAdminRoleChangesParams{
		PageSize: int64(size), PageOffset: int64(page) * int64(size),
	})
	if err != nil {
		return AdminRoleChangePage{}, fmt.Errorf("auth: 変更履歴を読めない: %w", err)
	}
	items := make([]AdminRoleChange, len(rows))
	for i, r := range rows {
		c := AdminRoleChange{
			ID: r.ID.Bytes, Type: AdminChangeType(r.ChangeType), ChangedAt: japanTimestamp(r.ChangedAt),
			Actor:  adminChangePerson(r.ActorID, r.ActorUsername, r.ActorEmail),
			Target: adminChangePerson(r.TargetID, r.TargetUsername, r.TargetEmail),
		}
		if c.Type.byCommand() {
			c.Actor = AdminChangePerson{Kind: AdminChangeCommand}
		}
		items[i] = c
	}
	return AdminRoleChangePage{Items: items, Total: int(total)}, nil
}

func adminChangePerson(id pgtype.UUID, username, email pgtype.Text) AdminChangePerson {
	if !id.Valid {
		return AdminChangePerson{Kind: AdminChangeWithdrawn}
	}
	return AdminChangePerson{Kind: AdminChangeUser, Username: username.String, Email: email.String}
}

// StartAdminGrant は、管理者 actorID が利用者 targetID に管理者権限を付ける前の、パスキーでの本人確認を始める。
// email は、付ける相手を取り違えないように actorID が入力したメールアドレスで、targetID のものと違えば断る。
func (s *Service) StartAdminGrant(ctx context.Context, actorID, targetID uuid.UUID, email string) (PasskeyOptions, error) {
	u, err := checkAdminGrant(ctx, sqlcgen.New(s.deps.Pool), targetID)
	if err != nil {
		return PasskeyOptions{}, err
	}
	if strings.TrimSpace(email) != u.Row.Email.String {
		return PasskeyOptions{}, errInvalidInput(map[string][]string{"email": {MessageAdminEmailMismatch}})
	}
	return s.beginPasskeyCheck(ctx, ceremonyAdminGrant, actorID, targetID.String())
}

// CompleteAdminGrant は、StartAdminGrant で始めた本人確認を終え、利用者 targetID に管理者権限を付ける。
// それまでのログインの状態をすべて使えなくする。Google と GitHub でログインした状態のまま、管理者の操作をさせないためである。
// mailSent は、本人へのお知らせのメールを送れたかである。送れなくても、付けた権限は取り消さない。
func (s *Service) CompleteAdminGrant(
	ctx context.Context, actorID, targetID uuid.UUID, ceremony string, credential []byte,
) (mailSent bool, err error) {
	if _, err := s.finishPasskeyCheck(ctx, ceremonyAdminGrant, actorID, targetID.String(), ceremony, credential); err != nil {
		return false, err
	}
	var target sqlcgen.UpsertUserParams
	at := s.dbNow()
	err = s.inUserTransaction(ctx, targetID, func(q *sqlcgen.Queries) error {
		if err := lockAdminRole(ctx, q); err != nil {
			return err
		}
		if err := checkActorIsAdmin(ctx, q, actorID); err != nil {
			return err
		}
		u, err := checkAdminGrant(ctx, q, targetID)
		if err != nil {
			return err
		}
		target = u.Row
		return s.grantAdminRole(ctx, q, target.ID, AdminChangeGrant, pgtype.UUID{Bytes: actorID, Valid: true}, at)
	})
	if err != nil {
		return false, err
	}
	return s.sendAdminMail(ctx, target, adminGrantedMail(s.deps.App, mailUserName(target.Username), at.Time)), nil
}

// StartAdminRevoke は、管理者 actorID が利用者 targetID の管理者権限を解除する前の、パスキーでの本人確認を始める。
func (s *Service) StartAdminRevoke(ctx context.Context, actorID, targetID uuid.UUID) (PasskeyOptions, error) {
	if _, err := checkAdminRevoke(ctx, sqlcgen.New(s.deps.Pool), actorID, targetID); err != nil {
		return PasskeyOptions{}, err
	}
	return s.beginPasskeyCheck(ctx, ceremonyAdminRevoke, actorID, targetID.String())
}

// CompleteAdminRevoke は、StartAdminRevoke で始めた本人確認を終え、利用者 targetID の管理者権限を解除する。
// 役割は要求のたびにデータベースで確かめるので、ログインの状態を残しても、次の操作から管理の操作ができなくなる。
// mailSent は、CompleteAdminGrant と同じ意味である。
func (s *Service) CompleteAdminRevoke(
	ctx context.Context, actorID, targetID uuid.UUID, ceremony string, credential []byte,
) (mailSent bool, err error) {
	if _, err := s.finishPasskeyCheck(ctx, ceremonyAdminRevoke, actorID, targetID.String(), ceremony, credential); err != nil {
		return false, err
	}
	var target sqlcgen.UpsertUserParams
	at := s.dbNow()
	err = s.inUserTransaction(ctx, targetID, func(q *sqlcgen.Queries) error {
		if err := lockAdminRole(ctx, q); err != nil {
			return err
		}
		u, err := checkAdminRevoke(ctx, q, actorID, targetID)
		if err != nil {
			return err
		}
		if err := checkActorIsAdmin(ctx, q, actorID); err != nil {
			return err
		}
		target = u.Row
		return revokeAdminRole(ctx, q, u, AdminChangeRevoke, pgtype.UUID{Bytes: actorID, Valid: true}, at)
	})
	if err != nil {
		return false, err
	}
	return s.sendAdminMail(ctx, target, adminRevokedMail(s.deps.App, mailUserName(target.Username), at.Time)), nil
}

// CheckAdminWithdrawal は、利用者 u の退会で管理者が居なくなるときに、断る誤りを返す。
// 確かめたあとに、ほかの管理者の解除と退会で管理者が居なくならないように、役割の行をトランザクションの終わりまでロックする。
func CheckAdminWithdrawal(ctx context.Context, q *sqlcgen.Queries, u StoredUser) error {
	if !slices.Contains(u.Roles, adminRole) {
		return nil
	}
	if err := lockAdminRole(ctx, q); err != nil {
		return err
	}
	return checkOtherAdmin(ctx, q, u.Row.ID, MessageAdminLastWithdraw)
}

// ロックを待ったあとの文は、先の操作が確定した行を読む。管理者かどうかと数は、この関数のあとの文で読む。
func lockAdminRole(ctx context.Context, q *sqlcgen.Queries) error {
	if err := q.LockAdminRole(ctx); err != nil {
		return fmt.Errorf("auth: 役割の行をロックできない: %w", err)
	}
	return nil
}

// ログインを求める段で確かめたあとに、ほかの管理者が操作者の権限を解除していることがある。
func checkActorIsAdmin(ctx context.Context, q *sqlcgen.Queries, actorID uuid.UUID) error {
	ok, err := q.IsAdmin(ctx, pgtype.UUID{Bytes: actorID, Valid: true})
	if err != nil {
		return fmt.Errorf("auth: 操作する人の役割を読めない: %w", err)
	}
	if !ok {
		return &Error{Status: 403, Message: MessageForbidden, Errors: map[string][]string{}}
	}
	return nil
}

func checkOtherAdmin(ctx context.Context, q *sqlcgen.Queries, id pgtype.UUID, message string) error {
	ok, err := q.ExistsOtherAdmin(ctx, id)
	if err != nil {
		return fmt.Errorf("auth: ほかの管理者を読めない: %w", err)
	}
	if !ok {
		return errBusiness(message)
	}
	return nil
}

var errAdminTargetNotFound = &Error{Status: 404, Message: MessageAdminTargetNotFound, Errors: map[string][]string{}}

func checkAdminGrant(ctx context.Context, q *sqlcgen.Queries, targetID uuid.UUID) (StoredUser, error) {
	u, err := loadStoredUserOr(ctx, q, targetID, errAdminTargetNotFound)
	switch {
	case err != nil:
		return StoredUser{}, err
	case slices.Contains(u.Roles, adminRole):
		return StoredUser{}, errBusiness(MessageAdminAlready)
	// 管理者はパスキーでしかログインできないので、パスキーが無い人に付けると、その人がログインできなくなる。
	case !u.HasPasskey:
		return StoredUser{}, errBusiness(MessageAdminNeedsWebAuthn)
	case !u.Row.Email.Valid || !u.Row.EmailVerifiedAt.Valid:
		return StoredUser{}, errBusiness(MessageAdminNeedsVerifiedEmail)
	}
	return u, nil
}

func checkAdminRevoke(ctx context.Context, q *sqlcgen.Queries, actorID, targetID uuid.UUID) (StoredUser, error) {
	if actorID == targetID {
		return StoredUser{}, errBusiness(MessageAdminSelfRevoke)
	}
	u, err := loadStoredUserOr(ctx, q, targetID, errAdminTargetNotFound)
	if err != nil {
		return StoredUser{}, err
	}
	if !slices.Contains(u.Roles, adminRole) {
		return StoredUser{}, errBusiness(MessageAdminNotAdmin)
	}
	if err := checkOtherAdmin(ctx, q, u.Row.ID, MessageAdminLastRevoke); err != nil {
		return StoredUser{}, err
	}
	return u, nil
}

func (s *Service) grantAdminRole(
	ctx context.Context, q *sqlcgen.Queries, targetID pgtype.UUID, change AdminChangeType, actorID pgtype.UUID, at pgtype.Timestamp,
) error {
	if err := q.InsertUserRole(ctx, sqlcgen.InsertUserRoleParams{UserID: targetID, RoleName: adminRole}); err != nil {
		return fmt.Errorf("auth: 役割を付けられない: %w", err)
	}
	if err := s.BumpTokenVersion(ctx, q, targetID.Bytes); err != nil {
		return err
	}
	return recordAdminRoleChange(ctx, q, change, actorID, targetID, at)
}

func revokeAdminRole(
	ctx context.Context, q *sqlcgen.Queries, u StoredUser, change AdminChangeType, actorID pgtype.UUID, at pgtype.Timestamp,
) error {
	rest := slices.DeleteFunc(slices.Clone(u.Roles), func(role string) bool { return role == adminRole })
	if err := q.DeleteUserRolesExcept(ctx, sqlcgen.DeleteUserRolesExceptParams{UserID: u.Row.ID, RoleNames: rest}); err != nil {
		return fmt.Errorf("auth: 役割を外せない: %w", err)
	}
	return recordAdminRoleChange(ctx, q, change, actorID, u.Row.ID, at)
}

func recordAdminRoleChange(
	ctx context.Context, q *sqlcgen.Queries, change AdminChangeType, actorID, targetID pgtype.UUID, at pgtype.Timestamp,
) error {
	err := q.InsertAdminRoleChange(ctx, sqlcgen.InsertAdminRoleChangeParams{
		ID: pgtype.UUID{Bytes: uuid.New(), Valid: true}, ChangeType: string(change), ActorID: actorID, TargetID: targetID, ChangedAt: at,
	})
	if err != nil {
		return fmt.Errorf("auth: 変更履歴を書けない: %w", err)
	}
	return nil
}

var errNoVerifiedEmail = errors.New("auth: 確認済みのメールアドレスが無いので、お知らせのメールを送れない")

// sendAdminMail は、権限の変更を確定したあとに、変わった本人へメールを送り、送れたかを返す。送れない理由はログに書く。
// 操作した管理者がブラウザを閉じても、本人に知らせるために送り終える。
func (s *Service) sendAdminMail(ctx context.Context, u sqlcgen.UpsertUserParams, m mail) bool {
	err := errNoVerifiedEmail
	if u.Email.Valid && u.EmailVerifiedAt.Valid {
		limited, cancel := context.WithTimeout(context.WithoutCancel(ctx), adminMailTimeout)
		defer cancel()
		err = s.sendMail(limited, u.Email.String, m)
	}
	if err != nil {
		s.deps.Logger.LogAttrs(ctx, slog.LevelError, "admin_mail_failed",
			slog.String("user.id", uuid.UUID(u.ID.Bytes).String()), logging.ErrorAttr(err, nil))
		return false
	}
	return true
}
