package auth

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、Java 版の HandleOidcCallbackUseCase と OidcLoginUseCase と、OidcClient の exchangeToken と
// fetchUserInfo と、GoogleOidcProvider と GithubOidcProvider の利用者の情報の読み方と、OidcCallbackController の
// 移る先の作り方を写す。

const (
	// githubUserEmailsURL は、Java 版の GithubOidcProvider が主のメールアドレスを読む URL である。
	githubUserEmailsURL = "https://api.github.com/user/emails"
	// githubAPIVersion は、Java 版の GithubOidcProvider が付ける X-GitHub-Api-Version の値である。
	githubAPIVersion = "2022-11-28"
	// oidcResponseLimit は、Google と GitHub の応答の本文を読む上限のバイト数である。Java 版には上限が無いが、
	// 応答はどれも数 KB なので、1 MiB を超える応答は読み切らずに失敗にする。
	oidcResponseLimit = 1 << 20
)

var (
	// errOIDCUserInfo は、Google か GitHub から利用者の情報を読めなかったことを表す。
	errOIDCUserInfo = errors.New("auth: Google か GitHub から利用者の情報を読めない")
	// errOIDCUnverified は、確認の済んでいない同じメールアドレスのアカウントがあり、つながなかったことを表す。
	errOIDCUnverified = errors.New("auth: 確認の済んでいないアカウントには連携をつながない")
)

// OIDCCallbackResult は、Google か GitHub から戻ったあとの処理の結果である。
type OIDCCallbackResult struct {
	// Location は、画面の移る先の URL である。
	Location string
	// Session は、ログインが終わったときだけ値が入る。
	Session SessionTokens
	// Cause は、失敗したときの元の誤りである。認証の受け口がログに書く。
	Cause error
}

// oidcUserInfo は、Java 版の OidcUserInfo のうち、ログインに使う項目である。nil は Java 版の null にあたる。
type oidcUserInfo struct {
	providerUserID *string
	email          *string
	username       *string
}

// HandleOIDCCallback は、Java 版の HandleOidcCallbackUseCase と OidcCallbackController と同じく、Google か GitHub から
// 戻ったあとに、コードを交換し、利用者の情報を読み、アカウントを決めてログインを終える。state があれば、結果によらず
// state の3つの記録を消す。消せなければ、結果を「認証に失敗しました。…」の失敗にする。
//
// ログインを終えれば、画面の /resume/list を移る先にし、ログインの状態の値を返す。失敗すれば、画面の /login に、
// error の項目として文言を Java の URLEncoder.encode の規則でエスケープして付けた URL を移る先にする。確認の済んでいない
// アカウントのときだけ、文言の代わりに unverified_email を付ける。
func (s *Service) HandleOIDCCallback(ctx context.Context, code, state, errParam *string, redirectURI string) OIDCCallbackResult {
	id, roles, cause := s.oidcCallback(ctx, code, state, errParam, redirectURI)
	if state != nil {
		if err := s.removeOIDCSession(ctx, *state); err != nil {
			if cause != nil {
				err = fmt.Errorf("%w(先の誤り: %v)", err, cause)
			}
			cause = err
		}
	}
	if cause != nil {
		return s.oidcFailure(cause)
	}
	tokens, err := s.issueSession(ctx, id, roles)
	if err != nil {
		return s.oidcFailure(err)
	}
	return OIDCCallbackResult{Location: s.deps.App.FrontendBaseURL + "/resume/list", Session: tokens}
}

