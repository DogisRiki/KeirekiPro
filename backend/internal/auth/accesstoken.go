package auth

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// ErrInvalidToken は、ログインの状態の値を受け付けないときの誤りである。
// 署名か有効な時間か項目が合わないとき、または世代の番号がデータベースの今の番号と違うときに返す。
var ErrInvalidToken = errors.New("auth: ログインの状態の値を受け付けない")

// japanZone は日本の時間帯である。表の日時の列は時差を持たないので、日本の時刻の見た目で書く。
// 日本は夏時間を持たないので、時間帯のデータを読まずに、9時間の固定のずれで表す。
var japanZone = time.FixedZone("Asia/Tokyo", 9*3600)

// dbNow は、今の時刻を、表の日時の列に書く日本の時刻の見た目で返す。
func (s *Service) dbNow() pgtype.Timestamp {
	return pgtype.Timestamp{Time: s.deps.Now().In(japanZone), Valid: true}
}

// Principal は、受け付けたログインの状態の値が表す利用者である。
type Principal struct {
	UserID uuid.UUID
	// Roles は、役割の名前の並びである。値に役割が無いときは空の並びで、nil にしない。
	Roles []string
}

// accessClaims は、ログインの状態の値の項目である。roles と tokenVersion と sub と iat と exp の5つの項目を持つ。
type accessClaims struct {
	Roles        []string `json:"roles"`
	TokenVersion *int64   `json:"tokenVersion"`
	jwt.RegisteredClaims
}

// IssueAccessToken は、世代の番号が version の、利用者のログインの状態の値を作る。
// version には、ログインを認めたときに読んだ番号を渡す。ここで番号を読み直すと、認めたあとにログインの状態を
// すべて使えなくしても、使える値を作ってしまうためである。
func (s *Service) IssueAccessToken(userID uuid.UUID, roles []string, version int64) (string, error) {
	if roles == nil {
		roles = []string{}
	}
	// 時刻を秒に切り捨てて iat に書き、有効な時間を足して exp に書く。
	now := s.deps.Now().Truncate(time.Second)
	claims := accessClaims{
		Roles:        roles,
		TokenVersion: &version,
		RegisteredClaims: jwt.RegisteredClaims{
			Subject:   userID.String(),
			IssuedAt:  jwt.NewNumericDate(now),
			ExpiresAt: jwt.NewNumericDate(now.Add(s.deps.JWT.AccessTokenValidity)),
		},
	}
	token, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString([]byte(s.deps.JWT.Secret))
	if err != nil {
		return "", fmt.Errorf("auth: ログインの状態の値に署名できない: %w", err)
	}
	return token, nil
}

// VerifyAccessToken は、ログインの状態の値を確かめ、値が表す利用者を返す。
// 署名の方式を HS256 に限り、exp を必須にし、時刻のずれの猶予を持たない。
// 返す役割は、値の役割のうち、利用者が今も持つ役割である。
// 受け付けないときは ErrInvalidToken を返す。データベースの誤りは ErrInvalidToken にせず、包んで返す。
func (s *Service) VerifyAccessToken(ctx context.Context, token string) (Principal, error) {
	var claims accessClaims
	_, err := jwt.ParseWithClaims(token, &claims,
		func(*jwt.Token) (any, error) { return []byte(s.deps.JWT.Secret), nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}),
		jwt.WithExpirationRequired(),
		jwt.WithIssuedAt(),
		jwt.WithTimeFunc(s.deps.Now),
	)
	if err != nil {
		return Principal{}, fmt.Errorf("%w: %w", ErrInvalidToken, err)
	}
	userID, err := uuid.Parse(claims.Subject)
	if err != nil || claims.TokenVersion == nil {
		return Principal{}, ErrInvalidToken
	}
	version, current, err := s.tokenState(ctx, userID)
	if err != nil {
		return Principal{}, err
	}
	if *claims.TokenVersion != version {
		return Principal{}, ErrInvalidToken
	}
	// 値の役割のうち、利用者が今も持つ役割だけを返す。役割を外しても世代の番号は上がらないので、値の役割を
	// そのまま返すと、外した役割を、ログインを続けるための値が切れるまで使えてしまうためである。
	roles := []string{}
	for _, role := range claims.Roles {
		if slices.Contains(current, role) {
			roles = append(roles, role)
		}
	}
	return Principal{UserID: userID, Roles: roles}, nil
}

// BumpTokenVersion は、利用者の世代の番号を1つ上げ、updated_at を今の時刻にする。行が無ければ何もしない。
// q を渡すので、トランザクションの中でも外でも呼べる。
func (s *Service) BumpTokenVersion(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID) error {
	err := q.IncrementTokenVersion(ctx, sqlcgen.IncrementTokenVersionParams{
		UserID:    pgtype.UUID{Bytes: userID, Valid: true},
		UpdatedAt: s.dbNow(),
	})
	if err != nil {
		return fmt.Errorf("auth: 世代の番号を上げられない: %w", err)
	}
	return nil
}

// tokenState は、利用者の今の世代の番号と、今持つ役割の名前を読む。世代の番号の行だけが無ければ番号は 0 である。
// 利用者がもう居なければ ErrInvalidToken を返す。退会すると世代の番号の行も消えるので、
// 行が無いことを 0 と読むだけでは、退会の前に発行した番号 0 の値を受け付けてしまうためである。
func (s *Service) tokenState(ctx context.Context, userID uuid.UUID) (int64, []string, error) {
	state, err := sqlcgen.New(s.deps.Pool).GetExistingUserTokenState(ctx, pgtype.UUID{Bytes: userID, Valid: true})
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil, ErrInvalidToken
	}
	if err != nil {
		return 0, nil, fmt.Errorf("auth: 世代の番号を読めない: %w", err)
	}
	return state.TokenVersion, state.RoleNames, nil
}

// loadTokenVersion は、問い合わせ q で、利用者の今の世代の番号を読む。行が無ければ 0 を返す。
func loadTokenVersion(ctx context.Context, q *sqlcgen.Queries, userID uuid.UUID) (int64, error) {
	version, err := q.GetTokenVersion(ctx, pgtype.UUID{Bytes: userID, Valid: true})
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, fmt.Errorf("auth: 世代の番号を読めない: %w", err)
	}
	return version, nil
}
