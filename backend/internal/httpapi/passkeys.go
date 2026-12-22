package httpapi

import (
	"context"
	"encoding/json"
	"net/http"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
)

func (h *authHandlers) optionsResponse(o auth.PasskeyOptions) authResponse {
	return authJSON(http.StatusOK, o.PublicKey, auth.PasskeyCeremonyCookie(o.Ceremony, h.secure, h.now()))
}

func (h *authHandlers) usedCeremony() string {
	return auth.DeleteCookie(auth.PasskeyCeremonyCookieName, auth.PasskeyCeremonyCookiePath, h.secure)
}

func (h *authHandlers) usedReauthentication() string {
	return auth.DeleteCookie(auth.ReauthenticationCookieName, auth.ReauthenticationCookiePath, h.secure)
}

// StartRegistrationPasskey は、新規の登録のパスキーの作成を始める。使えないリンクのときも 200 で答え、本文の result で伝える。
func (h *authHandlers) StartRegistrationPasskey(
	ctx context.Context, req gen.StartRegistrationPasskeyRequestObject,
) (gen.StartRegistrationPasskeyResponseObject, error) {
	if e := auth.ValidateCompleteRegistration(req.Body.Token, req.Body.Username); e != nil {
		return h.fail(e)
	}
	options, result, err := h.svc.StartRegistrationPasskey(ctx, req.Body.Token, req.Body.Username)
	if err != nil {
		return h.fail(err)
	}
	if options.Ceremony == "" {
		return authJSON(http.StatusOK, registrationPasskeyBody{Result: result}), nil
	}
	return authJSON(http.StatusOK, registrationPasskeyBody{Result: result, PublicKey: options.PublicKey},
		auth.PasskeyCeremonyCookie(options.Ceremony, h.secure, h.now())), nil
}

// StartPasskeyLogin は、パスキーのログインを始める。
func (h *authHandlers) StartPasskeyLogin(ctx context.Context, _ gen.StartPasskeyLoginRequestObject) (gen.StartPasskeyLoginResponseObject, error) {
	options, err := h.svc.StartPasskeyLogin(ctx)
	if err != nil {
		return h.fail(err)
	}
	return h.optionsResponse(options), nil
}

// LoginWithPasskey は、パスキーでログインする。2段階認証の確認のコードは求めない。
func (h *authHandlers) LoginWithPasskey(ctx context.Context, req gen.LoginWithPasskeyRequestObject) (gen.LoginWithPasskeyResponseObject, error) {
	s, err := h.svc.LoginWithPasskey(ctx, value(req.Params.PasskeyCeremony), *req.Body)
	if err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusOK, append(h.sessionCookies(s), h.usedCeremony())...), nil
}

// RequestPasskeyEnrollment は、パスキーの再登録を受け付ける。アカウントがあるかどうかによらず、204 で答える。
func (h *authHandlers) RequestPasskeyEnrollment(
	ctx context.Context, req gen.RequestPasskeyEnrollmentRequestObject,
) (gen.RequestPasskeyEnrollmentResponseObject, error) {
	if e := auth.ValidatePasswordResetRequest(req.Body.Email); e != nil {
		return h.fail(e)
	}
	if err := h.svc.RequestPasskeyEnrollment(ctx, req.Body.Email); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// VerifyPasskeyEnrollment は、パスキーの登録用のトークンが使えるかを確かめる。
func (h *authHandlers) VerifyPasskeyEnrollment(
	ctx context.Context, req gen.VerifyPasskeyEnrollmentRequestObject,
) (gen.VerifyPasskeyEnrollmentResponseObject, error) {
	if err := h.svc.VerifyPasskeyEnrollment(ctx, req.Body.Token); err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent), nil
}

// StartPasskeyEnrollment は、登録用のトークンで、パスキーの作成を始める。
func (h *authHandlers) StartPasskeyEnrollment(
	ctx context.Context, req gen.StartPasskeyEnrollmentRequestObject,
) (gen.StartPasskeyEnrollmentResponseObject, error) {
	options, err := h.svc.StartPasskeyEnrollment(ctx, req.Body.Token)
	if err != nil {
		return h.fail(err)
	}
	return h.optionsResponse(options), nil
}

// CompletePasskeyEnrollment は、登録用のトークンで、パスキーを登録する。管理者の必須の登録のときだけ、ログインの状態の Cookie も返す。
func (h *authHandlers) CompletePasskeyEnrollment(
	ctx context.Context, req gen.CompletePasskeyEnrollmentRequestObject,
) (gen.CompletePasskeyEnrollmentResponseObject, error) {
	s, err := h.svc.CompletePasskeyEnrollment(ctx, req.Body.Token,
		value(req.Params.PasskeyCeremony), req.Body.Credential, requestInfo(ctx).userAgent)
	if err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent, h.withSession(s, h.usedCeremony())...), nil
}

