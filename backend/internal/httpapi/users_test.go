package httpapi

import (
	"context"
	"errors"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
	"github.com/DogisRiki/KeirekiPro/backend/internal/users"
)

func textField(name, value string) string {
	return "--XB\r\nContent-Disposition: form-data; name=\"" + name + "\"\r\n\r\n" + value + "\r\n"
}

func fileField(name, fileName, contentType, value string) string {
	return "--XB\r\nContent-Disposition: form-data; name=\"" + name + "\"; filename=\"" + fileName + "\"\r\nContent-Type: " +
		contentType + "\r\n\r\n" + value + "\r\n"
}

func formBody(parts ...string) string {
	return strings.Join(parts, "") + "--XB--\r\n"
}

func formReader(body io.Reader) *multipart.Reader {
	return multipart.NewReader(body, "XB")
}

func boolPtr(b bool) *bool { return &b }

// TestReadUpdateUserInfoForm_Values は、本文の部分から、名前と画像と2段階認証の設定と受信の設定を取り出すことを確かめる。
func TestReadUpdateUserInfoForm_Values(t *testing.T) {
	noTypeImage := "--XB\r\nContent-Disposition: form-data; name=\"profileImage\"; filename=\"a.png\"\r\n\r\nPNG\r\n"
	for _, tt := range []struct {
		name string
		body string
		want users.UpdateInput
	}{
		{
			name: "4つの項目",
			body: formBody(textField("username", "名前"), textField("twoFactorAuthEnabled", "true"),
				fileField("profileImage", "a.png", "image/png", "PNG"), textField("adminMailOptIn", "false")),
			want: users.UpdateInput{
				UserID: handlerUserID, Username: ptr("名前"), TwoFactorAuthEnabled: boolPtr(true), AdminMailOptIn: boolPtr(false),
				ProfileImage: &users.ImageInput{FileName: "a.png", ContentType: "image/png", Content: []byte("PNG")},
			},
		},
		{name: "項目が無い", body: formBody(), want: users.UpdateInput{UserID: handlerUserID}},
		{
			name: "同じ名前の部分は最初の部分を使う",
			body: formBody(textField("username", "a"), textField("username", "b"),
				textField("twoFactorAuthEnabled", "false"), textField("twoFactorAuthEnabled", "maybe"),
				fileField("profileImage", "a.png", "image/png", "A"), fileField("profileImage", "b.png", "image/gif", "B"),
				textField("adminMailOptIn", "true"), textField("adminMailOptIn", "maybe")),
			want: users.UpdateInput{
				UserID: handlerUserID, Username: ptr("a"), TwoFactorAuthEnabled: boolPtr(false), AdminMailOptIn: boolPtr(true),
				ProfileImage: &users.ImageInput{FileName: "a.png", ContentType: "image/png", Content: []byte("A")},
			},
		},
		{
			name: "ファイルとして送った値も値として読む",
			body: formBody(fileField("username", "a.txt", "text/plain", "a"), fileField("twoFactorAuthEnabled", "b.txt", "text/plain", "1")),
			want: users.UpdateInput{UserID: handlerUserID, Username: ptr("a"), TwoFactorAuthEnabled: boolPtr(true)},
		},
		{name: "空の名前", body: formBody(textField("username", "")), want: users.UpdateInput{UserID: handlerUserID, Username: ptr("")}},
		{
			name: "ほかの名前の部分と、大文字と小文字の違う名前の部分は読まない",
			body: formBody(textField("note", "n"), textField("Username", "a")),
			want: users.UpdateInput{UserID: handlerUserID},
		},
		{name: "ファイルの名前の無い画像は無いものとする", body: formBody(textField("profileImage", "PNG")), want: users.UpdateInput{UserID: handlerUserID}},
		{
			name: "中身が0バイトの画像は無いものとする",
			body: formBody(fileField("profileImage", "a.png", "image/png", "")),
			want: users.UpdateInput{UserID: handlerUserID},
		},
		{
			name: "Content-Type の無い画像は空の Content-Type で渡す",
			body: formBody(noTypeImage),
			want: users.UpdateInput{UserID: handlerUserID, ProfileImage: &users.ImageInput{FileName: "a.png", Content: []byte("PNG")}},
		},
	} {
		got, err := readUpdateUserInfoForm(formReader(strings.NewReader(tt.body)), handlerUserID)
		if err != nil {
			t.Errorf("%s: 誤り = %v", tt.name, err)
			continue
		}
		if !reflect.DeepEqual(got, tt.want) {
			t.Errorf("%s: 読んだ値 = %+v、期待 = %+v", tt.name, got, tt.want)
		}
	}
}