// oidcCallback は、Java 版の HandleOidcCallbackUseCase の try の中にあたる。ログインした利用者の ID と役割を返す。
func (s *Service) oidcCallback(ctx context.Context, code, state, errParam *string, redirectURI string) (uuid.UUID, []string, error) {
	if errParam != nil {
		return uuid.UUID{}, nil, fmt.Errorf("auth: Google か GitHub がログインを断った(error=%q)", *errParam)
	}
	if code == nil || state == nil {
		return uuid.UUID{}, nil, errors.New("auth: code か state が無い")
	}
	provider, verifier, err := s.findOIDCSession(ctx, *state)
	if err != nil {
		return uuid.UUID{}, nil, err
	}
	p, ok := s.oidcProvider(provider)
	if !ok {
		return uuid.UUID{}, nil, fmt.Errorf("auth: 対象の外の provider %q の記録", provider)
	}
	name := strings.ToLower(provider)
	accessToken, err := s.exchangeOIDCCode(ctx, p, *code, verifier, redirectURI)
	if err != nil {
		return uuid.UUID{}, nil, err
	}
	info, err := s.fetchOIDCUserInfo(ctx, name, p, accessToken)
	if err != nil {
		return uuid.UUID{}, nil, fmt.Errorf("%w: %w", errOIDCUserInfo, err)
	}
	return s.oidcLogin(ctx, name, info)
}

// oidcFailure は、Java 版の OidcCallbackController と同じく、失敗の元の誤り cause に当たる移る先を作る。
func (s *Service) oidcFailure(cause error) OIDCCallbackResult {
	location := s.deps.App.FrontendBaseURL + "/login?error="
	switch {
	case errors.Is(cause, errOIDCUnverified):
		location += "unverified_email"
	case errors.Is(cause, errOIDCUserInfo):
		location += url.QueryEscape(MessageOIDCUserInfoFailed)
	default:
		location += url.QueryEscape(MessageOIDCFailed)
	}
	return OIDCCallbackResult{Location: location, Cause: cause}
}

// findOIDCSession は、Java 版の RedisOidcAuthorizationSessionStore の find と同じく、oidc:state:<state> のキーが
// あるかを確かめてから、provider と code_verifier の記録を読む。キーが無いときと、どちらかの記録が無いときは、
// 誤りを返す。記録は、getText のとおり、JSON の文字列にした形と、そのままの形の、どちらでも読む。
func (s *Service) findOIDCSession(ctx context.Context, state string) (provider, verifier string, err error) {
	n, err := s.deps.Redis.Exists(ctx, oidcStateKeyPrefix+state).Result()
	if err != nil {
		return "", "", fmt.Errorf("auth: Redis の値を読めない: %w", err)
	}
	if n == 0 {
		return "", "", errors.New("auth: state の記録が無いか期限が切れた")
	}
	provider, ok, err := s.getText(ctx, oidcProviderKeyPrefix+state)
	if err != nil {
		return "", "", err
	}
	verifier, ok2, err := s.getText(ctx, oidcCodeVerifierKeyPrefix+state)
	if err != nil {
		return "", "", err
	}
	if !ok || !ok2 {
		return "", "", errors.New("auth: provider か code_verifier の記録が無い")
	}
	return provider, verifier, nil
}

// removeOIDCSession は、Java 版の RedisOidcAuthorizationSessionStore の remove と同じく、state、provider、
// code_verifier の記録を、この順に1つずつ消す。
func (s *Service) removeOIDCSession(ctx context.Context, state string) error {
	for _, key := range []string{oidcStateKeyPrefix + state, oidcProviderKeyPrefix + state, oidcCodeVerifierKeyPrefix + state} {
		if err := s.deleteKey(ctx, key); err != nil {
			return err
		}
	}
	return nil
}

// oidcTokenResponse は、コードの交換の応答のうち、ログインに使う項目である。
type oidcTokenResponse struct {
	AccessToken string `json:"access_token"`
	Error       string `json:"error"`
}

// oidcGoogleUser は、Google の利用者の情報のうち、ログインに使う項目である。nil は、項目が無いか null を表す。
type oidcGoogleUser struct {
	Sub           *string `json:"sub"`
	Email         *string `json:"email"`
	EmailVerified bool    `json:"email_verified"`
	Name          *string `json:"name"`
}

// oidcGitHubUser は、GitHub の利用者の情報のうち、ログインに使う項目である。nil は、項目が無いか null を表す。
type oidcGitHubUser struct {
	ID    *int64  `json:"id"`
	Login *string `json:"login"`
}

// oidcGitHubEmail は、GitHub のメールアドレスの一覧の要素である。
type oidcGitHubEmail struct {
	Email    *string `json:"email"`
	Primary  bool    `json:"primary"`
	Verified bool    `json:"verified"`
}