// withSession は、ログインの状態の値 s があるときだけ、cookies の前にログインの状態の Cookie を足す。
func (h *authHandlers) withSession(s auth.SessionTokens, cookies ...string) []string {
	if s.AccessToken == "" {
		return cookies
	}
	return append(h.sessionCookies(s), cookies...)
}

// StartPasskeyRegistration は、ログイン中の利用者のパスキーの作成を始める。
func (h *authHandlers) StartPasskeyRegistration(
	ctx context.Context, req gen.StartPasskeyRegistrationRequestObject,
) (gen.StartPasskeyRegistrationResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	options, err := h.svc.StartPasskeyRegistration(ctx, id, value(req.Params.Reauthentication))
	if err != nil {
		return h.fail(err)
	}
	return h.optionsResponse(options), nil
}

// RegisterPasskey は、ログイン中の利用者のパスキーを登録する。登録でパスワードが消えたときは、ほかの端末のログインの状態が
// 使えなくなるので、この端末の新しいログインの状態の Cookie も返す。
func (h *authHandlers) RegisterPasskey(ctx context.Context, req gen.RegisterPasskeyRequestObject) (gen.RegisterPasskeyResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	s, err := h.svc.RegisterPasskey(ctx, id, value(req.Params.Reauthentication),
		value(req.Params.PasskeyCeremony), *req.Body, requestInfo(ctx).userAgent)
	if err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent, h.withSession(s, h.usedCeremony(), h.usedReauthentication())...), nil
}

// DeletePasskey は、ログイン中の利用者のパスキーを消す。ほかの端末のログインの状態が使えなくなるので、この端末の新しい
// ログインの状態の Cookie を返す。
func (h *authHandlers) DeletePasskey(ctx context.Context, req gen.DeletePasskeyRequestObject) (gen.DeletePasskeyResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	s, err := h.svc.DeletePasskey(ctx, id, value(req.Params.Reauthentication), req.PasskeyId)
	if err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent, append(h.sessionCookies(s), h.usedReauthentication())...), nil
}

// StartPasskeyReauthentication は、パスキーでの本人の確かめ直しを始める。
func (h *authHandlers) StartPasskeyReauthentication(
	ctx context.Context, _ gen.StartPasskeyReauthenticationRequestObject,
) (gen.StartPasskeyReauthenticationResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	options, err := h.svc.StartPasskeyReauthentication(ctx, id)
	if err != nil {
		return h.fail(err)
	}
	return h.optionsResponse(options), nil
}

// ReauthenticateWithPasskey は、パスキーで本人を確かめ直す。
func (h *authHandlers) ReauthenticateWithPasskey(
	ctx context.Context, req gen.ReauthenticateWithPasskeyRequestObject,
) (gen.ReauthenticateWithPasskeyResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	reauth, err := h.svc.ReauthenticateWithPasskey(ctx, id, value(req.Params.PasskeyCeremony), *req.Body)
	if err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent, auth.ReauthenticationCookie(reauth, h.secure, h.now()), h.usedCeremony()), nil
}

// ReauthenticateWithPassword は、パスワードで本人を確かめ直す。2段階認証が有効な利用者には、202 と、続けて確認のコードを
// 確かめるための Cookie で答える。
func (h *authHandlers) ReauthenticateWithPassword(
	ctx context.Context, req gen.ReauthenticateWithPasswordRequestObject,
) (gen.ReauthenticateWithPasswordResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	if e := auth.ValidateReauthenticationPassword(req.Body.Password); e != nil {
		return h.fail(e)
	}
	res, err := h.svc.ReauthenticateWithPassword(ctx, id, req.Body.Password)
	if err != nil {
		return h.fail(err)
	}
	if res.TwoFactorChallenge != "" {
		return authNoBody(http.StatusAccepted, auth.ReauthenticationChallengeCookie(res.TwoFactorChallenge, h.secure, h.now())), nil
	}
	return authNoBody(http.StatusNoContent, auth.ReauthenticationCookie(res.Reauthentication, h.secure, h.now())), nil
}

// ReauthenticateWithTwoFactorCode は、パスワードに続けて、2段階認証の確認のコードで本人を確かめ直す。
func (h *authHandlers) ReauthenticateWithTwoFactorCode(
	ctx context.Context, req gen.ReauthenticateWithTwoFactorCodeRequestObject,
) (gen.ReauthenticateWithTwoFactorCodeResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	if e := auth.ValidateTwoFactor(req.Body.Code); e != nil {
		return h.fail(e)
	}
	reauth, err := h.svc.ReauthenticateWithTwoFactorCode(ctx, id, value(req.Params.ReauthenticationChallenge), req.Body.Code)
	if err != nil {
		return h.fail(err)
	}
	return authNoBody(http.StatusNoContent, auth.ReauthenticationCookie(reauth, h.secure, h.now()),
		auth.DeleteCookie(auth.ReauthenticationChallengeCookieName, auth.ReauthenticationChallengeCookiePath, h.secure)), nil
}