// TestReadUpdateUserInfoForm_TwoFactor は、twoFactorAuthEnabled と adminMailOptIn を strconv.ParseBool で読むことを確かめる。
func TestReadUpdateUserInfoForm_TwoFactor(t *testing.T) {
	values := []struct {
		value string
		want  bool
	}{
		{"true", true},
		{"false", false},
		{"TRUE", true},
		{"False", false},
		{"t", true},
		{"F", false},
		{"1", true},
		{"0", false},
	}
	fields := []struct {
		name  string
		value func(users.UpdateInput) *bool
	}{
		{"twoFactorAuthEnabled", func(in users.UpdateInput) *bool { return in.TwoFactorAuthEnabled }},
		{"adminMailOptIn", func(in users.UpdateInput) *bool { return in.AdminMailOptIn }},
	}
	for _, field := range fields {
		for _, tt := range values {
			got, err := readUpdateUserInfoForm(formReader(strings.NewReader(formBody(textField(field.name, tt.value)))), handlerUserID)
			if v := field.value(got); err != nil || v == nil || *v != tt.want {
				t.Errorf("%s %q: 値 = %v 誤り = %v、期待 = %v", field.name, tt.value, optBool(v), err, tt.want)
			}
		}
		for _, v := range []string{"", "on", "yes", " true", "maybe"} {
			_, err := readUpdateUserInfoForm(formReader(strings.NewReader(formBody(textField(field.name, v)))), handlerUserID)
			if !errors.Is(err, errUpdateUserInfoForm) {
				t.Errorf("%s %q: 誤り = %v、期待 = errUpdateUserInfoForm", field.name, v, err)
			}
		}
	}
}

type failingReader struct{}

func (failingReader) Read([]byte) (int, error) { return 0, errors.New("切れた") }

// TestReadUpdateUserInfoForm_Errors は、読めない本文と、UTF-8 として正しくない名前で、errUpdateUserInfoForm を返すことを確かめる。
func TestReadUpdateUserInfoForm_Errors(t *testing.T) {
	for _, tt := range []struct {
		name string
		body io.Reader
	}{
		{name: "UTF-8 として正しくない名前", body: strings.NewReader(formBody(textField("username", "a\xffb")))},
		{name: "空の本文", body: strings.NewReader("")},
		{name: "区切りの無い本文", body: strings.NewReader("not multipart")},
		{name: "閉じない本文", body: strings.NewReader(textField("username", "a") + "--XB\r\nContent-Disposition: form-data; name=\"x\"\r\n\r\nno end")},
		{name: "読む途中の誤り", body: io.MultiReader(strings.NewReader(textField("username", "a")), failingReader{})},
	} {
		got, err := readUpdateUserInfoForm(formReader(tt.body), handlerUserID)
		if !errors.Is(err, errUpdateUserInfoForm) || !reflect.DeepEqual(got, users.UpdateInput{}) {
			t.Errorf("%s: 値 = %+v 誤り = %v、期待は空の値と errUpdateUserInfoForm", tt.name, got, err)
		}
	}
}

var handlerUserID = uuid.MustParse("6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b")

func loggedIn() context.Context {
	return authctx.With(context.Background(), handlerUserID, []string{"USER"})
}

// 呼ばれた操作と引数を calls に記録し、errs に操作の名前で決めた誤りを返す。GetUserInfo は、誤りが無ければ info を返す。
type fakeUsers struct {
	calls []string
	info  users.UserInfo
	errs  map[string]error
}

