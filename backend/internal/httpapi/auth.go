package httpapi

import (
	"context"
	"log/slog"
	"net/http"
	"time"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/logging"
)

// AuthService は、受け口が使う認証の処理である。*auth.Service が満たす。
type AuthService interface {
	Login(ctx context.Context, email, password string) (auth.LoginResult, error)
	VerifyTwoFactor(ctx context.Context, challenge, code string) (auth.SessionTokens, error)
	Refresh(ctx context.Context, refreshToken string) (string, error)
	Logout(ctx context.Context, refreshToken, accessToken string) error
	Register(ctx context.Context, email string, adminMailOptIn *bool) error
	CompleteRegistration(ctx context.Context, in auth.CompleteRegistrationInput) (string, error)
	VerifyEmail(ctx context.Context, token string) (auth.VerifyEmailResult, error)
	ResendEmailVerification(ctx context.Context, token string) error
	ResendEmailVerificationForLogin(ctx context.Context, email, password string) error
	RequestPasswordReset(ctx context.Context, email string) error
	VerifyPasswordResetToken(ctx context.Context, token string) error
	ResetPassword(ctx context.Context, token, newPassword string) error
	StartOIDC(ctx context.Context, provider, redirectURI string) (auth.OIDCStart, error)
	HandleOIDCCallback(ctx context.Context, code, state, errParam *string, browserValue, redirectURI string) auth.OIDCCallbackResult
}

var _ AuthService = (*auth.Service)(nil)

// authHandlers は、認証の操作の受け口である。要求の値を検査して認証の処理に渡し、結果を、画面が読む
// 状態の番号と Cookie と本文で答える。*auth.Error は authErrorResponse の形で答え、ほかの誤りは、生成したコードの
// 誤りの処理に渡して 500 にする。
type authHandlers struct {
	svc AuthService
	// logger は、Google と GitHub から戻ったときの失敗の元の誤りを書く。
	logger *slog.Logger
	// secure は、Cookie に Secure を付けるかである。
	secure bool
	// apiBaseURL は、設定 App.APIBaseURL である。空でなければ、戻り先の URL をこの値から作る。
	apiBaseURL string
	// now は、今の時刻を返す。Cookie twoFactorChallenge と、Google か GitHub のログインを始めたブラウザの Cookie の
	// Expires に使う。
	now func() time.Time
}

// newAuthHandlers は、認証の操作の受け口を作る。
func newAuthHandlers(svc AuthService, logger *slog.Logger, secure bool, apiBaseURL string, now func() time.Time) *authHandlers {
	return &authHandlers{svc: svc, logger: logger, secure: secure, apiBaseURL: apiBaseURL, now: now}
}

// fail は、err が *auth.Error を含めばその応答を、含まなければ err をそのまま返す。
func (h *authHandlers) fail(err error) (authResponse, error) {
	if r, ok := authErrorResponse(err, h.secure); ok {
		return r, nil
	}
	return authResponse{}, err
}

// sessionCookies は、Cookie accessToken と refreshToken をこの順に並べる。
func (h *authHandlers) sessionCookies(s auth.SessionTokens) []string {
	return []string{
		auth.SessionCookie("accessToken", s.AccessToken, h.secure),
		auth.SessionCookie("refreshToken", s.RefreshToken, h.secure),
	}
}

// value は、無い Cookie と本文の項目を空の値にする。認証の処理は、空の値を、値が無いものとして扱う。
func value(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

// Login は、ログインする。2段階認証が有効な利用者には 202 と Cookie twoFactorChallenge で、無効な利用者には
// 200 と Cookie accessToken と refreshToken で答える。どちらも本文を書かない。
func (h *authHandlers) Login(ctx context.Context, req gen.LoginRequestObject) (gen.LoginResponseObject, error) {
	if e := auth.ValidateLogin(req.Body.Email, req.Body.Password); e != nil {
		return h.fail(e)
	}
	res, err := h.svc.Login(ctx, req.Body.Email, req.Body.Password)
	if err != nil {
		return h.fail(err)
	}
	if res.TwoFactorChallenge != "" {
		return authNoBody(http.StatusAccepted, auth.ChallengeCookie(res.TwoFactorChallenge, h.secure, h.now())), nil
	}
	return authNoBody(http.StatusOK, h.sessionCookies(res.Session)...), nil
}

// VerifyTwoFactorAuth は、2段階認証の確認のコードを確かめる。確認のコードを検査してから、Cookie twoFactorChallenge
// の値を処理に渡す。成功したら 200 と、Cookie accessToken、refreshToken、twoFactorChallenge を消す Cookie で答える。
func (h *authHandlers) VerifyTwoFactorAuth(
	ctx context.Context, req gen.VerifyTwoFactorAuthRequestObject,
) (gen.VerifyTwoFactorAuthResponseObject, error) {
	if e := auth.ValidateTwoFactor(req.Body.Code); e != nil {
		return h.fail(e)
	}
	s, err := h.svc.VerifyTwoFactor(ctx, value(req.Params.TwoFactorChallenge), req.Body.Code)
	if err != nil {
		return h.fail(err)
	}
	cookies := append(h.sessionCookies(s), auth.DeleteCookie(auth.ChallengeCookieName, auth.ChallengeCookiePath, h.secure))
	return authNoBody(http.StatusOK, cookies...), nil
}

// RefreshToken は、Cookie refreshToken で、アクセストークンを作り直す。200 と Cookie accessToken で答える。
func (h *authHandlers) RefreshToken(ctx context.Context, req gen.RefreshTokenRequestObject) (gen.RefreshTokenResponseObject, error) {
	access, err := h.svc.Refresh(ctx, value(req.Params.RefreshToken))
	if err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusOK, auth.SessionCookie("accessToken", access, h.secure)), nil
}