// StartOidcReauthentication は、Google か GitHub での本人の確かめ直しを始める。
func (h *authHandlers) StartOidcReauthentication(
	ctx context.Context, req gen.StartOidcReauthenticationRequestObject,
) (gen.StartOidcReauthenticationResponseObject, error) {
	id, ok := authctx.UserID(ctx)
	if !ok {
		return authResponse{}, errNoLoginUser
	}
	if !req.Body.Purpose.Valid() {
		return badRequest(), nil
	}
	start, err := h.svc.StartOIDCReauthentication(ctx, id, req.Body.Provider,
		auth.OIDCReauthenticationPurpose(req.Body.Purpose), h.redirectURI(ctx))
	if err != nil {
		return h.fail(err)
	}
	return authJSON(http.StatusOK, gen.StartOidcReauthenticationResponse{AuthorizationUrl: start.URL},
		auth.OIDCCookie(start, h.secure, h.now())), nil
}

// publicKey は、値が無いときも null として書く。
type registrationPasskeyBody struct {
	Result    string          `json:"result"`
	PublicKey json.RawMessage `json:"publicKey"`
}

// passkeyRegistrationToken は、値が無いときも null として書く。
type passkeyTokenBody struct {
	PasskeyRegistrationToken *string `json:"passkeyRegistrationToken"`
}

func newPasskeyTokenBody(token string) passkeyTokenBody {
	if token == "" {
		return passkeyTokenBody{}
	}
	return passkeyTokenBody{PasskeyRegistrationToken: &token}
}

var (
	_ gen.StartRegistrationPasskeyResponseObject        = authResponse{}
	_ gen.StartPasskeyLoginResponseObject               = authResponse{}
	_ gen.LoginWithPasskeyResponseObject                = authResponse{}
	_ gen.RequestPasskeyEnrollmentResponseObject        = authResponse{}
	_ gen.VerifyPasskeyEnrollmentResponseObject         = authResponse{}
	_ gen.StartPasskeyEnrollmentResponseObject          = authResponse{}
	_ gen.CompletePasskeyEnrollmentResponseObject       = authResponse{}
	_ gen.StartPasskeyRegistrationResponseObject        = authResponse{}
	_ gen.RegisterPasskeyResponseObject                 = authResponse{}
	_ gen.DeletePasskeyResponseObject                   = authResponse{}
	_ gen.StartPasskeyReauthenticationResponseObject    = authResponse{}
	_ gen.ReauthenticateWithPasskeyResponseObject       = authResponse{}
	_ gen.ReauthenticateWithPasswordResponseObject      = authResponse{}
	_ gen.ReauthenticateWithTwoFactorCodeResponseObject = authResponse{}
	_ gen.StartOidcReauthenticationResponseObject       = authResponse{}
)

// VisitStartRegistrationPasskeyResponse は、応答を書く。
func (r authResponse) VisitStartRegistrationPasskeyResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitStartPasskeyLoginResponse は、応答を書く。
func (r authResponse) VisitStartPasskeyLoginResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitLoginWithPasskeyResponse は、応答を書く。
func (r authResponse) VisitLoginWithPasskeyResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitRequestPasskeyEnrollmentResponse は、応答を書く。
func (r authResponse) VisitRequestPasskeyEnrollmentResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitVerifyPasskeyEnrollmentResponse は、応答を書く。
func (r authResponse) VisitVerifyPasskeyEnrollmentResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitStartPasskeyEnrollmentResponse は、応答を書く。
func (r authResponse) VisitStartPasskeyEnrollmentResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitCompletePasskeyEnrollmentResponse は、応答を書く。
func (r authResponse) VisitCompletePasskeyEnrollmentResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitStartPasskeyRegistrationResponse は、応答を書く。
func (r authResponse) VisitStartPasskeyRegistrationResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitRegisterPasskeyResponse は、応答を書く。
func (r authResponse) VisitRegisterPasskeyResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitDeletePasskeyResponse は、応答を書く。
func (r authResponse) VisitDeletePasskeyResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitStartPasskeyReauthenticationResponse は、応答を書く。
func (r authResponse) VisitStartPasskeyReauthenticationResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitReauthenticateWithPasskeyResponse は、応答を書く。
func (r authResponse) VisitReauthenticateWithPasskeyResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitReauthenticateWithPasswordResponse は、応答を書く。
func (r authResponse) VisitReauthenticateWithPasswordResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitReauthenticateWithTwoFactorCodeResponse は、応答を書く。
func (r authResponse) VisitReauthenticateWithTwoFactorCodeResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitStartOidcReauthenticationResponse は、応答を書く。
func (r authResponse) VisitStartOidcReauthenticationResponse(w http.ResponseWriter) error {
	return r.write(w)
}