func (f *fakeUsers) record(op, format string, args ...any) error {
	f.calls = append(f.calls, op+"("+fmt.Sprintf(format, args...)+")")
	return f.errs[op]
}

func (f *fakeUsers) GetUserInfo(_ context.Context, userID uuid.UUID) (users.UserInfo, error) {
	if err := f.record("GetUserInfo", "%s", userID); err != nil {
		return users.UserInfo{}, err
	}
	return f.info, nil
}

func (f *fakeUsers) UpdateUserInfo(_ context.Context, in users.UpdateInput) error {
	image := "nil"
	if in.ProfileImage != nil {
		image = fmt.Sprintf("%q %q %q", in.ProfileImage.FileName, in.ProfileImage.ContentType, in.ProfileImage.Content)
	}
	return f.record("UpdateUserInfo", "%s, username=%s twoFactor=%s image=%s adminMailOptIn=%s",
		in.UserID, optText(in.Username), optBool(in.TwoFactorAuthEnabled), image, optBool(in.AdminMailOptIn))
}

func (f *fakeUsers) DeleteUser(_ context.Context, userID uuid.UUID) error {
	return f.record("DeleteUser", "%s", userID)
}

func (f *fakeUsers) SendAccountEmailVerification(_ context.Context, userID uuid.UUID) error {
	return f.record("SendAccountEmailVerification", "%s", userID)
}

func (f *fakeUsers) SetEmail(_ context.Context, userID uuid.UUID, reauthentication, email string) error {
	return f.record("SetEmail", "%s, %q, %q", userID, reauthentication, email)
}

func (f *fakeUsers) ChangePassword(_ context.Context, userID uuid.UUID, nowPassword, newPassword string) error {
	return f.record("ChangePassword", "%s, %q, %q", userID, nowPassword, newPassword)
}

func (f *fakeUsers) RemoveAuthProvider(_ context.Context, userID uuid.UUID, provider string) error {
	return f.record("RemoveAuthProvider", "%s, %q", userID, provider)
}

func optText(p *string) string {
	if p == nil {
		return "nil"
	}
	return strconv.Quote(*p)
}

func optBool(p *bool) string {
	if p == nil {
		return "nil"
	}
	return strconv.FormatBool(*p)
}

// 名前の < > & は、json.Marshal のとおり \u003c \u003e \u0026 と書く。
func fullInfo() users.UserInfo {
	created := time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC)
	used := created.Add(24*time.Hour + 120*time.Millisecond)
	return users.UserInfo{
		ID:                   handlerUserID,
		Email:                ptr("user@example.com"),
		Username:             ptr("名前<a&b>"),
		HasPassword:          true,
		ProfileImage:         ptr("http://localhost:4566/bucket/profile-image.png?X-Amz-Signature=abc&X-Amz-Expires=600"),
		TwoFactorAuthEnabled: true,
		AuthProviders:        []string{"github", "google"},
		Roles:                []string{"ADMIN", "USER"},
		EmailVerified:        true,
		PendingEmail:         ptr("next@example.com"),
		AdminMailOptIn:       true,
		Passkeys: []users.Passkey{
			{ID: handlerUserID, Name: "Windows の Chrome", CreatedAt: created, LastUsedAt: &used},
			{ID: handlerUserID, Name: "Mac の Safari", CreatedAt: created},
		},
	}
}

// fullInfoJSON は、fullInfo を userInfoBody の項目の順で書いた本文である。
const fullInfoJSON = `{"id":"6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b","email":"user@example.com","username":"名前\u003ca\u0026b\u003e",` +
	`"hasPassword":true,"profileImage":"http://localhost:4566/bucket/profile-image.png?X-Amz-Signature=abc\u0026X-Amz-Expires=600",` +
	`"twoFactorAuthEnabled":true,"authProviders":["github","google"],"roles":["ADMIN","USER"],"emailVerified":true,` +
	`"pendingEmail":"next@example.com","adminMailOptIn":true,"passkeys":[` +
	`{"createdAt":"2026-01-02T03:04:05","id":"6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b","lastUsedAt":"2026-01-03T03:04:05.12","name":"Windows の Chrome"},` +
	`{"createdAt":"2026-01-02T03:04:05","id":"6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b","lastUsedAt":null,"name":"Mac の Safari"}]}`

