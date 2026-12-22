package auth

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

func (s *Service) checkPasskeyRegistration(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID, reauth string) (StoredUser, []sqlcgen.UserPasskey, error) {
	u, err := loadStoredUserOr(ctx, q, userID, errCredentialsNotFound(MessageInvalidAccess))
	if err != nil {
		return StoredUser{}, nil, err
	}
	scopes := []reauthenticationScope{scopeFull}
	if !u.HasPasskey && u.Row.Password.Valid {
		scopes = append(scopes, scopeLogin)
	}
	if err := s.checkReauthentication(ctx, q, reauth, userID, scopes...); err != nil {
		return StoredUser{}, nil, err
	}
	rows, err := loadPasskeys(ctx, q, userID)
	if err != nil {
		return StoredUser{}, nil, err
	}
	if len(rows) >= maxPasskeys {
		return StoredUser{}, nil, errBusiness(MessageWebAuthnLimit)
	}
	return u, rows, nil
}

// StartPasskeyRegistration は、ログイン中の利用者のパスキーの作成を始める。
func (s *Service) StartPasskeyRegistration(ctx context.Context, userID uuid.UUID, reauth string) (PasskeyOptions, error) {
	u, rows, err := s.checkPasskeyRegistration(ctx, sqlcgen.New(s.deps.Pool), userID, reauth)
	if err != nil {
		return PasskeyOptions{}, err
	}
	name := s.passkeyUserName(u.Row.Email, u.Row.Username)
	return s.beginPasskeyCreation(ctx, ceremonyAccount, passkeyUser{id: userID, name: name, credentials: credentialsOf(rows)}, "")
}

// RegisterPasskey は、作ったパスキーを利用者に登録し、登録したことをメールで知らせる。
// パスワードを消したときは、ほかの端末をログアウトさせ、このブラウザの新しいログインの状態の値を返す。
// 消すパスワードが無ければ、空の値を返す。
func (s *Service) RegisterPasskey(ctx context.Context, userID uuid.UUID, reauth, ceremony string, credential []byte, userAgent string) (SessionTokens, error) {
	// 確かめ直しが切れているときに、始まりの記録を使い切らないように、先に確かめる。
	u, rows, err := s.checkPasskeyRegistration(ctx, sqlcgen.New(s.deps.Pool), userID, reauth)
	if err != nil {
		return SessionTokens{}, err
	}
	name := s.passkeyUserName(u.Row.Email, u.Row.Username)
	p, err := s.finishPasskeyCreation(ctx, ceremony, ceremonyAccount,
		passkeyUser{id: userID, name: name, credentials: credentialsOf(rows)}, "", credential, userAgent)
	if err != nil {
		return SessionTokens{}, err
	}
	var (
		hadPassword bool
		version     int64
	)
	err = s.inUserTransaction(ctx, userID, func(q *sqlcgen.Queries) error {
		// 待つ間に、同時に届いた登録が、確かめ直しを使い切るか、上限に達することがある。
		u, _, err := s.checkPasskeyRegistration(ctx, q, userID, reauth)
		if err != nil {
			return err
		}
		hadPassword = u.Row.Password.Valid
		if err := s.addPasskey(ctx, q, &u, p); err != nil {
			return err
		}
		if hadPassword {
			if version, err = s.endSessions(ctx, q, userID); err != nil {
				return err
			}
		}
		return s.ConsumeReauthentication(ctx, reauth)
	})
	if isIntegrityViolation(err) {
		return SessionTokens{}, errBusiness(MessageWebAuthnRegistrationFailed)
	}
	if err != nil || !hadPassword {
		return SessionTokens{}, err
	}
	return s.issueSession(ctx, userID, u.Roles, version)
}