// exchangeOIDCCode は、コードをアクセストークンに換える。応答の状態の番号によらず本文を読む。
// JSON の種類でない応答と、encoding/json で oidcTokenResponse に読めない本文と、error の項目が空でない本文と、
// アクセストークンの無い本文は、誤りにする。
func (s *Service) exchangeOIDCCode(ctx context.Context, p config.Provider, code, verifier, redirectURI string) (string, error) {
	form := url.Values{
		"grant_type":    {"authorization_code"},
		"code":          {code},
		"redirect_uri":  {redirectURI},
		"code_verifier": {verifier},
		"client_id":     {p.ClientID},
		"client_secret": {p.ClientSecret},
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, p.TokenURL, strings.NewReader(form.Encode()))
	if err != nil {
		return "", fmt.Errorf("auth: コードの交換の要求を作れない: %w", err)
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("Accept", "application/json")
	body, err := s.oidcDo(req, true)
	if err != nil {
		return "", fmt.Errorf("auth: コードを交換できない: %w", err)
	}
	var tok oidcTokenResponse
	if err := json.Unmarshal(body, &tok); err != nil {
		return "", fmt.Errorf("auth: コードの交換の応答を読めない: %w", err)
	}
	if tok.Error != "" {
		return "", fmt.Errorf("auth: コードの交換の応答に error がある(%q)", tok.Error)
	}
	if tok.AccessToken == "" {
		return "", errors.New("auth: コードの交換の応答にアクセストークンが無い")
	}
	return tok.AccessToken, nil
}

// fetchOIDCUserInfo は、Google か GitHub の利用者の情報を読む。
func (s *Service) fetchOIDCUserInfo(ctx context.Context, provider string, p config.Provider, accessToken string) (oidcUserInfo, error) {
	req, err := s.oidcGet(ctx, p.UserInfoURL, provider, accessToken)
	if err != nil {
		return oidcUserInfo{}, err
	}
	body, err := s.oidcDo(req, true)
	if err != nil {
		return oidcUserInfo{}, err
	}
	if provider == "github" {
		return s.githubUserInfo(ctx, body, accessToken)
	}
	return parseGoogleUserInfo(body)
}

// parseGoogleUserInfo は、Google の利用者の情報から、sub、email、name を読む。
// email_verified が真でなければ、メールアドレスを使わない。本文が null のときと、encoding/json で読めないときは、誤りにする。
func parseGoogleUserInfo(body []byte) (oidcUserInfo, error) {
	var g *oidcGoogleUser
	if err := json.Unmarshal(body, &g); err != nil {
		return oidcUserInfo{}, fmt.Errorf("auth: Google の利用者の情報を読めない: %w", err)
	}
	if g == nil {
		return oidcUserInfo{}, errors.New("auth: Google の利用者の情報が null")
	}
	email := g.Email
	if !g.EmailVerified {
		email = nil
	}
	return oidcUserInfo{providerUserID: g.Sub, email: email, username: g.Name}, nil
}

// githubUserInfo は、GitHub の利用者の情報から、id を10進の文字にしたものを利用者の ID に、login を名前にし、
// メールアドレスの一覧から主で確認済みのメールアドレスを読む。本文が null のときと、encoding/json で読めないときは、
// 誤りにする。
func (s *Service) githubUserInfo(ctx context.Context, body []byte, accessToken string) (oidcUserInfo, error) {
	var u *oidcGitHubUser
	if err := json.Unmarshal(body, &u); err != nil {
		return oidcUserInfo{}, fmt.Errorf("auth: GitHub の利用者の情報を読めない: %w", err)
	}
	if u == nil {
		return oidcUserInfo{}, errors.New("auth: GitHub の利用者の情報が null")
	}
	var id *string
	if u.ID != nil {
		text := strconv.FormatInt(*u.ID, 10)
		id = &text
	}
	return oidcUserInfo{providerUserID: id, email: s.githubPrimaryEmail(ctx, accessToken), username: u.Login}, nil
}

// githubPrimaryEmail は、メールアドレスの一覧を先頭から見て、primary と verified の両方が真の最初の要素の
// メールアドレスを返す。一覧を encoding/json で読めないときと、当たる要素が無いときは、nil を返す。
func (s *Service) githubPrimaryEmail(ctx context.Context, accessToken string) *string {
	req, err := s.oidcGet(ctx, githubUserEmailsURL, "github", accessToken)
	if err != nil {
		return nil
	}
	body, err := s.oidcDo(req, false)
	if err != nil {
		return nil
	}
	var emails []oidcGitHubEmail
	if json.Unmarshal(body, &emails) != nil {
		return nil
	}
	for _, e := range emails {
		if e.Primary && e.Verified {
			return e.Email
		}
	}
	return nil
}

// oidcGet は、アクセストークンを付けた GET の要求を作る。GitHub なら、Java 版の GithubOidcProvider の
// configureHeaders と同じヘッダを足す。
func (s *Service) oidcGet(ctx context.Context, target, provider, accessToken string) (*http.Request, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return nil, fmt.Errorf("auth: 利用者の情報の要求を作れない: %w", err)
	}
	req.Header.Set("Authorization", "Bearer "+accessToken)
	if provider == "github" {
		req.Header.Set("Accept", "application/vnd.github+json")
		req.Header.Set("X-GitHub-Api-Version", githubAPIVersion)
	} else {
		req.Header.Set("Accept", "application/json, application/*+json")
	}
	return req, nil
}