func deleteSessionCookies(secure bool) []string {
	attrs := "; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; HttpOnly; SameSite=Lax"
	if secure {
		attrs = "; Path=/; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Secure; HttpOnly; SameSite=Lax"
	}
	return []string{"accessToken=" + attrs, "refreshToken=" + attrs}
}

// call は、検査を通る値で受け口を呼ぶ。calls は、処理がすべて成功するときの処理の呼び出しで、want は、そのときの応答である。
type userOp struct {
	name  string
	call  func(ctx context.Context, h *userHandlers) (any, error)
	calls []string
	want  func(secure bool) wantResponse
}

// usedReauthentication は、メールアドレスを設定したあとに利用者の情報を読めなかったときの答えに付く Cookie を返す。
// 本人の確かめ直しの値は1回で使い終わるので、設定が済んでいれば、答えが誤りでも消す。
func usedReauthentication(op userOp, call string, secure bool) []string {
	if op.name != "SetEmail" || opName(call) != "GetUserInfo" {
		return nil
	}
	return []string{auth.DeleteCookie("reauthentication", "/api/users/me", secure)}
}

func infoWant(bool) wantResponse {
	return wantResponse{status: http.StatusOK, contentType: "application/json", body: fullInfoJSON}
}

func noContentWant(bool) wantResponse { return wantResponse{status: http.StatusNoContent} }

func userOps() []userOp {
	id := handlerUserID.String()
	return []userOp{
		{
			name: "GetUserInfo",
			call: func(ctx context.Context, h *userHandlers) (any, error) {
				return h.GetUserInfo(ctx, gen.GetUserInfoRequestObject{})
			},
			calls: []string{"GetUserInfo(" + id + ")"},
			want:  infoWant,
		},
		{
			name: "UpdateUserInfo",
			call: func(ctx context.Context, h *userHandlers) (any, error) {
				body := formBody(textField("username", "新しい名前"), textField("twoFactorAuthEnabled", "true"),
					fileField("profileImage", "a.PNG", "image/png", "PNG"), textField("adminMailOptIn", "false"))
				return h.UpdateUserInfo(ctx, gen.UpdateUserInfoRequestObject{Body: formReader(strings.NewReader(body))})
			},
			calls: []string{
				"UpdateUserInfo(" + id + `, username="新しい名前" twoFactor=true image="a.PNG" "image/png" "PNG" adminMailOptIn=false)`,
				"GetUserInfo(" + id + ")",
			},
			want: infoWant,
		},
		{
			name: "DeleteUser",
			call: func(ctx context.Context, h *userHandlers) (any, error) {
				return h.DeleteUser(ctx, gen.DeleteUserRequestObject{})
			},
			calls: []string{"DeleteUser(" + id + ")"},
			want: func(secure bool) wantResponse {
				return wantResponse{status: http.StatusNoContent, cookies: deleteSessionCookies(secure)}
			},
		},
		{
			name: "SendAccountEmailVerification",
			call: func(ctx context.Context, h *userHandlers) (any, error) {
				return h.SendAccountEmailVerification(ctx, gen.SendAccountEmailVerificationRequestObject{})
			},
			calls: []string{"SendAccountEmailVerification(" + id + ")"},
			want:  noContentWant,
		},
		{
			name: "SetEmail",
			call: func(ctx context.Context, h *userHandlers) (any, error) {
				return h.SetEmail(ctx, gen.SetEmailRequestObject{
					Params: gen.SetEmailParams{Reauthentication: ptr("reauth-1")},
					Body:   &gen.SetEmailJSONRequestBody{Email: "next@example.com"},
				})
			},
			calls: []string{
				"SetEmail(" + id + `, "reauth-1", "next@example.com")`,
				"GetUserInfo(" + id + ")",
			},
			want: func(secure bool) wantResponse {
				w := infoWant(secure)
				w.cookies = []string{auth.DeleteCookie("reauthentication", "/api/users/me", secure)}
				return w
			},
		},
		{
			name: "ChangePassword",
			call: func(ctx context.Context, h *userHandlers) (any, error) {
				body := gen.ChangePasswordJSONRequestBody{NowPassword: "Old-Passw0rd!", NewPassword: "New-Passw0rd!"}
				return h.ChangePassword(ctx, gen.ChangePasswordRequestObject{Body: &body})
			},
			calls: []string{"ChangePassword(" + id + `, "Old-Passw0rd!", "New-Passw0rd!")`},
			want:  noContentWant,
		},
		{
			name: "RemoveAuthProvider",
			call: func(ctx context.Context, h *userHandlers) (any, error) {
				return h.RemoveAuthProvider(ctx, gen.RemoveAuthProviderRequestObject{Provider: "GitHub"})
			},
			calls: []string{"RemoveAuthProvider(" + id + `, "GitHub")`},
			want:  noContentWant,
		},
	}
}