// DeletePasskey は、利用者のパスキーを消し、消したことをメールで知らせ、ほかの端末をログアウトさせて、
// このブラウザの新しいログインの状態の値を返す。盗まれた端末のパスキーを消したときに、その端末のログインも止めるためである。
//
// ほかにログインする方法が無くなる削除は断る。管理者はパスキーでしかログインできないので、Google か GitHub と
// つないでいても、最後の1つを消せない。
func (s *Service) DeletePasskey(ctx context.Context, userID uuid.UUID, reauth string, passkeyID uuid.UUID) (SessionTokens, error) {
	var (
		roles   []string
		version int64
	)
	err := s.inUserTransaction(ctx, userID, func(q *sqlcgen.Queries) error {
		if err := s.checkReauthentication(ctx, q, reauth, userID, scopeFull); err != nil {
			return err
		}
		u, err := loadStoredUserOr(ctx, q, userID, errCredentialsNotFound(MessageInvalidAccess))
		if err != nil {
			return err
		}
		rows, err := loadPasskeys(ctx, q, userID)
		if err != nil {
			return err
		}
		owned := slices.ContainsFunc(rows, func(r sqlcgen.UserPasskey) bool { return r.ID.Bytes == passkeyID })
		switch {
		case !owned:
			return errBusiness(MessageWebAuthnNotFound)
		case len(rows) == 1 && slices.Contains(u.Roles, adminRole):
			return errBusiness(MessageAdminLastWebAuthn)
		case len(rows) == 1 && len(u.Providers) == 0:
			return errBusiness(MessageLastWebAuthn)
		}
		name, err := q.DeleteUserPasskey(ctx, sqlcgen.DeleteUserPasskeyParams{ID: pgtype.UUID{Bytes: passkeyID, Valid: true}, UserID: u.Row.ID})
		if errors.Is(err, pgx.ErrNoRows) {
			return errBusiness(MessageWebAuthnNotFound)
		}
		if err != nil {
			return wrapPasskeyDelete(err)
		}
		if err := s.sendPasskeyDeletedMail(ctx, u.Row, []string{name}, s.dbNow()); err != nil {
			return err
		}
		roles = u.Roles
		if version, err = s.endSessions(ctx, q, userID); err != nil {
			return err
		}
		return s.ConsumeReauthentication(ctx, reauth)
	})
	if err != nil {
		return SessionTokens{}, err
	}
	return s.issueSession(ctx, userID, roles, version)
}

func wrapPasskeyDelete(err error) error {
	return fmt.Errorf("auth: パスキーの行を消せない: %w", err)
}

func deleteAllPasskeys(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID) ([]string, error) {
	rows, err := loadPasskeys(ctx, q, userID)
	if err != nil {
		return nil, err
	}
	names := make([]string, len(rows))
	for i, r := range rows {
		names[i] = r.Name
	}
	if err := q.DeleteUserPasskeys(ctx, pgtype.UUID{Bytes: userID, Valid: true}); err != nil {
		return nil, wrapPasskeyDelete(err)
	}
	return names, nil
}

func (s *Service) sendPasskeyRegisteredMail(ctx context.Context, u sqlcgen.UpsertUserParams, name string, at pgtype.Timestamp) error {
	if !u.Email.Valid || !u.EmailVerifiedAt.Valid {
		return nil
	}
	return s.sendMail(ctx, u.Email.String, passkeyRegisteredMail(s.deps.App, mailUserName(u.Username), name, at.Time))
}

func (s *Service) sendPasskeyDeletedMail(ctx context.Context, u sqlcgen.UpsertUserParams, names []string, at pgtype.Timestamp) error {
	if len(names) == 0 || !u.Email.Valid || !u.EmailVerifiedAt.Valid {
		return nil
	}
	return s.sendMail(ctx, u.Email.String, passkeyDeletedMail(s.deps.App, mailUserName(u.Username), strings.Join(names, "、"), at.Time))
}

func mailUserName(username pgtype.Text) string {
	if username.Valid && notBlank(username.String) {
		return username.String
	}
	return "ユーザー"
}