// oidcDo は、req を送り、応答の本文を返す。Java 版の RestClient は、どの状態の番号の応答でも誤りにせずに本文を
// 読むよう設定してあるので、状態の番号は確かめない。jsonOnly が真なら、Java 版の Jackson の変換器と同じく、
// Content-Type が application/json か application/*+json でない応答を誤りにする。本文が oidcResponseLimit を
// 超えれば誤りにする。
func (s *Service) oidcDo(req *http.Request, jsonOnly bool) ([]byte, error) {
	resp, err := s.deps.HTTPClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer func() { _ = resp.Body.Close() }()
	if jsonOnly && !jsonMediaType(resp.Header.Get("Content-Type")) {
		return nil, fmt.Errorf("auth: 応答の Content-Type %q が JSON の種類でない", resp.Header.Get("Content-Type"))
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, oidcResponseLimit+1))
	if err != nil {
		return nil, fmt.Errorf("auth: 応答の本文を読めない: %w", err)
	}
	if len(body) > oidcResponseLimit {
		return nil, errors.New("auth: 応答の本文が大きすぎる")
	}
	return body, nil
}

// jsonMediaType は、Content-Type が application/json か application/*+json かを返す。
func jsonMediaType(contentType string) bool {
	mediaType, _, err := mime.ParseMediaType(contentType)
	if err != nil {
		return false
	}
	return mediaType == "application/json" ||
		(strings.HasPrefix(mediaType, "application/") && strings.HasSuffix(mediaType, "+json"))
}

// oidcLogin は、Java 版の OidcLoginUseCase と同じく、1つのトランザクションでアカウントを決め、ログインする利用者の
// ID と役割を返す。Google か GitHub の利用者の ID でつないだアカウントがあればそれを、無ければ同じメールアドレスの
// アカウントを使う。同じメールアドレスのアカウントの確認が済んでいなければ errOIDCUnverified を返す。どちらも
// 無ければ、新しいアカウントを作り、メールアドレスがあれば登録の完了のメールを送る。
func (s *Service) oidcLogin(ctx context.Context, provider string, info oidcUserInfo) (uuid.UUID, []string, error) {
	var id uuid.UUID
	var roles []string
	err := s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
		now := s.dbNow()
		u, found, err := s.findOIDCAccount(ctx, q, provider, info, now)
		if err != nil {
			return err
		}
		if !found {
			u, err = s.createOIDCUser(ctx, q, provider, info, now)
			if err != nil {
				return err
			}
		} else {
			if err := s.linkOIDCProvider(&u, provider, info, now); err != nil {
				return err
			}
			if err := saveUser(ctx, q, u); err != nil {
				return err
			}
		}
		id, roles = u.Row.ID.Bytes, u.Roles
		return nil
	})
	if err != nil {
		return uuid.UUID{}, nil, err
	}
	return id, roles, nil
}

