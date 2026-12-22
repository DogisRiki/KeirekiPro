package auth

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

const (
	githubUserEmailsURL = "https://api.github.com/user/emails"
	githubAPIVersion    = "2022-11-28"
	// oidcResponseLimit は、Google と GitHub の応答の本文を読む上限のバイト数である。応答はどれも数 KB なので、
	// 1 MiB を超える応答は読み切らずに失敗にする。
	oidcResponseLimit = 1 << 20
	// oidcLoginAttempts は、アカウントを探してつなぐ処理の回数の上限である。
	oidcLoginAttempts = 3
)

var (
	errOIDCUserInfo       = errors.New("auth: Google か GitHub から利用者の情報を読めない")
	errOIDCUnverified     = errors.New("auth: 確認の済んでいないアカウントには連携をつながない")
	errOIDCAccountChanged = errors.New("auth: ログインの途中でアカウントが変わった")
	errOIDCAdmin          = errors.New("auth: 管理者は Google か GitHub でログインできない")
	// errOIDCOtherAccount は、確かめ直しで、利用者につないでいないアカウントでログインしたことを表す。
	errOIDCOtherAccount = errors.New("auth: 連携していないアカウントで確かめ直そうとした")
)

// OIDCCallbackResult は、Google か GitHub から戻ったあとの処理の結果である。
type OIDCCallbackResult struct {
	// Location は、画面の移る先の URL である。
	Location string
	// Session は、ログインが終わったときだけ値が入る。
	Session SessionTokens
	// Reauthentication は、本人の確かめ直しが終わったときだけ、Cookie の reauthentication に入れる値が入る。
	Reauthentication string
	// Cause は、失敗したときの元の誤りである。認証の受け口がログに書く。
	Cause error
}

// nil は、値が無いことを表す。
type oidcUserInfo struct {
	providerUserID *string
	email          *string
	username       *string
}

type oidcUser struct {
	id    uuid.UUID
	roles []string
	// tokenVersion は、アカウントを決めたときの世代の番号である。
	tokenVersion int64
}

// HandleOIDCCallback は、Google か GitHub から戻ったあとに、コードを交換し、利用者の情報を読み、アカウントを決めて
// ログインを終える。state があれば、結果によらず state の3つの記録を消す。消せなければ、結果を
// 「認証に失敗しました。…」の失敗にする。
//
// browserValue は、戻ってきたブラウザの Cookie の値である。StartOIDC が返した BrowserValue と同じときだけ、コードを
// 交換する。値が無いときは空にする。
//
// ログインを終えれば、画面の /resume/list を移る先にし、ログインの状態の値を返す。失敗すれば、画面の /login に、
// error の項目として文言を url.QueryEscape でエスケープして付けた URL を移る先にする。確認の済んでいない
// アカウントのときだけ、文言の代わりに unverified_email を付ける。
//
// StartOIDCReauthentication が始めた確かめ直しなら、ログインはせず、画面の /user に戻す。
func (s *Service) HandleOIDCCallback(
	ctx context.Context, code, state, errParam *string, browserValue, redirectURI string,
) OIDCCallbackResult {
	if state != nil {
		r, ok, err := s.findOIDCReauthentication(ctx, *state)
		if err != nil {
			return s.oidcFailure(err)
		}
		if ok {
			return s.handleOIDCReauthentication(ctx, r, code, state, errParam, browserValue, redirectURI)
		}
	}
	user, cause := s.oidcCallback(ctx, code, state, errParam, browserValue, redirectURI)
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
	tokens, err := s.issueSession(ctx, user.id, user.roles, user.tokenVersion)
	if err != nil {
		return s.oidcFailure(err)
	}
	return OIDCCallbackResult{Location: s.deps.App.FrontendBaseURL + "/resume/list", Session: tokens}
}

// handleOIDCReauthentication は、連携先での確かめ直しから戻ったあとの処理を行う。state の記録は、結果によらず消す。
// 画面には、続ける操作か failed を、/user の reauthentication の項目で渡す。
func (s *Service) handleOIDCReauthentication(
	ctx context.Context, r oidcReauthentication, code, state, errParam *string, browserValue, redirectURI string,
) OIDCCallbackResult {
	provider, info, cause := s.fetchOIDCCallbackUser(ctx, code, state, errParam, browserValue, redirectURI)
	var value string
	if cause == nil {
		value, cause = s.finishOIDCReauthentication(ctx, r, provider, info)
	}
	if err := s.removeOIDCSession(ctx, *state); err != nil {
		cause = errors.Join(err, cause)
	}
	location := s.deps.App.FrontendBaseURL + "/user?reauthentication="
	if cause != nil {
		return OIDCCallbackResult{Location: location + "failed", Cause: cause}
	}
	return OIDCCallbackResult{Location: location + string(r.Purpose), Reauthentication: value}
}

