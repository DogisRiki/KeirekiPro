package httpapi

import (
	"net/http"

	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/users"
)

// 利用者の操作の答えも、認証の操作と同じ authResponse で書く。退会は Set-Cookie を2つ書くためである。
var (
	_ gen.GetUserInfoResponseObject                  = authResponse{}
	_ gen.UpdateUserInfoResponseObject               = authResponse{}
	_ gen.DeleteUserResponseObject                   = authResponse{}
	_ gen.SendAccountEmailVerificationResponseObject = authResponse{}
	_ gen.SetEmailResponseObject                     = authResponse{}
	_ gen.ChangePasswordResponseObject               = authResponse{}
	_ gen.RemoveAuthProviderResponseObject           = authResponse{}
)

// 値の無い項目は省かずに null で書き、連携と役割が無いときは空の並びで書く。
type userInfoBody struct {
	ID                   string   `json:"id"`
	Email                *string  `json:"email"`
	Username             *string  `json:"username"`
	HasPassword          bool     `json:"hasPassword"`
	ProfileImage         *string  `json:"profileImage"`
	TwoFactorAuthEnabled bool     `json:"twoFactorAuthEnabled"`
	AuthProviders        []string `json:"authProviders"`
	Roles                []string `json:"roles"`
	EmailVerified        bool     `json:"emailVerified"`
	PendingEmail         *string  `json:"pendingEmail"`
	AdminMailOptIn       bool     `json:"adminMailOptIn"`

	Passkeys []gen.PasskeyResponse `json:"passkeys"`
}

func newUserInfoBody(u users.UserInfo) userInfoBody {
	passkeys := make([]gen.PasskeyResponse, 0, len(u.Passkeys))
	for _, p := range u.Passkeys {
		body := gen.PasskeyResponse{Id: p.ID, Name: p.Name, CreatedAt: localDateTime(p.CreatedAt)}
		if p.LastUsedAt != nil {
			used := localDateTime(*p.LastUsedAt)
			body.LastUsedAt = &used
		}
		passkeys = append(passkeys, body)
	}
	return userInfoBody{
		ID:                   u.ID.String(),
		Email:                u.Email,
		Username:             u.Username,
		HasPassword:          u.HasPassword,
		ProfileImage:         u.ProfileImage,
		TwoFactorAuthEnabled: u.TwoFactorAuthEnabled,
		AuthProviders:        nonNil(u.AuthProviders),
		Roles:                nonNil(u.Roles),
		EmailVerified:        u.EmailVerified,
		PendingEmail:         u.PendingEmail,
		AdminMailOptIn:       u.AdminMailOptIn,
		Passkeys:             passkeys,
	}
}

// nonNil は、nil の並びを空の並びにする。encoding/json は nil の並びを null と書くためである。
func nonNil(s []string) []string {
	if s == nil {
		return []string{}
	}
	return s
}

// VisitGetUserInfoResponse は、応答を書く。
func (r authResponse) VisitGetUserInfoResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitUpdateUserInfoResponse は、応答を書く。
func (r authResponse) VisitUpdateUserInfoResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitDeleteUserResponse は、応答を書く。
func (r authResponse) VisitDeleteUserResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitSendAccountEmailVerificationResponse は、応答を書く。
func (r authResponse) VisitSendAccountEmailVerificationResponse(w http.ResponseWriter) error {
	return r.write(w)
}

// VisitSetEmailResponse は、応答を書く。
func (r authResponse) VisitSetEmailResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitChangePasswordResponse は、応答を書く。
func (r authResponse) VisitChangePasswordResponse(w http.ResponseWriter) error { return r.write(w) }

// VisitRemoveAuthProviderResponse は、応答を書く。
func (r authResponse) VisitRemoveAuthProviderResponse(w http.ResponseWriter) error { return r.write(w) }