// Logout は、ログアウトする。204 と、Cookie accessToken と refreshToken を消す Cookie で答える。
func (h *authHandlers) Logout(ctx context.Context, req gen.LogoutRequestObject) (gen.LogoutResponseObject, error) {
	if err := h.svc.Logout(ctx, value(req.Params.RefreshToken), value(req.Params.AccessToken)); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent,
		auth.DeleteCookie("accessToken", "/", h.secure), auth.DeleteCookie("refreshToken", "/", h.secure)), nil
}

// RegisterUser は、新規の登録を受け付ける。アカウントがあるかどうかによらず、202 で答える。
func (h *authHandlers) RegisterUser(ctx context.Context, req gen.RegisterUserRequestObject) (gen.RegisterUserResponseObject, error) {
	if e := auth.ValidateRegister(req.Body.Email); e != nil {
		return h.fail(e)
	}
	if err := h.svc.Register(ctx, req.Body.Email, req.Body.AdminMailOptIn); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusAccepted), nil
}

// CompleteUserRegistration は、ユーザー名とパスワードを受け取り、新規の登録を終える。200 と
// {result, passwordResetToken} で答える。passwordResetToken はいつも null である。
func (h *authHandlers) CompleteUserRegistration(
	ctx context.Context, req gen.CompleteUserRegistrationRequestObject,
) (gen.CompleteUserRegistrationResponseObject, error) {
	b := req.Body
	if e := auth.ValidateCompleteRegistration(b.Token, b.Username, b.Password, b.ConfirmPassword); e != nil {
		return h.fail(e)
	}
	result, err := h.svc.CompleteRegistration(ctx,
		auth.CompleteRegistrationInput{Token: b.Token, Username: b.Username, Password: b.Password})
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, verifyEmailBody{Result: result}), nil
}

// VerifyEmail は、メールアドレスを確かめる。200 と {result, passwordResetToken} で答える。
func (h *authHandlers) VerifyEmail(ctx context.Context, req gen.VerifyEmailRequestObject) (gen.VerifyEmailResponseObject, error) {
	if e := auth.ValidateEmailVerificationToken(req.Body.Token); e != nil {
		return h.fail(e)
	}
	res, err := h.svc.VerifyEmail(ctx, req.Body.Token)
	if err != nil {
		return h.fail(err)
	}
	body := verifyEmailBody{Result: res.Result}
	if res.PasswordResetToken != "" {
		body.PasswordResetToken = &res.PasswordResetToken
	}
	return authJSON(http.StatusOK, body), nil
}