func (s *Service) oidcCallback(
	ctx context.Context, code, state, errParam *string, browserValue, redirectURI string,
) (oidcUser, error) {
	provider, info, err := s.fetchOIDCCallbackUser(ctx, code, state, errParam, browserValue, redirectURI)
	if err != nil {
		return oidcUser{}, err
	}
	return s.oidcLogin(ctx, provider, info)
}

// fetchOIDCCallbackUser は、戻ってきた値を確かめ、コードを交換して、連携先の小文字の名前と利用者の情報を返す。
func (s *Service) fetchOIDCCallbackUser(
	ctx context.Context, code, state, errParam *string, browserValue, redirectURI string,
) (string, oidcUserInfo, error) {
	if errParam != nil {
		return "", oidcUserInfo{}, fmt.Errorf("auth: Google か GitHub がログインを断った(error=%q)", *errParam)
	}
	if code == nil || state == nil {
		return "", oidcUserInfo{}, errors.New("auth: code か state が無い")
	}
	provider, verifier, err := s.findOIDCSession(ctx, *state)
	if err != nil {
		return "", oidcUserInfo{}, err
	}
	if subtle.ConstantTimeCompare([]byte(browserValue), []byte(oidcBrowserValue(verifier))) != 1 {
		return "", oidcUserInfo{}, errors.New("auth: ログインを始めたブラウザではない")
	}
	p, ok := s.oidcProvider(provider)
	if !ok {
		return "", oidcUserInfo{}, fmt.Errorf("auth: 対象の外の provider %q の記録", provider)
	}
	name := strings.ToLower(provider)
	accessToken, err := s.exchangeOIDCCode(ctx, p, *code, verifier, redirectURI)
	if err != nil {
		return "", oidcUserInfo{}, err
	}
	info, err := s.fetchOIDCUserInfo(ctx, name, p, accessToken)
	if err != nil {
		return "", oidcUserInfo{}, fmt.Errorf("%w: %w", errOIDCUserInfo, err)
	}
	return name, info, nil
}

func (s *Service) oidcFailure(cause error) OIDCCallbackResult {
	location := s.deps.App.FrontendBaseURL + "/login?error="
	switch {
	case errors.Is(cause, errOIDCUnverified):
		location += "unverified_email"
	case errors.Is(cause, errOIDCUserInfo):
		location += url.QueryEscape(MessageOIDCUserInfoFailed)
	case errors.Is(cause, errOIDCAdmin):
		location += url.QueryEscape(MessageAdminNeedsWebAuthnLogin)
	default:
		location += url.QueryEscape(MessageOIDCFailed)
	}
	return OIDCCallbackResult{Location: location, Cause: cause}
}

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

func (s *Service) removeOIDCSession(ctx context.Context, state string) error {
	for _, key := range []string{
		oidcStateKeyPrefix + state, oidcProviderKeyPrefix + state, oidcCodeVerifierKeyPrefix + state, oidcReauthenticationKeyPrefix + state,
	} {
		if err := s.deleteKey(ctx, key); err != nil {
			return err
		}
	}
	return nil
}

type oidcTokenResponse struct {
	AccessToken string `json:"access_token"`
	Error       string `json:"error"`
}

// nil は、項目が無いか null を表す。
type oidcGoogleUser struct {
	Sub           *string `json:"sub"`
	Email         *string `json:"email"`
	EmailVerified bool    `json:"email_verified"`
	Name          *string `json:"name"`
}

// nil は、項目が無いか null を表す。
type oidcGitHubUser struct {
	ID    *int64  `json:"id"`
	Login *string `json:"login"`
}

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
// メールアドレスの一覧から主で確認済みのメールアドレスを読む。本文が null のときと、encoding/json で読めないときと、
// メールアドレスの一覧を読めないときは、誤りにする。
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
	email, err := s.githubPrimaryEmail(ctx, accessToken)
	if err != nil {
		return oidcUserInfo{}, err
	}
	return oidcUserInfo{providerUserID: id, email: email, username: u.Login}, nil
}

// githubPrimaryEmail は、メールアドレスの一覧を先頭から見て、primary と verified の両方が真の最初の要素の
// メールアドレスを返す。当たる要素が無いときは、nil を返す。一覧を送れないとき、本文を読めないとき、本文が null のとき、
// 本文を encoding/json で一覧として読めないときは、誤りにする。
func (s *Service) githubPrimaryEmail(ctx context.Context, accessToken string) (*string, error) {
	req, err := s.oidcGet(ctx, githubUserEmailsURL, "github", accessToken)
	if err != nil {
		return nil, err
	}
	body, err := s.oidcDo(req, false)
	if err != nil {
		return nil, fmt.Errorf("auth: GitHub のメールアドレスの一覧を読めない: %w", err)
	}
	var emails []oidcGitHubEmail
	if err := json.Unmarshal(body, &emails); err != nil {
		return nil, fmt.Errorf("auth: GitHub のメールアドレスの一覧を読めない: %w", err)
	}
	if emails == nil {
		return nil, errors.New("auth: GitHub のメールアドレスの一覧が null")
	}
	for _, e := range emails {
		if e.Primary && e.Verified {
			return e.Email, nil
		}
	}
	return nil, nil
}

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