func opName(call string) string {
	name, _, _ := strings.Cut(call, "(")
	return name
}

// TestUserHandlers_SuccessResponses は、利用者の7つの受け口が、操作ごとの状態の番号と本文と Cookie で答える
// ことを確かめる。名前と画像と2段階認証の設定の変更と、メールアドレスの設定は、
// 変えたあとに利用者の情報を読んで答える。処理が *auth.Error を返せば authErrorResponse の形で答え、
// 続く処理を呼ばない。ほかの誤りは、生成したコードの誤りの処理に渡す。
func TestUserHandlers_SuccessResponses(t *testing.T) {
	ops := userOps()
	if len(ops) != 7 {
		t.Fatalf("操作の数 = %d, want 7", len(ops))
	}
	business := auth.ErrBusiness("業務の誤りの文言")
	for _, op := range ops {
		for _, secure := range []bool{false, true} {
			name := fmt.Sprintf("%s(secure=%v)", op.name, secure)
			f := &fakeUsers{info: fullInfo()}
			resp, err := op.call(loggedIn(), newUserHandlers(f, secure))
			checkResponse(t, name+" の成功", handled(t, resp, err), op.want(secure))
			checkUserCalls(t, name+" の成功", f, op.calls...)

			for i, call := range op.calls {
				f = &fakeUsers{info: fullInfo(), errs: map[string]error{opName(call): business}}
				resp, err = op.call(loggedIn(), newUserHandlers(f, secure))
				label := fmt.Sprintf("%s の %s の *auth.Error", name, opName(call))
				want := errorWant(t, business, secure)
				want.cookies = append(want.cookies, usedReauthentication(op, call, secure)...)
				checkResponse(t, label, handled(t, resp, err), want)
				checkUserCalls(t, label, f, op.calls[:i+1]...)

				f = &fakeUsers{info: fullInfo(), errs: map[string]error{opName(call): fmt.Errorf("包む: %w", errTestBoom)}}
				if _, err = op.call(loggedIn(), newUserHandlers(f, secure)); !errors.Is(err, errTestBoom) {
					t.Errorf("%s の %s のほかの誤り = %v, want %v を包んだ誤り", name, opName(call), err, errTestBoom)
				}
				checkUserCalls(t, name+" の "+opName(call)+" のほかの誤り", f, op.calls[:i+1]...)
			}
		}
	}
}

// TestUserHandlers_DeleteUserClearsCookies は、退会が、204 と、本文を書かずに、
// accessToken と refreshToken をこの順に消す2つの Set-Cookie で答えることを確かめる。
func TestUserHandlers_DeleteUserClearsCookies(t *testing.T) {
	for _, secure := range []bool{false, true} {
		f := &fakeUsers{}
		resp, err := newUserHandlers(f, secure).DeleteUser(loggedIn(), gen.DeleteUserRequestObject{})
		got := handled(t, resp, err)
		want := wantResponse{status: http.StatusNoContent, cookies: deleteSessionCookies(secure)}
		checkResponse(t, fmt.Sprintf("退会(secure=%v)", secure), got, want)
	}
}