// ResendEmailVerification は、確認のメールを送り直す。204 で答える。
func (h *authHandlers) ResendEmailVerification(
	ctx context.Context, req gen.ResendEmailVerificationRequestObject,
) (gen.ResendEmailVerificationResponseObject, error) {
	if e := auth.ValidateEmailVerificationToken(req.Body.Token); e != nil {
		return h.fail(e)
	}
	if err := h.svc.ResendEmailVerification(ctx, req.Body.Token); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// ResendEmailVerificationForLogin は、ログインの画面から確認のメールを送り直す。204 で答える。
func (h *authHandlers) ResendEmailVerificationForLogin(
	ctx context.Context, req gen.ResendEmailVerificationForLoginRequestObject,
) (gen.ResendEmailVerificationForLoginResponseObject, error) {
	if e := auth.ValidateResendEmailVerificationForLogin(req.Body.Email, req.Body.Password); e != nil {
		return h.fail(e)
	}
	if err := h.svc.ResendEmailVerificationForLogin(ctx, req.Body.Email, req.Body.Password); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// RequestPasswordReset は、パスワードの再設定のメールを送る。204 で答える。
func (h *authHandlers) RequestPasswordReset(
	ctx context.Context, req gen.RequestPasswordResetRequestObject,
) (gen.RequestPasswordResetResponseObject, error) {
	if e := auth.ValidatePasswordResetRequest(req.Body.Email); e != nil {
		return h.fail(e)
	}
	if err := h.svc.RequestPasswordReset(ctx, req.Body.Email); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// VerifyPasswordResetToken は、パスワードの再設定の値が有効かを確かめる。本文は検査しない。204 で答える。
func (h *authHandlers) VerifyPasswordResetToken(
	ctx context.Context, req gen.VerifyPasswordResetTokenRequestObject,
) (gen.VerifyPasswordResetTokenResponseObject, error) {
	if err := h.svc.VerifyPasswordResetToken(ctx, value(req.Body.Token)); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// ResetPassword は、パスワードを再設定する。新しいパスワードを検査し、再設定の値は検査しない。
// 204 で答える。
func (h *authHandlers) ResetPassword(ctx context.Context, req gen.ResetPasswordRequestObject) (gen.ResetPasswordResponseObject, error) {
	b := req.Body
	if e := auth.ValidateResetPassword(b.Password, b.ConfirmPassword); e != nil {
		return h.fail(e)
	}
	if err := h.svc.ResetPassword(ctx, value(b.Token), b.Password); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// StartOidcAuthorization は、Google か GitHub のログインを始める。200 と、引用符を付けないログインの開始の URL の
// 本文と、始めたブラウザの Cookie で答える。Content-Type は Accept によらず text/plain; charset=utf-8 にする。
func (h *authHandlers) StartOidcAuthorization(
	ctx context.Context, req gen.StartOidcAuthorizationRequestObject,
) (gen.StartOidcAuthorizationResponseObject, error) {
	start, err := h.svc.StartOIDC(ctx, req.Params.Provider, h.redirectURI(ctx))
	if err != nil {
		return h.fail(err)
	}
	return authText(start.URL, auth.OIDCCookie(start, h.secure, h.now())), nil
}

// HandleOidcCallback は、Google か GitHub から戻った要求を処理する。
// 成功なら 302 と Cookie accessToken と refreshToken で、失敗なら 302 で答える。失敗の元の誤りはログに書く。
// 要求に、state に当たる、始めたブラウザの Cookie があれば、結果によらず消す。Cookie が無いときは消す値も書かないので、
// 受けた state の文字が Set-Cookie に入るのは、Cookie の名前として読めたときだけになる。
func (h *authHandlers) HandleOidcCallback(
	ctx context.Context, req gen.HandleOidcCallbackRequestObject,
) (gen.HandleOidcCallbackResponseObject, error) {
	p := req.Params
	name := auth.OIDCCookieName(value(p.State))
	browserValue, found := requestInfo(ctx).cookie(name)
	res := h.svc.HandleOIDCCallback(ctx, p.Code, p.State, p.Error, browserValue, h.redirectURI(ctx))
	if res.Cause != nil {
		h.logger.LogAttrs(ctx, slog.LevelError, "oidc_callback_error", logging.ErrorAttr(res.Cause, nil))
	}
	var cookies []string
	if res.Session.AccessToken != "" {
		cookies = h.sessionCookies(res.Session)
	}
	if found {
		cookies = append(cookies, auth.DeleteCookie(name, auth.OIDCCookiePath, h.secure))
	}
	return authRedirect(res.Location, cookies...), nil
}

// redirectURI は、戻り先の URL を作る。設定 App.APIBaseURL が空でなければその値に、空なら要求の http:// と Host に、
// 経路を足す。
func (h *authHandlers) redirectURI(ctx context.Context) string {
	if h.apiBaseURL != "" {
		return h.apiBaseURL + auth.OIDCCookiePath
	}
	return "http://" + requestInfo(ctx).host + auth.OIDCCookiePath
}

// authRequestInfo は、要求の Host と Accept の行と Cookie である。Google と GitHub の操作の受け口は Host と Cookie を、
// 設定を付けない出力の受け口は Accept の行を使う。
type authRequestInfo struct {
	host    string
	accept  []string
	cookies []*http.Cookie
}

// cookie は、名前が name の Cookie の値を返す。無ければ偽を返す。
func (i authRequestInfo) cookie(name string) (string, bool) {
	for _, c := range i.cookies {
		if c.Name == name {
			return c.Value, true
		}
	}
	return "", false
}

type authRequestKey struct{}

// authRequestMiddleware は、生成したコードの中間処理である。Google と GitHub のログインの開始と戻り先の操作と、
// 設定を付けない出力の操作のときに、要求の Host と Accept の行と Cookie を context に入れる。生成した GET の要求の型は
// Host と Accept を持たず、名前に state の入る Cookie を仕様書の引数に書けないので、この中間処理で渡す。
func authRequestMiddleware(f gen.StrictHandlerFunc, operationID string) gen.StrictHandlerFunc {
	if operationID != "StartOidcAuthorization" && operationID != "HandleOidcCallback" && operationID != "ExportResume" {
		return f
	}
	return func(ctx context.Context, w http.ResponseWriter, r *http.Request, request any) (any, error) {
		info := authRequestInfo{host: r.Host, accept: r.Header.Values("Accept"), cookies: r.Cookies()}
		return f(context.WithValue(ctx, authRequestKey{}, info), w, r, request)
	}
}

// requestInfo は、authRequestMiddleware が context に入れた値を返す。
func requestInfo(ctx context.Context) authRequestInfo {
	info, _ := ctx.Value(authRequestKey{}).(authRequestInfo)
	return info
}