// oidcDo は、req を送り、応答の本文を返す。状態の番号は確かめない。Google と GitHub が誤りを返したときは、
// 呼ぶ側が本文の項目で失敗を見分ける。jsonOnly が真なら、Content-Type が application/json か application/*+json
// でない応答を誤りにする。本文が oidcResponseLimit を超えれば誤りにする。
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

func jsonMediaType(contentType string) bool {
	mediaType, _, err := mime.ParseMediaType(contentType)
	if err != nil {
		return false
	}
	return mediaType == "application/json" ||
		(strings.HasPrefix(mediaType, "application/") && strings.HasSuffix(mediaType, "+json"))
}

// oidcLogin は、アカウントを決め、ログインする利用者を返す。Google か GitHub の利用者の ID でつないだアカウントが
// あればそれを、無ければ同じメールアドレスのアカウントを使う。同じメールアドレスのアカウントの確認が済んでいなければ
// errOIDCUnverified を返す。どちらも無ければ、新しいアカウントを作り、メールアドレスがあれば登録の完了のメールを送る。
//
// アカウントの書き換えは、ほかの書き換えと1つずつ順に行う。順番を待つには利用者の ID が要るので、先に探して ID を決め、
// 順番が来てから探し直す。待つ間に連携の解除や退会が終わって、探した結果が変わっていれば、はじめからやり直す。
func (s *Service) oidcLogin(ctx context.Context, provider string, info oidcUserInfo) (oidcUser, error) {
	for range oidcLoginAttempts {
		expected, found, err := s.findOIDCAccount(ctx, sqlcgen.New(s.deps.Pool), provider, info, s.dbNow())
		if err != nil {
			return oidcUser{}, err
		}
		var user oidcUser
		if found {
			id := uuid.UUID(expected.Row.ID.Bytes)
			err = s.inUserTransaction(ctx, id, func(q *sqlcgen.Queries) error {
				user, err = s.linkOIDCAccount(ctx, q, id, provider, info)
				return err
			})
		} else {
			err = s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
				u, err := s.createOIDCUser(ctx, q, provider, info, s.dbNow())
				// createOIDCUser は、世代の番号の行を 0 で足す。
				user = oidcUser{id: u.Row.ID.Bytes, roles: u.Roles}
				return err
			})
		}
		if errors.Is(err, errOIDCAccountChanged) {
			continue
		}
		if err != nil {
			return oidcUser{}, err
		}
		return user, nil
	}
	return oidcUser{}, errOIDCAccountChanged
}

func (s *Service) linkOIDCAccount(ctx context.Context, q *sqlcgen.Queries, id uuid.UUID, provider string, info oidcUserInfo) (oidcUser, error) {
	now := s.dbNow()
	u, found, err := s.findOIDCAccount(ctx, q, provider, info, now)
	if err != nil {
		return oidcUser{}, err
	}
	if !found || u.Row.ID.Bytes != id {
		return oidcUser{}, errOIDCAccountChanged
	}
	// 連携をつなぐ前に断り、断ったログインで連携が増えないようにする。
	if slices.Contains(u.Roles, adminRole) {
		return oidcUser{}, errOIDCAdmin
	}
	if err := s.linkOIDCProvider(&u, provider, info, now); err != nil {
		return oidcUser{}, err
	}
	if err := saveUser(ctx, q, u); err != nil {
		return oidcUser{}, err
	}
	version, err := loadTokenVersion(ctx, q, id)
	if err != nil {
		return oidcUser{}, err
	}
	return oidcUser{id: id, roles: u.Roles, tokenVersion: version}, nil
}

// findOIDCAccount は、つなぐアカウントを探す。Google か GitHub の利用者の ID で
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

func containsUUID(ids []uuid.UUID, id uuid.UUID) bool {
	for _, v := range ids {
		if v == id {
			return true
		}
	}
	return false
}

// applyReturnedEmail は、Google か GitHub が返した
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

// createOIDCUser は、連携の ID、利用者の ID の順に ID を作り、役割 USER の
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
			ID:             id,
			Email:          optionalText(info.email),
			Username:       optionalText(info.username),
			CreatedAt:      now,
			UpdatedAt:      now,
			AdminMailOptIn: true,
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
	// 登録の完了のメールの文面は名前を差し込むので、名前が無ければ誤りにし、アカウントの作成も取り消す。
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
