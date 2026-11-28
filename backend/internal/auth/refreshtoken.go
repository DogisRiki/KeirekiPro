package auth

import (
	"context"
	"fmt"
	"strconv"
	"strings"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、Java 版の RedisRefreshTokenStore と AuthSessionInvalidator を写す。
// ログインを続けるための値ごとに、ハッシュ refresh-token:<値> に項目 userId roles tokenVersion を置き、
// 利用者ごとの集合 user-refresh-tokens:<利用者の ID> に値を足す。項目の値と集合の要素は、Java 版と同じく
// JSON の文字列で置く。世代の番号も、Java 版の String.valueOf と同じく "0" のような文字列にする。
// 読むときと除くときは、JSON の文字列にした形と、そのままの形の、どちらにも合わせる。

const (
	refreshTokenKeyPrefix = "refresh-token:"
	userRefreshKeyPrefix  = "user-refresh-tokens:"
	refreshFieldUserID    = "userId"
	refreshFieldRoles     = "roles"
	refreshFieldVersion   = "tokenVersion"
)

// refreshTokenInfo は、ログインを続けるための値に結び付いた、利用者の ID と役割と世代の番号である。
type refreshTokenInfo struct {
	UserID       uuid.UUID
	Roles        []string
	TokenVersion int64
}

// issueRefreshToken は、32バイトの乱数の base64url の値を作り、ハッシュと利用者の集合に置いて、値を返す。
// どちらにも、設定の JWT.RefreshTokenValidity の有効な時間を付ける。
func (s *Service) issueRefreshToken(ctx context.Context, userID uuid.UUID, roles []string, version int64) (string, error) {
	value, err := randomToken(s.deps.Random)
	if err != nil {
		return "", err
	}
	ttl := s.deps.JWT.RefreshTokenValidity
	fields := map[string]any{
		refreshFieldUserID:  userID.String(),
		refreshFieldRoles:   strings.Join(roles, ","),
		refreshFieldVersion: strconv.FormatInt(version, 10),
	}
	if err := s.hsetJSON(ctx, refreshTokenKeyPrefix+value, fields, ttl); err != nil {
		return "", err
	}
	if err := s.saddJSON(ctx, userRefreshKeyPrefix+userID.String(), ttl, value); err != nil {
		return "", err
	}
	return value, nil
}

// findRefreshToken は、値のハッシュを読む。ハッシュが無いときと、3つの項目のどれかが無いときは、見つからないとする。
// 項目の値は、hgetallText のとおり、JSON の文字列にした形と、そのままの形の、どちらでも読む。
// 項目の値を読めないときと、利用者の ID か世代の番号を読めないときは、誤りを返す。
func (s *Service) findRefreshToken(ctx context.Context, value string) (refreshTokenInfo, bool, error) {
	fields, err := s.hgetallText(ctx, refreshTokenKeyPrefix+value)
	if err != nil {
		return refreshTokenInfo{}, false, err
	}
	userIDText, ok1 := fields[refreshFieldUserID]
	rolesText, ok2 := fields[refreshFieldRoles]
	versionText, ok3 := fields[refreshFieldVersion]
	if !ok1 || !ok2 || !ok3 {
		return refreshTokenInfo{}, false, nil
	}
	userID, err := uuid.Parse(userIDText)
	if err != nil {
		return refreshTokenInfo{}, false, fmt.Errorf("auth: ログインを続けるための値の利用者の ID を読めない: %w", err)
	}
	version, err := strconv.ParseInt(versionText, 10, 64)
	if err != nil {
		return refreshTokenInfo{}, false, fmt.Errorf("auth: ログインを続けるための値の世代の番号を読めない: %w", err)
	}
	roles := []string{}
	if rolesText != "" {
		roles = strings.Split(rolesText, ",")
	}
	return refreshTokenInfo{UserID: userID, Roles: roles, TokenVersion: version}, true, nil
}

// removeRefreshToken は、ハッシュの利用者の ID を読んでからハッシュを消し、利用者の ID があるときは、
// その利用者の集合から、両方の形の値を除く。無い値を消しても誤りにしない。
// ハッシュの項目の値を読めないときは、ハッシュを消さずに誤りを返す。
func (s *Service) removeRefreshToken(ctx context.Context, value string) error {
	key := refreshTokenKeyPrefix + value
	fields, err := s.hgetallText(ctx, key)
	if err != nil {
		return err
	}
	if err := s.deps.Redis.Del(ctx, key).Err(); err != nil {
		return fmt.Errorf("auth: ログインを続けるための値を消せない: %w", err)
	}
	if userIDText, ok := fields[refreshFieldUserID]; ok {
		return s.sremText(ctx, userRefreshKeyPrefix+userIDText, value)
	}
	return nil
}

// invalidateSessions は、Java 版の AuthSessionInvalidator と同じく、ログインの状態の世代の番号を1つ上げ、
// 利用者が持つログインを続けるための値をすべて消す。世代の番号を上げられないときは、値を消さずに誤りを返す。
func (s *Service) invalidateSessions(ctx context.Context, userID uuid.UUID) error {
	if err := s.BumpTokenVersion(ctx, sqlcgen.New(s.deps.Pool), userID); err != nil {
		return err
	}
	return s.removeAllRefreshTokens(ctx, userID)
}

// removeAllRefreshTokens は、利用者の集合の要素ごとにハッシュを消し、集合も消す。
// 要素は、decodeStoredText のとおり、JSON の文字列にした形と、そのままの形の、どちらでも読み、読めない要素は飛ばす。
func (s *Service) removeAllRefreshTokens(ctx context.Context, userID uuid.UUID) error {
	setKey := userRefreshKeyPrefix + userID.String()
	members, err := s.deps.Redis.SMembers(ctx, setKey).Result()
	if err != nil {
		return fmt.Errorf("auth: ログインを続けるための値の集合を読めない: %w", err)
	}
	for _, m := range members {
		value, err := decodeStoredText(m)
		if err != nil {
			continue
		}
		if err := s.deps.Redis.Del(ctx, refreshTokenKeyPrefix+value).Err(); err != nil {
			return fmt.Errorf("auth: ログインを続けるための値を消せない: %w", err)
		}
	}
	if err := s.deps.Redis.Del(ctx, setKey).Err(); err != nil {
		return fmt.Errorf("auth: ログインを続けるための値の集合を消せない: %w", err)
	}
	return nil
}