// findOIDCAccount は、Java 版の OidcLoginUseCase と同じく、つなぐアカウントを探す。Google か GitHub の利用者の ID で
// 見つけたアカウントには、返ってきたメールアドレスを当てはめる。
func (s *Service) findOIDCAccount(ctx context.Context, q *sqlcgen.Queries, provider string, info oidcUserInfo, now pgtype.Timestamp) (StoredUser, bool, error) {
	if info.providerUserID != nil {
		rows, err := q.GetUserRowsByProvider(ctx, sqlcgen.GetUserRowsByProviderParams{ProviderName: provider, ProviderUserID: *info.providerUserID})
		if err != nil {
			return StoredUser{}, false, fmt.Errorf("auth: 連携の利用者を読めない: %w", err)
		}
		var ids []uuid.UUID
		for _, r := range rows {
			if id := uuid.UUID(r.UID.Bytes); r.UID.Valid && !containsUUID(ids, id) {
				ids = append(ids, id)
			}
		}
		if len(ids) > 1 {
			return StoredUser{}, false, errors.New("auth: 同じ連携の利用者が2人以上いる")
		}
		if len(ids) == 1 {
			u, err := loadStoredUserOr(ctx, q, ids[0], errors.New("auth: 連携の利用者が居ない"))
			if err != nil {
				return StoredUser{}, false, err
			}
			if err := applyReturnedEmail(ctx, q, &u, info.email, now); err != nil {
				return StoredUser{}, false, err
			}
			return u, true, nil
		}
	}
	if info.email == nil {
		return StoredUser{}, false, nil
	}
	rows, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: *info.email, Valid: true})
	if err != nil {
		return StoredUser{}, false, fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	acc, ok, err := accountFromRows(rows)
	if err != nil || !ok {
		return StoredUser{}, false, err
	}
	u, err := loadStoredUserOr(ctx, q, acc.ID, errors.New("auth: 同じメールアドレスの利用者が居ない"))
	if err != nil {
		return StoredUser{}, false, err
	}
	if !u.Row.Email.Valid || !u.Row.EmailVerifiedAt.Valid {
		return StoredUser{}, false, errOIDCUnverified
	}
	return u, true, nil
}

// containsUUID は、ids に id があるかを返す。
func containsUUID(ids []uuid.UUID, id uuid.UUID) bool {
	for _, v := range ids {
		if v == id {
			return true
		}
	}
	return false
}

// applyReturnedEmail は、Java 版の OidcLoginUseCase の applyReturnedEmail と同じく、Google か GitHub が返した
// メールアドレスを、つないだアカウントに当てはめる。メールアドレスがあるアカウントは、同じなら確認済みにする。
// 無いアカウントは、設定待ちのメールアドレスと同じで、ほかの利用者が使っていなければ、メールアドレスに移す。
func applyReturnedEmail(ctx context.Context, q *sqlcgen.Queries, u *StoredUser, email *string, now pgtype.Timestamp) error {
	if email == nil {
		return nil
	}
	if u.Row.Email.Valid {
		if u.Row.Email.String == *email && !u.Row.EmailVerifiedAt.Valid {
			u.Row.UpdatedAt, u.Row.EmailVerifiedAt = now, now
		}
		return nil
	}
	if !u.Row.PendingEmail.Valid || u.Row.PendingEmail.String != *email {
		return nil
	}
	rows, err := q.GetUserRowsByEmail(ctx, pgtype.Text{String: *email, Valid: true})
	if err != nil {
		return fmt.Errorf("auth: 利用者を読めない: %w", err)
	}
	if _, used, err := accountFromRows(rows); err != nil || used {
		return err
	}
	u.Row.Email, u.Row.PendingEmail = u.Row.PendingEmail, pgtype.Text{}
	u.Row.UpdatedAt, u.Row.EmailVerifiedAt = now, now
	return nil
}