// TestUserHandlers_UserGoneClearsCookies は、すでに居ない利用者の要求に、7つの受け口が、401 と
// 「不正なアクセスです。」の本文と、accessToken と refreshToken を消す2つの Set-Cookie で答えることを確かめる。変えたあとに利用者の情報を読む2つの操作は、読むときに居なくなった場合も同じに答える。
func TestUserHandlers_UserGoneClearsCookies(t *testing.T) {
	gone := auth.ErrCredentialsNotFound(users.MessageInvalidAccess)
	for _, op := range userOps() {
		for _, call := range op.calls {
			for _, secure := range []bool{false, true} {
				f := &fakeUsers{info: fullInfo(), errs: map[string]error{opName(call): gone}}
				resp, err := op.call(loggedIn(), newUserHandlers(f, secure))
				want := wantResponse{
					status:      http.StatusUnauthorized,
					cookies:     append(deleteSessionCookies(secure), usedReauthentication(op, call, secure)...),
					contentType: "application/json",
					body:        `{"message":"不正なアクセスです。","errors":{}}`,
				}
				checkResponse(t, fmt.Sprintf("%s の %s で居ない利用者(secure=%v)", op.name, opName(call), secure),
					handled(t, resp, err), want)
			}
		}
	}
}

// TestUserHandlers_NullAndEmptyFields は、値の無い項目を null で、連携と役割が無いときを空の並びで書くことを確かめる。
func TestUserHandlers_NullAndEmptyFields(t *testing.T) {
	for _, info := range []users.UserInfo{
		{ID: handlerUserID},
		{ID: handlerUserID, AuthProviders: []string{}, Roles: []string{}},
	} {
		f := &fakeUsers{info: info}
		resp, err := newUserHandlers(f, false).GetUserInfo(loggedIn(), gen.GetUserInfoRequestObject{})
		want := wantResponse{
			status:      http.StatusOK,
			contentType: "application/json",
			body: `{"id":"6f1c2a3b-4d5e-4f60-8a7b-9c0d1e2f3a4b","email":null,"username":null,"hasPassword":false,` +
				`"profileImage":null,"twoFactorAuthEnabled":false,"authProviders":[],"roles":[],"emailVerified":false,` +
				`"pendingEmail":null,"adminMailOptIn":false,"passkeys":[]}`,
		}
		checkResponse(t, fmt.Sprintf("値の無い項目(連携 %#v)", info.AuthProviders), handled(t, resp, err), want)
	}
}

// TestUserHandlers_OptionalValues は、本文の任意の項目が無い要求で、受け口が nil を処理に渡すことを確かめる。
func TestUserHandlers_OptionalValues(t *testing.T) {
	id := handlerUserID.String()
	f := &fakeUsers{info: fullInfo()}
	h := newUserHandlers(f, false)
	resp, err := h.UpdateUserInfo(loggedIn(), gen.UpdateUserInfoRequestObject{Body: formReader(strings.NewReader(formBody()))})
	checkResponse(t, "項目の無い変更", handled(t, resp, err), infoWant(false))
	checkUserCalls(t, "項目の無い変更", f,
		"UpdateUserInfo("+id+", username=nil twoFactor=nil image=nil adminMailOptIn=nil)", "GetUserInfo("+id+")")

	f = &fakeUsers{info: fullInfo()}
	h = newUserHandlers(f, false)
	body := gen.SetEmailJSONRequestBody{Email: "next@example.com"}
	if _, err := h.SetEmail(loggedIn(), gen.SetEmailRequestObject{Body: &body}); err != nil {
		t.Errorf("Cookie の無い設定 = %v", err)
	}
	checkUserCalls(t, "Cookie の無い設定", f, "SetEmail("+id+`, "", "next@example.com")`, "GetUserInfo("+id+")")
}

