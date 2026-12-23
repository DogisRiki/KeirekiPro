package users

import (
	"context"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

const profileImageURLLifetime = 10 * time.Minute

// UserInfo は、利用者の情報の応答の項目を、応答の本文と同じ順で持つ利用者の情報である。
// 無い値は nil にする。応答の本文では null になる。
type UserInfo struct {
	// ID は、利用者の ID である。
	ID uuid.UUID
	// Email は、メールアドレスである。
	Email *string
	// Username は、名前である。
	Username *string
	// HasPassword は、パスワードのハッシュがあるかどうかである。
	HasPassword bool
	// ProfileImage は、画像の名前の署名付きの URL である。
	ProfileImage *string
	// TwoFactorAuthEnabled は、2段階認証を使うかどうかである。
	TwoFactorAuthEnabled bool
	// AuthProviders は、連携している提供元の名前を、名前の順に並べたものである。連携が無ければ空の並びにする。
	AuthProviders []string
	// Roles は、役割の名前を、名前の順に並べたものである。役割が無ければ空の並びにする。
	Roles []string
	// EmailVerified は、メールアドレスの確認が済んでいるかどうかである。
	EmailVerified bool
	// PendingEmail は、設定待ちのメールアドレスである。
	PendingEmail *string
	// AdminMailOptIn は、管理者からの重要な連絡でないメールを受け取るかどうかである。
	AdminMailOptIn bool
	// Passkeys は、登録したパスキーを、登録した順に並べたものである。無ければ空の並びにする。
	Passkeys []Passkey
}

// Passkey は、利用者が登録したパスキーである。
type Passkey struct {
	ID        uuid.UUID
	Name      string
	CreatedAt time.Time
	// LastUsedAt は、最後にログインか本人の確かめに使った日時である。使っていなければ nil にする。
	LastUsedAt *time.Time
}

// GetUserInfo は、利用者 userID の情報を返す。
//   - 利用者が居なければ、Cookie を消させる 401 の誤りを返す
//   - 画像があれば、その名前の、600秒の間使える署名付きの URL を作る。作れなければ、その誤りを返す
//   - 連携の名前と役割の名前は、名前の順に並べる
//
// この操作は表の行を書き換えないので、利用者の行はトランザクションの外で読む。
func (s *Service) GetUserInfo(ctx context.Context, userID uuid.UUID) (UserInfo, error) {
	q := sqlcgen.New(s.deps.Pool)
	u, err := auth.LoadUser(ctx, q, userID, auth.ErrCredentialsNotFound(MessageInvalidAccess))
	if err != nil {
		return UserInfo{}, err
	}
	passkeys, err := listPasskeys(ctx, q, u)
	if err != nil {
		return UserInfo{}, err
	}

	var image *string
	if u.Row.ProfileImage.Valid {
		signed, err := s.presign(ctx, u.Row.ProfileImage.String, profileImageURLLifetime)
		if err != nil {
			return UserInfo{}, err
		}
		image = &signed
	}

	providers := make([]string, 0, len(u.Providers))
	for _, p := range u.Providers {
		providers = append(providers, p.ProviderName)
	}
	slices.Sort(providers)
	roles := append(make([]string, 0, len(u.Roles)), u.Roles...)
	slices.Sort(roles)

	return UserInfo{
		ID:                   u.Row.ID.Bytes,
		Email:                textPointer(u.Row.Email),
		Username:             textPointer(u.Row.Username),
		HasPassword:          u.Row.Password.Valid,
		ProfileImage:         image,
		TwoFactorAuthEnabled: u.Row.TwoFactorAuthEnabled,
		AuthProviders:        providers,
		Roles:                roles,
		EmailVerified:        emailVerified(u),
		PendingEmail:         textPointer(u.Row.PendingEmail),
		AdminMailOptIn:       u.Row.AdminMailOptIn,
		Passkeys:             passkeys,
	}, nil
}

func listPasskeys(ctx context.Context, q *sqlcgen.Queries, u auth.StoredUser) ([]Passkey, error) {
	if !u.HasPasskey {
		return []Passkey{}, nil
	}
	rows, err := q.ListUserPasskeys(ctx, u.Row.ID)
	if err != nil {
		return nil, fmt.Errorf("users: パスキーを読めない: %w", err)
	}
	passkeys := make([]Passkey, 0, len(rows))
	for _, r := range rows {
		p := Passkey{ID: r.ID.Bytes, Name: r.Name, CreatedAt: r.CreatedAt.Time}
		if r.LastUsedAt.Valid {
			p.LastUsedAt = &r.LastUsedAt.Time
		}
		passkeys = append(passkeys, p)
	}
	return passkeys, nil
}

func textPointer(t pgtype.Text) *string {
	if !t.Valid {
		return nil
	}
	return &t.String
}