// linkOIDCProvider は、Java 版の User.addAuthProvider と同じく、名前の大文字と小文字を区別せずに同じ provider の
// 連携が無ければ、連携を足して更新日時を今の時刻にする。
func (s *Service) linkOIDCProvider(u *StoredUser, provider string, info oidcUserInfo, now pgtype.Timestamp) error {
	for _, p := range u.Providers {
		if strings.ToLower(p.ProviderName) == provider {
			return nil
		}
	}
	if info.providerUserID == nil {
		return errors.New("auth: Google か GitHub の利用者の ID が無い")
	}
	pid, err := uuid.NewRandomFromReader(readFunc(s.deps.Random))
	if err != nil {
		return fmt.Errorf("auth: 乱数を読めない: %w", err)
	}
	u.Providers = append(u.Providers, sqlcgen.InsertUserAuthProviderParams{
		ID:             pgtype.UUID{Bytes: pid, Valid: true},
		UserID:         u.Row.ID,
		ProviderName:   provider,
		ProviderUserID: *info.providerUserID,
		CreatedAt:      now,
		UpdatedAt:      now,
	})
	u.Row.UpdatedAt = now
	return nil
}

// createOIDCUser は、Java 版の OidcLoginUseCase と同じく、連携の ID、利用者の ID の順に ID を作り、役割 USER の
// 新しいアカウントと世代の番号の行を足す。メールアドレスがあれば確認済みにし、登録の完了のメールを送る。
func (s *Service) createOIDCUser(ctx context.Context, q *sqlcgen.Queries, provider string, info oidcUserInfo, now pgtype.Timestamp) (StoredUser, error) {
	pid, err := uuid.NewRandomFromReader(readFunc(s.deps.Random))
	if err != nil {
		return StoredUser{}, fmt.Errorf("auth: 乱数を読めない: %w", err)
	}
	uid, err := uuid.NewRandomFromReader(readFunc(s.deps.Random))
	if err != nil {
		return StoredUser{}, fmt.Errorf("auth: 乱数を読めない: %w", err)
	}
	if info.providerUserID == nil || !notBlank(*info.providerUserID) {
		return StoredUser{}, errors.New("auth: Google か GitHub の利用者の ID が無い")
	}
	if info.email != nil && len(emailErrors(*info.email)) > 0 {
		return StoredUser{}, errors.New("auth: Google か GitHub のメールアドレスの形が正しくない")
	}
	id := pgtype.UUID{Bytes: uid, Valid: true}
	u := StoredUser{
		Row: sqlcgen.UpsertUserParams{
			ID:        id,
			Email:     optionalText(info.email),
			Username:  optionalText(info.username),
			CreatedAt: now,
			UpdatedAt: now,
		},
		Providers: []sqlcgen.InsertUserAuthProviderParams{{
			ID:             pgtype.UUID{Bytes: pid, Valid: true},
			UserID:         id,
			ProviderName:   provider,
			ProviderUserID: *info.providerUserID,
			CreatedAt:      now,
			UpdatedAt:      now,
		}},
		Roles: []string{"USER"},
	}
	if info.email != nil {
		u.Row.EmailVerifiedAt = now
	}
	if err := saveUser(ctx, q, u); err != nil {
		return StoredUser{}, err
	}
	if err := q.InsertTokenVersion(ctx, sqlcgen.InsertTokenVersionParams{UserID: id, UpdatedAt: now}); err != nil {
		return StoredUser{}, fmt.Errorf("auth: 世代の番号の行を足せない: %w", err)
	}
	if info.email == nil {
		return u, nil
	}
	// Java 版の FreeMarker は、null の名前を差し込めずに例外にする。
	if info.username == nil {
		return StoredUser{}, errors.New("auth: 名前の無い利用者には登録の完了のメールを作れない")
	}
	if err := s.sendMail(ctx, *info.email, userRegisteredMail(s.deps.App, *info.username)); err != nil {
		return StoredUser{}, err
	}
	return u, nil
}

// optionalText は、p が nil なら NULL の、そうでなければ空の文字列も含めて p の文字列の列の値を作る。
func optionalText(p *string) pgtype.Text {
	if p == nil {
		return pgtype.Text{}
	}
	return pgtype.Text{String: *p, Valid: true}
}