// TestUserHandlers_UpdateUserInfoBadForm は、名前と画像と2段階認証の設定の変更で本文を読めないときに、受け口が処理を
// 呼ばずに 400 と「入力エラーがあります。」で答えることを確かめる。
func TestUserHandlers_UpdateUserInfoBadForm(t *testing.T) {
	f := &fakeUsers{info: fullInfo()}
	body := formBody(textField("twoFactorAuthEnabled", "maybe"))
	resp, err := newUserHandlers(f, false).UpdateUserInfo(loggedIn(), gen.UpdateUserInfoRequestObject{Body: formReader(strings.NewReader(body))})
	checkResponse(t, "読めない本文", handled(t, resp, err), wantResponse{
		status: http.StatusBadRequest, contentType: "application/json",
		body: `{"message":"入力エラーがあります。","errors":{}}`,
	})
	checkUserCalls(t, "読めない本文", f)
}

// 受け口が新しいパスワードの形を先に検査すると、現在のパスワードを確かめる前に答えてしまう。
func TestUserHandlers_ChangePasswordLeavesValidationToService(t *testing.T) {
	refused := auth.ErrInvalidInput(map[string][]string{"nowPassword": {users.MessageNowPhraseWrong}})
	f := &fakeUsers{errs: map[string]error{"ChangePassword": refused}}
	h := newUserHandlers(f, false)
	change := gen.ChangePasswordJSONRequestBody{NowPassword: " ", NewPassword: "short"}
	resp, err := h.ChangePassword(loggedIn(), gen.ChangePasswordRequestObject{Body: &change})
	got := handled(t, resp, err)
	if got.status != http.StatusBadRequest {
		t.Errorf("状態の番号 = %d, want 400", got.status)
	}
	checkResponse(t, "パスワードの変更の誤り", got, errorWant(t, refused, false))
	checkUserCalls(t, "形の誤り", f, "ChangePassword("+handlerUserID.String()+`, " ", "short")`)
}

// ログインした利用者の ID が context に無いのは、認可の中間処理が組み立ての誤りで抜けたときだけなので、
// 生成したコードの誤りの処理が 500 にする。
func TestUserHandlers_MissingContext(t *testing.T) {
	for _, op := range userOps() {
		f := &fakeUsers{}
		_, err := op.call(context.Background(), newUserHandlers(f, false))
		if !errors.Is(err, errNoLoginUser) {
			t.Errorf("%s のログインした利用者の無い context の誤り = %v, want %v", op.name, err, errNoLoginUser)
		}
		checkUserCalls(t, op.name+" のログインした利用者の無い context", f)
	}
}

func checkUserCalls(t *testing.T, name string, f *fakeUsers, want ...string) {
	t.Helper()
	if len(f.calls) == 0 && len(want) == 0 {
		return
	}
	if !reflect.DeepEqual(f.calls, want) {
		t.Errorf("%s の処理の呼び出し = %q, want %q", name, f.calls, want)
	}
}

// TestUserResponses_AllOperationsWrite は、利用者の7つの操作の応答のインタフェースのどのメソッドで書いても、状態の番号と、
// 渡した順の2つの Set-Cookie と、Content-Type と、本文を書くことを確かめる。
func TestUserResponses_AllOperationsWrite(t *testing.T) {
	r := authJSON(http.StatusOK, map[string]string{"a": "<&>"}, "c1=1", "c2=2")
	want := wantResponse{
		status: http.StatusOK, cookies: []string{"c1=1", "c2=2"}, contentType: "application/json", body: `{"a":"\u003c\u0026\u003e"}`,
	}
	for name, visit := range map[string]func(http.ResponseWriter) error{
		"GetUserInfo":                  r.VisitGetUserInfoResponse,
		"UpdateUserInfo":               r.VisitUpdateUserInfoResponse,
		"DeleteUser":                   r.VisitDeleteUserResponse,
		"SendAccountEmailVerification": r.VisitSendAccountEmailVerificationResponse,
		"SetEmail":                     r.VisitSetEmailResponse,
		"ChangePassword":               r.VisitChangePasswordResponse,
		"RemoveAuthProvider":           r.VisitRemoveAuthProviderResponse,
	} {
		checkResponse(t, name, recordResponse(t, visit), want)
	}
}
