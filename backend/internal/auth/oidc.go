package auth

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"net/url"
	"strings"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

// このファイルは、Google と GitHub のログインの開始を扱う。開始の URL を作り、ログインの開始の記録を Redis に置く。
// ログインの開始の記録は、oidc:state:<state> に state を、oidc:provider:<state> に受けたままの provider を、
// oidc:code_verifier:<state> に code_verifier を、どれも JSON の文字列で10分置く。

const (
	oidcStateKeyPrefix        = "oidc:state:"
	oidcProviderKeyPrefix     = "oidc:provider:"
	oidcCodeVerifierKeyPrefix = "oidc:code_verifier:"
	// oidcSessionValidity は、ログインの開始の記録の有効な時間である。
	oidcSessionValidity = 10 * time.Minute
)

// oidcProvider は、provider の名前に当たる Google か GitHub の設定を返す。
// 名前の大文字と小文字を区別しない。どちらでもなければ偽を返す。
func (s *Service) oidcProvider(name string) (config.Provider, bool) {
	switch strings.ToLower(name) {
	case "google":
		return s.deps.OIDC.Google, true
	case "github":
		return s.deps.OIDC.GitHub, true
	}
	return config.Provider{}, false
}

// StartOIDC は、Google か GitHub のログインの開始の URL を返す。
// code_verifier と state を、この順に32バイトの乱数の base64url で作り、ログインの開始の記録を10分置いてから、
// 接続先のあとに client_id、response_type、scope、redirect_uri、state、code_challenge、code_challenge_method を
// この順に付けた URL を作る。値は url.QueryEscape で書く(空白は「+」に、「:」と「/」は「%3A」と「%2F」になる)。
//
// Google と GitHub のほかの provider は、記録を置かずに 400 の「入力エラーがあります。」で断る。
func (s *Service) StartOIDC(ctx context.Context, provider, redirectURI string) (string, error) {
	p, ok := s.oidcProvider(provider)
	if !ok {
		return "", errInvalidInput(map[string][]string{})
	}
	verifier, err := randomToken(s.deps.Random)
	if err != nil {
		return "", err
	}
	state, err := randomToken(s.deps.Random)
	if err != nil {
		return "", err
	}
	if err := s.storeOIDCSession(ctx, state, provider, verifier); err != nil {
		return "", err
	}
	query := strings.Join([]string{
		"client_id=" + url.QueryEscape(p.ClientID),
		"response_type=code",
		"scope=" + url.QueryEscape(p.Scopes),
		"redirect_uri=" + url.QueryEscape(redirectURI),
		"state=" + url.QueryEscape(state),
		"code_challenge=" + url.QueryEscape(codeChallenge(verifier)),
		"code_challenge_method=S256",
	}, "&")
	return p.AuthURL + "?" + query, nil
}

// storeOIDCSession は、provider、state、code_verifier の順で、ログインの開始の記録を10分置く。
func (s *Service) storeOIDCSession(ctx context.Context, state, provider, verifier string) error {
	if err := s.setJSON(ctx, oidcProviderKeyPrefix+state, provider, oidcSessionValidity); err != nil {
		return err
	}
	if err := s.setJSON(ctx, oidcStateKeyPrefix+state, state, oidcSessionValidity); err != nil {
		return err
	}
	return s.setJSON(ctx, oidcCodeVerifierKeyPrefix+state, verifier, oidcSessionValidity)
}

// codeChallenge は、code_verifier の UTF-8 のバイトの SHA-256 を、= の無い base64url にする(RFC 7636 の S256)。
func codeChallenge(verifier string) string {
	sum := sha256.Sum256([]byte(verifier))
	return base64.RawURLEncoding.EncodeToString(sum[:])
}
