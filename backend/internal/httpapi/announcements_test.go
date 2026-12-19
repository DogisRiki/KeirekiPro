package httpapi

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/announcement"
	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
)

// adminUserID は、管理者の受け口のテストでログインしている利用者の ID である。
var adminUserID = uuid.MustParse("3c2b1a09-8f7e-4d6c-9b5a-4e3d2c1b0a9f")

// sampleAnnouncementID は、管理者の受け口のテストの送信の ID である。
var sampleAnnouncementID = uuid.MustParse("9e8d7c6b-5a49-4382-8170-6f5e4d3c2b1a")

// sampleTemplateID は、管理者の受け口のテストのテンプレートの ID である。
var sampleTemplateID = uuid.MustParse("5b4a3928-1706-4f5e-8d4c-3b2a19087f6e")

// testCSRF は、偽の送信の検査に通る Cookie とヘッダの値である。
const testCSRF = "4f1c2b7e-1d2a-4c3b-9e8f-0a1b2c3d4e5f"

// errorBody400 は、入力の誤りの本文のうち、欄の名前ごとの文の無い本文である。
const errorBody400 = `{"message":"入力エラーがあります。","errors":{}}`

// fakeAnnouncements は、管理者のメールとお知らせの処理の代わりである。呼ばれた操作と引数を calls に記録し、
// errs に操作の名前で決めた誤りを返す。受け取った入力は、最後に受け取ったものを残す。
type fakeAnnouncements struct {
	calls     []string
	errs      map[string]error
	catalog   announcement.Catalog
	users     []announcement.UserSummary
	list      announcement.AnnouncementPage
	detail    announcement.AnnouncementDetail
	preview   announcement.PreviewResult
	rendered  announcement.PreviewRendered
	recipient announcement.RecipientPage
	input     announcement.Input
	testMail  announcement.TestMailInput
	templates announcement.TemplatePage
	options   []announcement.TemplateOption
	template  announcement.Template
	tplInput  announcement.TemplateInput
	notices   announcement.NoticePage
	unread    int
	notice    announcement.Notice
	public    []announcement.Notice
}

func (f *fakeAnnouncements) record(op, format string, args ...any) error {
	f.calls = append(f.calls, op+"("+fmt.Sprintf(format, args...)+")")
	return f.errs[op]
}

func (f *fakeAnnouncements) Catalog() announcement.Catalog {
	_ = f.record("Catalog", "")
	return f.catalog
}

func (f *fakeAnnouncements) SearchUsers(_ context.Context, query string) ([]announcement.UserSummary, error) {
	return f.users, f.record("SearchUsers", "%s", query)
}

func (f *fakeAnnouncements) Create(_ context.Context, adminID uuid.UUID, in announcement.Input) (uuid.UUID, error) {
	f.input = in
	return sampleAnnouncementID, f.record("Create", "%s", adminID)
}

func (f *fakeAnnouncements) Cancel(_ context.Context, adminID, id uuid.UUID) error {
	return f.record("Cancel", "%s,%s", adminID, id)
}

func (f *fakeAnnouncements) WithdrawNotice(_ context.Context, adminID, id uuid.UUID) error {
	return f.record("WithdrawNotice", "%s,%s", adminID, id)
}

func (f *fakeAnnouncements) Preview(
	_ context.Context, in announcement.Input, recipientQuery string,
) (announcement.PreviewResult, error) {
	f.input = in
	return f.preview, f.record("Preview", "%s", recipientQuery)
}

func (f *fakeAnnouncements) PreviewRender(
	_ context.Context, in announcement.Input, userID uuid.UUID,
) (announcement.PreviewRendered, error) {
	f.input = in
	return f.rendered, f.record("PreviewRender", "%s", userID)
}

func (f *fakeAnnouncements) TestMail(_ context.Context, adminID uuid.UUID, in announcement.TestMailInput) error {
	f.testMail = in
	return f.record("TestMail", "%s", adminID)
}

func (f *fakeAnnouncements) ListAnnouncements(_ context.Context, page, size int) (announcement.AnnouncementPage, error) {
	return f.list, f.record("ListAnnouncements", "%d,%d", page, size)
}

func (f *fakeAnnouncements) GetAnnouncement(_ context.Context, id uuid.UUID) (announcement.AnnouncementDetail, error) {
	return f.detail, f.record("GetAnnouncement", "%s", id)
}

func (f *fakeAnnouncements) ListRecipients(
	_ context.Context, id uuid.UUID, page, size int,
) (announcement.RecipientPage, error) {
	return f.recipient, f.record("ListRecipients", "%s,%d,%d", id, page, size)
}

func (f *fakeAnnouncements) ListTemplates(_ context.Context, page, size int) (announcement.TemplatePage, error) {
	return f.templates, f.record("ListTemplates", "%d,%d", page, size)
}

func (f *fakeAnnouncements) TemplateOptions(_ context.Context) ([]announcement.TemplateOption, error) {
	return f.options, f.record("TemplateOptions", "")
}

func (f *fakeAnnouncements) CreateTemplate(
	_ context.Context, adminID uuid.UUID, in announcement.TemplateInput,
) (uuid.UUID, error) {
	f.tplInput = in
	return sampleTemplateID, f.record("CreateTemplate", "%s", adminID)
}

func (f *fakeAnnouncements) GetTemplate(_ context.Context, id uuid.UUID) (announcement.Template, error) {
	return f.template, f.record("GetTemplate", "%s", id)
}

func (f *fakeAnnouncements) UpdateTemplate(
	_ context.Context, adminID, id uuid.UUID, in announcement.TemplateInput,
) error {
	f.tplInput = in
	return f.record("UpdateTemplate", "%s,%s", adminID, id)
}

func (f *fakeAnnouncements) DeleteTemplate(_ context.Context, id uuid.UUID) error {
	return f.record("DeleteTemplate", "%s", id)
}

func (f *fakeAnnouncements) ListNotices(_ context.Context, userID uuid.UUID, page, size int) (announcement.NoticePage, error) {
	return f.notices, f.record("ListNotices", "%s,%d,%d", userID, page, size)
}

func (f *fakeAnnouncements) UnreadNoticeCount(_ context.Context, userID uuid.UUID) (int, error) {
	return f.unread, f.record("UnreadNoticeCount", "%s", userID)
}

func (f *fakeAnnouncements) GetNotice(_ context.Context, userID, id uuid.UUID) (announcement.Notice, error) {
	return f.notice, f.record("GetNotice", "%s,%s", userID, id)
}

func (f *fakeAnnouncements) MarkNoticeRead(_ context.Context, userID, id uuid.UUID) error {
	return f.record("MarkNoticeRead", "%s,%s", userID, id)
}

func (f *fakeAnnouncements) PublicNotices(_ context.Context) ([]announcement.Notice, error) {
	return f.public, f.record("PublicNotices", "")
}

// adminServer は、役割 roles を持つ adminUserID がログインした状態で、ログインを求める段と管理者の処理 svc をつないだ
// HTTP の受け口を作る。
func adminServer(svc AnnouncementService, roles ...string) http.Handler {
	return New(Options{
		Logger: slog.New(slog.DiscardHandler),
		Identify: func(next http.Handler) http.Handler {
			return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				next.ServeHTTP(w, r.WithContext(authctx.With(r.Context(), adminUserID, roles)))
			})
		},
		Auth:                 auth.RequireLogin(),
		AnnouncementHandlers: svc,
	})
}

// sendAdmin は、偽の送信の検査に通る Cookie とヘッダを付けて、要求を1つ送る。
func sendAdmin(handler http.Handler, method, target, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Cookie", "XSRF-TOKEN="+testCSRF)
	req.Header.Set("X-XSRF-TOKEN", testCSRF)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	return rec
}

// assertAdminBody は、応答の状態の番号と本文を確かめる。
func assertAdminBody(t *testing.T, rec *httptest.ResponseRecorder, status int, body string) {
	t.Helper()
	if rec.Code != status || rec.Body.String() != body {
		t.Errorf("応答 = %d %s, want %d %s", rec.Code, rec.Body.String(), status, body)
	}
}

// mailOnlyInput は、全員にメールだけを送る送信の入力の本文である。
const mailOnlyInput = `{"channel":"mail","purpose":"service_end","audience":{"type":"all"},` +
	`"mail":{"subject":"件名","body":"本文","important":true}}`

// adminOperation は、このタスクで足した管理者の経路への要求と、管理者が送ったときの状態の番号と処理の呼び出しである。
type adminOperation struct {
	method, target, body string
	status               int
	calls                []string
}

// adminOperations は、管理者の11の操作を、管理者が送ったときの状態の番号と処理の呼び出しとともに返す。
func adminOperations() []adminOperation {
	admin, id := adminUserID.String(), sampleAnnouncementID.String()
	base := "/api/admin/announcements"
	return []adminOperation{
		{http.MethodGet, "/api/admin/announcement-catalog", "", http.StatusOK, []string{"Catalog()"}},
		{http.MethodGet, "/api/admin/users?query=taro", "", http.StatusOK, []string{"SearchUsers(taro)"}},
		{http.MethodGet, base, "", http.StatusOK, []string{"ListAnnouncements(0,20)"}},
		{
			http.MethodPost, base, mailOnlyInput, http.StatusCreated,
			[]string{"Create(" + admin + ")", "GetAnnouncement(" + id + ")"},
		},
		{http.MethodPost, base + "/preview", mailOnlyInput, http.StatusOK, []string{"Preview()"}},
		{
			http.MethodPost, base + "/preview/render",
			`{"channel":"mail","purpose":"service_end","audience":{"type":"all"},"userId":"` + id + `"}`,
			http.StatusOK,
			[]string{"PreviewRender(" + id + ")"},
		},
		{
			http.MethodPost, base + "/test-mail",
			`{"purpose":"service_end","mail":{"subject":"件名","body":"本文","important":false}}`,
			http.StatusNoContent,
			[]string{"TestMail(" + admin + ")"},
		},
		{http.MethodGet, base + "/" + id, "", http.StatusOK, []string{"GetAnnouncement(" + id + ")"}},
		{
			http.MethodPost, base + "/" + id + "/cancel", "", http.StatusOK,
			[]string{"Cancel(" + admin + "," + id + ")", "GetAnnouncement(" + id + ")"},
		},
		{
			http.MethodPost, base + "/" + id + "/withdraw-notice", "", http.StatusOK,
			[]string{"WithdrawNotice(" + admin + "," + id + ")", "GetAnnouncement(" + id + ")"},
		},
		{http.MethodGet, base + "/" + id + "/recipients", "", http.StatusOK, []string{"ListRecipients(" + id + ",0,20)"}},
	}
}

// operationName は、操作が最初に呼ぶ処理の名前を返す。
func operationName(op adminOperation) string {
	return strings.SplitN(op.calls[0], "(", 2)[0]
}

// 要件1.3: 役割 ADMIN の無い利用者の、このタスクで足した各経路は 403 で、偽の Service が呼ばれないことを確かめる。
// 役割 ADMIN の利用者の要求は、同じ経路で処理に届く。
func TestAnnouncements_NonAdminForbidden(t *testing.T) {
	for _, op := range adminOperations() {
		t.Run(op.method+" "+op.target, func(t *testing.T) {
			svc := &fakeAnnouncements{}
			rec := sendAdmin(adminServer(svc, "USER"), op.method, op.target, op.body)
			assertAdminBody(t, rec, http.StatusForbidden, `{"message":"アクセス権限がありません。"}`)
			if len(svc.calls) != 0 {
				t.Errorf("処理の呼び出し = %q, want 呼び出し無し", svc.calls)
			}

			svc = &fakeAnnouncements{}
			rec = sendAdmin(adminServer(svc, "USER", "ADMIN"), op.method, op.target, op.body)
			if rec.Code != op.status || !slices.Equal(svc.calls, op.calls) {
				t.Errorf("管理者の応答 = %d 呼び出し %q, want %d %q", rec.Code, svc.calls, op.status, op.calls)
			}
		})
	}
}

// 要件11.7: 送った記録を消す経路が無く、DELETE と書き換えの要求は 405 で、Service が呼ばれないことを確かめる。
func TestAnnouncements_NoDeleteRoute(t *testing.T) {
	target := "/api/admin/announcements/" + sampleAnnouncementID.String()
	for _, tc := range []struct{ method, target string }{
		{http.MethodDelete, target},
		{http.MethodDelete, "/api/admin/announcements"},
		{http.MethodPut, target},
		{http.MethodPatch, target},
	} {
		svc := &fakeAnnouncements{}
		rec := sendAdmin(adminServer(svc, "ADMIN"), tc.method, tc.target, "")
		if rec.Code != http.StatusMethodNotAllowed || len(svc.calls) != 0 {
			t.Errorf("%s %s = %d 呼び出し %q, want 405 と呼び出し無し", tc.method, tc.target, rec.Code, svc.calls)
		}
	}
}

// 要件2.5: 入力の誤りを欄の名前ごとの文で 400 にすることを、Service が返した誤りと、受け口が読む前に断る誤りで確かめる。
func TestAnnouncements_InputErrors(t *testing.T) {
	fieldErr := &announcement.Error{
		Status: http.StatusBadRequest, Message: "入力エラーがあります。",
		Errors: map[string][]string{"mail.subject": {"件名を入力してください。"}, "scheduledAt": {"未来の日時を指定してください。"}},
	}
	fieldBody := `{"message":"入力エラーがあります。","errors":{"mail.subject":["件名を入力してください。"],` +
		`"scheduledAt":["未来の日時を指定してください。"]}}`
	for _, op := range adminOperations() {
		name := operationName(op)
		if name == "Catalog" {
			// 一覧は誤りを返さない
			continue
		}
		t.Run("Service の誤り "+name, func(t *testing.T) {
			svc := &fakeAnnouncements{errs: map[string]error{name: fieldErr}}
			rec := sendAdmin(adminServer(svc, "ADMIN"), op.method, op.target, op.body)
			assertAdminBody(t, rec, http.StatusBadRequest, fieldBody)
		})
	}

	t.Run("欄の名前ごとの文が無い誤りは空の errors で書く", func(t *testing.T) {
		svc := &fakeAnnouncements{errs: map[string]error{"SearchUsers": &announcement.Error{Status: 400, Message: "m"}}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, "/api/admin/users", "")
		assertAdminBody(t, rec, http.StatusBadRequest, `{"message":"m","errors":{}}`)
		if !slices.Equal(svc.calls, []string{"SearchUsers()"}) {
			t.Errorf("呼び出し = %q, want 空の文字で探す", svc.calls)
		}
	})

	id := sampleAnnouncementID.String()
	for _, tc := range []struct {
		method, target, body string
	}{
		{http.MethodGet, "/api/admin/announcements?page=-1", ""},
		{http.MethodGet, "/api/admin/announcements?size=0", ""},
		{http.MethodGet, "/api/admin/announcements?size=101", ""},
		{http.MethodGet, "/api/admin/announcements?page=2147483648", ""},
		{http.MethodGet, "/api/admin/announcements?page=x", ""},
		{http.MethodGet, "/api/admin/announcements/" + id + "/recipients?page=-1", ""},
		{http.MethodGet, "/api/admin/announcements/" + id + "/recipients?size=0", ""},
		{http.MethodGet, "/api/admin/announcements/" + id + "/recipients?size=101", ""},
		{http.MethodGet, "/api/admin/announcements/" + id + "/recipients?page=2147483648", ""},
		{http.MethodGet, "/api/admin/announcements/not-uuid", ""},
		{http.MethodPost, "/api/admin/announcements", `{"channel":`},
		{http.MethodPost, "/api/admin/announcements/test-mail", `[]`},
	} {
		t.Run("読む前に断る "+tc.method+" "+tc.target, func(t *testing.T) {
			svc := &fakeAnnouncements{}
			rec := sendAdmin(adminServer(svc, "ADMIN"), tc.method, tc.target, tc.body)
			assertAdminBody(t, rec, http.StatusBadRequest, errorBody400)
			if len(svc.calls) != 0 {
				t.Errorf("処理の呼び出し = %q, want 呼び出し無し", svc.calls)
			}
		})
	}

	t.Run("page と size の範囲の端は受け付ける", func(t *testing.T) {
		svc := &fakeAnnouncements{}
		h := adminServer(svc, "ADMIN")
		sendAdmin(h, http.MethodGet, "/api/admin/announcements?page=0&size=1", "")
		sendAdmin(h, http.MethodGet, "/api/admin/announcements/"+id+"/recipients?page=3&size=100", "")
		sendAdmin(h, http.MethodGet, "/api/admin/announcements?page=2147483647&size=100", "")
		want := []string{"ListAnnouncements(0,1)", "ListRecipients(" + id + ",3,100)", "ListAnnouncements(2147483647,100)"}
		if !slices.Equal(svc.calls, want) {
			t.Errorf("呼び出し = %q, want %q", svc.calls, want)
		}
	})
}

// 要件6.5: テストのメールの要求の知らない欄を読み捨て、Service にログインしている利用者の ID だけを渡すことを確かめる。
func TestAnnouncements_TestMailIgnoresUnknownFields(t *testing.T) {
	svc := &fakeAnnouncements{}
	body := `{"purpose":"service_end","mail":{"subject":"件名","body":"本文","important":true},` +
		`"to":"other@example.com","userId":"` + sampleAnnouncementID.String() + `","adminId":"` + uuid.NewString() + `"}`
	rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements/test-mail", body)
	if rec.Code != http.StatusNoContent || rec.Body.Len() != 0 {
		t.Errorf("応答 = %d %s, want 204 と空の本文", rec.Code, rec.Body.String())
	}
	if want := []string{"TestMail(" + adminUserID.String() + ")"}; !slices.Equal(svc.calls, want) {
		t.Errorf("呼び出し = %q, want %q", svc.calls, want)
	}
	want := announcement.TestMailInput{
		Purpose: "service_end", Mail: announcement.MailInput{Subject: "件名", Body: "本文", Important: true},
	}
	if svc.testMail != want {
		t.Errorf("テストのメールの入力 = %+v, want %+v", svc.testMail, want)
	}
}

// 要件7.4 と要件10.6: 取り消しと取り下げの、状態が合わない誤りを 409 に、見つからない誤りを 404 にすることを確かめる。
// 誤りのときは、送信の中身を読まない。
func TestAnnouncements_CancelWithdrawErrors(t *testing.T) {
	id := sampleAnnouncementID.String()
	for _, op := range []struct{ name, target string }{
		{"Cancel", "/api/admin/announcements/" + id + "/cancel"},
		{"WithdrawNotice", "/api/admin/announcements/" + id + "/withdraw-notice"},
	} {
		for _, tc := range []struct {
			err    *announcement.Error
			status int
			body   string
		}{
			{
				&announcement.Error{Status: 409, Message: "この配信は既に開始されているため、キャンセルできません。", Errors: map[string][]string{}},
				http.StatusConflict, `{"message":"この配信は既に開始されているため、キャンセルできません。","errors":{}}`,
			},
			{
				&announcement.Error{Status: 404, Message: "配信が見つかりません。", Errors: map[string][]string{}},
				http.StatusNotFound, `{"message":"配信が見つかりません。","errors":{}}`,
			},
		} {
			t.Run(fmt.Sprintf("%s %d", op.name, tc.status), func(t *testing.T) {
				svc := &fakeAnnouncements{errs: map[string]error{op.name: tc.err}}
				rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, op.target, "")
				assertAdminBody(t, rec, tc.status, tc.body)
				if want := []string{op.name + "(" + adminUserID.String() + "," + id + ")"}; !slices.Equal(svc.calls, want) {
					t.Errorf("呼び出し = %q, want %q", svc.calls, want)
				}
			})
		}
	}

	t.Run("中身を読めない送信は 404", func(t *testing.T) {
		svc := &fakeAnnouncements{errs: map[string]error{
			"GetAnnouncement": &announcement.Error{Status: 404, Message: "配信が見つかりません。"},
		}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, "/api/admin/announcements/"+id, "")
		assertAdminBody(t, rec, http.StatusNotFound, `{"message":"配信が見つかりません。","errors":{}}`)
	})
}

// 要件7.2: scheduledAt を日本の時刻に直して Service に渡し、答えの scheduledAt に +09:00 を付けることを確かめる。
func TestAnnouncements_ScheduledAtJapanTime(t *testing.T) {
	svc := &fakeAnnouncements{detail: announcement.AnnouncementDetail{
		ScheduledAt: time.Date(2027, 3, 31, 1, 0, 0, 0, time.UTC),
		CreatedAt:   time.Date(2027, 3, 30, 15, 30, 0, 0, time.UTC),
	}}
	body := strings.Replace(mailOnlyInput, `"channel"`, `"scheduledAt":"2027-03-31T01:00:00Z","channel"`, 1)
	rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements", body)

	if rec.Code != http.StatusCreated {
		t.Fatalf("応答 = %d %s, want 201", rec.Code, rec.Body.String())
	}
	got := svc.input.ScheduledAt
	if got == nil || got.Format(time.RFC3339) != "2027-03-31T10:00:00+09:00" || got.Location() != japanTime {
		t.Errorf("Service に渡した予約の日時 = %v, want 日本時間の 2027-03-31T10:00:00+09:00", got)
	}
	for _, want := range []string{`"scheduledAt":"2027-03-31T10:00:00+09:00"`, `"createdAt":"2027-03-31T00:30:00+09:00"`} {
		if !strings.Contains(rec.Body.String(), want) {
			t.Errorf("答え = %s, want %s を含む", rec.Body.String(), want)
		}
	}

	svc.input = announcement.Input{}
	sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements", mailOnlyInput)
	if svc.input.ScheduledAt != nil {
		t.Errorf("予約の日時の無い要求の予約の日時 = %v, want nil", svc.input.ScheduledAt)
	}
}

// 要件12.1〜12.3: テストのための用途と差し込みの項目と条件を足した Catalog の答えに、それらの名前と説明と選択肢が出て、
// Value と Match を返さないことを確かめる。
func TestAnnouncements_CatalogWithTestEntries(t *testing.T) {
	c := announcement.DefaultCatalog()
	c.Purposes = append(c.Purposes, announcement.Purpose{Code: "test_purpose", Label: "テストの用途"})
	c.Placeholders = append(c.Placeholders, announcement.Placeholder{
		Key: "メールアドレス", Label: "メールアドレス", Description: "宛先のメールアドレスを入れます。",
		Value: func(r announcement.Recipient) string { return r.Email }, Fallback: "無し",
	})
	c.Filters = append(c.Filters, announcement.Filter{
		Key: "test_opt_in", Label: "受信の設定", ValueType: announcement.FilterValueChoice,
		Choices: []announcement.Choice{{Value: "on", Label: "受け取る"}, {Value: "off", Label: "止めている"}},
	}, announcement.Filter{Key: "test_since", Label: "登録した日", ValueType: announcement.FilterValueDate})

	rec := sendAdmin(adminServer(&fakeAnnouncements{catalog: c}, "ADMIN"), http.MethodGet, "/api/admin/announcement-catalog", "")

	want := `{"purposes":[{"code":"service_end","label":"サービス終了のお知らせ"},{"code":"test_purpose","label":"テストの用途"}],` +
		`"placeholders":[{"key":"ユーザー名","label":"ユーザー名",` +
		`"description":"宛先の利用者の名前を入れます。名前が無い利用者には「ご利用者」を入れます。","fallback":"ご利用者"},` +
		`{"key":"メールアドレス","label":"メールアドレス","description":"宛先のメールアドレスを入れます。","fallback":"無し"}],` +
		`"filters":[` + defaultFiltersJSON(t, announcement.DefaultCatalog()) +
		`,{"key":"test_opt_in","label":"受信の設定","valueType":"choice",` +
		`"choices":[{"value":"on","label":"受け取る"},{"value":"off","label":"止めている"}]},` +
		`{"key":"test_since","label":"登録した日","valueType":"date","choices":[]}]}`
	// 本文をそのまま比べるので、値を作る関数と利用者を絞る関数の欄が無いことも確かめられる
	assertAdminBody(t, rec, http.StatusOK, want)
}

// defaultFiltersJSON は、既定の一覧の条件を、答えの本文の filters の中身の形で書く。
func defaultFiltersJSON(t *testing.T, c announcement.Catalog) string {
	t.Helper()
	parts := make([]string, len(c.Filters))
	for i, f := range c.Filters {
		parts[i] = string(marshalJSON(newCatalogBody(announcement.Catalog{Filters: []announcement.Filter{f}}).Filters[0]))
	}
	return strings.Join(parts, ",")
}

// 送信の入力のすべての欄を Service の入力に写し、送る前の人数には宛先の見本を絞る文字を、届く形には宛先の ID を渡すことを
// 確かめる。
func TestAnnouncements_InputMapping(t *testing.T) {
	userA, userB := uuid.New(), uuid.New()
	body := `{"channel":"both","purpose":"service_end",` +
		`"audience":{"type":"filter","userIds":["` + userA.String() + `","` + userB.String() + `"],` +
		`"filterKey":"resume_count","filterValue":"none"},` +
		`"mail":{"subject":"件名","body":"本文","important":true},` +
		`"notice":{"title":"題名","body":"お知らせ","displayUntil":"2027-04-30"},` +
		`"notifyUndeliverable":true,"scheduledAt":"2027-03-31T10:00:00+09:00"`
	scheduled := time.Date(2027, 3, 31, 10, 0, 0, 0, japanTime)
	want := announcement.Input{
		Channel: announcement.ChannelBoth, Purpose: "service_end",
		Audience: announcement.AudienceInput{
			Type: announcement.AudienceFilter, UserIDs: []uuid.UUID{userA, userB}, FilterKey: "resume_count", FilterValue: "none",
		},
		Mail:                &announcement.MailInput{Subject: "件名", Body: "本文", Important: true},
		Notice:              &announcement.NoticeInput{Title: "題名", Body: "お知らせ", DisplayUntil: time.Date(2027, 4, 30, 0, 0, 0, 0, time.UTC)},
		NotifyUndeliverable: true,
		ScheduledAt:         &scheduled,
	}
	for _, tc := range []struct {
		target, extra string
		call          string
	}{
		{"/api/admin/announcements", "", "Create(" + adminUserID.String() + ")"},
		{"/api/admin/announcements/preview", `,"recipientQuery":"Taro"`, "Preview(Taro)"},
		{"/api/admin/announcements/preview/render", `,"userId":"` + userA.String() + `"`, "PreviewRender(" + userA.String() + ")"},
	} {
		t.Run(tc.target, func(t *testing.T) {
			svc := &fakeAnnouncements{}
			sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, tc.target, body+tc.extra+"}")
			if len(svc.calls) == 0 || svc.calls[0] != tc.call {
				t.Errorf("呼び出し = %q, want %s から", svc.calls, tc.call)
			}
			if !reflect.DeepEqual(svc.input, want) {
				t.Errorf("入力 = %+v, want %+v", svc.input, want)
			}
		})
	}

	t.Run("省いた欄は空の値", func(t *testing.T) {
		svc := &fakeAnnouncements{}
		sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements/preview",
			`{"channel":"notice","purpose":"p","audience":{"type":"all"},"notice":{"title":"t","body":"b"}}`)
		want := announcement.Input{
			Channel: announcement.ChannelNotice, Purpose: "p", Audience: announcement.AudienceInput{Type: announcement.AudienceAll},
			Notice: &announcement.NoticeInput{Title: "t", Body: "b"},
		}
		if !reflect.DeepEqual(svc.input, want) || !slices.Equal(svc.calls, []string{"Preview()"}) {
			t.Errorf("入力 = %+v 呼び出し %q, want %+v と Preview()", svc.input, svc.calls, want)
		}
	})
}

// 一覧、中身、宛先、人数、届く形、利用者を探した結果の答えの本文を、値のある場合と無い場合で確かめる。
func TestAnnouncements_ResponseBodies(t *testing.T) {
	id := sampleAnnouncementID.String()
	userID := uuid.MustParse("11111111-2222-4333-8444-555555555555")
	at := func(h int) time.Time { return time.Date(2027, 3, 31, h, 0, 0, 0, time.UTC) }
	ptr := func(tm time.Time) *time.Time { return &tm }
	admin := announcement.AdminRef{Username: "管理者", Withdrawn: false}
	gone := announcement.AdminRef{Username: "", Withdrawn: true}

	t.Run("送った記録の一覧", func(t *testing.T) {
		svc := &fakeAnnouncements{list: announcement.AnnouncementPage{Total: 12, Items: []announcement.AnnouncementSummary{
			{
				ID: sampleAnnouncementID, Status: announcement.StatusSending, ScheduledAt: at(1), StartedAt: ptr(at(2)),
				Title: "件名", Channel: announcement.ChannelMail, Purpose: announcement.Purpose{Code: "c", Label: "l"},
				CreatedBy: admin, Progress: &announcement.Progress{Done: 3, Remaining: 4},
			},
			{
				ID: sampleAnnouncementID, Status: announcement.StatusScheduled, ScheduledAt: at(5),
				Title: "題名", Channel: announcement.ChannelNotice, CreatedBy: gone,
			},
		}}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, "/api/admin/announcements?page=1&size=2", "")
		assertAdminBody(t, rec, http.StatusOK, `{"items":[`+
			`{"id":"`+id+`","status":"sending","scheduledAt":"2027-03-31T10:00:00+09:00","startedAt":"2027-03-31T11:00:00+09:00",`+
			`"title":"件名","channel":"mail","purpose":{"code":"c","label":"l"},"createdBy":{"username":"管理者","withdrawn":false},`+
			`"progress":{"done":3,"remaining":4}},`+
			`{"id":"`+id+`","status":"scheduled","scheduledAt":"2027-03-31T14:00:00+09:00","startedAt":null,`+
			`"title":"題名","channel":"notice","purpose":{"code":"","label":""},"createdBy":{"username":"","withdrawn":true},`+
			`"progress":null}],"total":12}`)
		if !slices.Equal(svc.calls, []string{"ListAnnouncements(1,2)"}) {
			t.Errorf("呼び出し = %q", svc.calls)
		}
	})

	t.Run("値のそろった送信の中身", func(t *testing.T) {
		svc := &fakeAnnouncements{detail: announcement.AnnouncementDetail{
			ID: sampleAnnouncementID, Status: announcement.StatusSent, Channel: announcement.ChannelBoth,
			Purpose: announcement.Purpose{Code: "c", Label: "l"},
			Audience: announcement.AudienceDetail{
				Type: announcement.AudienceSelected, FilterKey: "k", FilterLabel: "kl", FilterValue: "v", FilterValueLabel: "vl",
				SelectedUsers:          []announcement.SelectedUser{{ID: userID, Username: "太郎", Email: "taro@example.com"}},
				WithdrawnSelectedCount: 2,
			},
			Mail:                &announcement.MailInput{Subject: "件名", Body: "本文", Important: true},
			Notice:              &announcement.NoticeInput{Title: "題名", Body: "お知らせ", DisplayUntil: time.Date(2027, 4, 30, 0, 0, 0, 0, time.UTC)},
			NotifyUndeliverable: true, ScheduledAt: at(1), CreatedAt: at(0), CreatedBy: admin,
			StartedAt: ptr(at(2)), FinishedAt: ptr(at(3)), CancelledAt: ptr(at(4)), CancelledBy: &gone,
			NoticeWithdrawnAt: ptr(at(5)), NoticeWithdrawnBy: &admin, NoticeSkippedExpired: true,
			MailCounts: announcement.MailCounts{Delivered: 1, Failed: 2, Pending: 3, Unknown: 4, NotSent: 5},
			Progress:   announcement.Progress{Done: 6, Remaining: 7}, ReadCount: 8,
		}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, "/api/admin/announcements/"+id, "")
		assertAdminBody(t, rec, http.StatusOK, `{"id":"`+id+`","status":"sent","channel":"both",`+
			`"purpose":{"code":"c","label":"l"},`+
			`"audience":{"type":"selected","filterKey":"k","filterLabel":"kl","filterValue":"v","filterValueLabel":"vl",`+
			`"selectedUsers":[{"id":"`+userID.String()+`","username":"太郎","email":"taro@example.com"}],"withdrawnSelectedCount":2},`+
			`"mail":{"subject":"件名","body":"本文","important":true},`+
			`"notice":{"title":"題名","body":"お知らせ","displayUntil":"2027-04-30"},`+
			`"notifyUndeliverable":true,"scheduledAt":"2027-03-31T10:00:00+09:00","createdAt":"2027-03-31T09:00:00+09:00",`+
			`"createdBy":{"username":"管理者","withdrawn":false},`+
			`"startedAt":"2027-03-31T11:00:00+09:00","finishedAt":"2027-03-31T12:00:00+09:00",`+
			`"cancelledAt":"2027-03-31T13:00:00+09:00","cancelledBy":{"username":"","withdrawn":true},`+
			`"noticeWithdrawnAt":"2027-03-31T14:00:00+09:00","noticeWithdrawnBy":{"username":"管理者","withdrawn":false},`+
			`"noticeSkippedExpired":true,"mailCounts":{"delivered":1,"failed":2,"pending":3,"unknown":4,"notSent":5},`+
			`"progress":{"done":6,"remaining":7},"readCount":8}`)
	})

	t.Run("値の無い送信の中身は null と空の並び", func(t *testing.T) {
		svc := &fakeAnnouncements{detail: announcement.AnnouncementDetail{
			ID: sampleAnnouncementID, Status: announcement.StatusScheduled, Channel: announcement.ChannelMail,
			Audience: announcement.AudienceDetail{Type: announcement.AudienceAll}, ScheduledAt: at(1), CreatedAt: at(0),
		}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, "/api/admin/announcements/"+id, "")
		assertAdminBody(t, rec, http.StatusOK, `{"id":"`+id+`","status":"scheduled","channel":"mail",`+
			`"purpose":{"code":"","label":""},`+
			`"audience":{"type":"all","filterKey":"","filterLabel":"","filterValue":"","filterValueLabel":"",`+
			`"selectedUsers":[],"withdrawnSelectedCount":0},"mail":null,"notice":null,`+
			`"notifyUndeliverable":false,"scheduledAt":"2027-03-31T10:00:00+09:00","createdAt":"2027-03-31T09:00:00+09:00",`+
			`"createdBy":{"username":"","withdrawn":false},"startedAt":null,"finishedAt":null,"cancelledAt":null,"cancelledBy":null,`+
			`"noticeWithdrawnAt":null,"noticeWithdrawnBy":null,"noticeSkippedExpired":false,`+
			`"mailCounts":{"delivered":0,"failed":0,"pending":0,"unknown":0,"notSent":0},"progress":{"done":0,"remaining":0},"readCount":0}`)
	})

	t.Run("宛先の一覧", func(t *testing.T) {
		svc := &fakeAnnouncements{recipient: announcement.RecipientPage{Total: 30, Items: []announcement.RecipientResult{
			{Username: "太郎", Email: "taro@example.com", MailStatus: announcement.MailDelivered},
			{Withdrawn: true, MailStatus: announcement.MailNotSent, NotSentReason: announcement.ReasonWithdrawn},
			{Username: "花子", Email: "hanako@example.com"},
		}}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, "/api/admin/announcements/"+id+"/recipients", "")
		assertAdminBody(t, rec, http.StatusOK, `{"items":[`+
			`{"username":"太郎","email":"taro@example.com","withdrawn":false,"mailStatus":"delivered","notSentReason":null},`+
			`{"username":null,"email":null,"withdrawn":true,"mailStatus":"not_sent","notSentReason":"withdrawn"},`+
			`{"username":"花子","email":"hanako@example.com","withdrawn":false,"mailStatus":null,"notSentReason":null}],"total":30}`)
	})

	t.Run("送る前の人数", func(t *testing.T) {
		svc := &fakeAnnouncements{preview: announcement.PreviewResult{
			Total: 5, MailSend: 2, MailUndeliverable: 1, MailOptedOut: 2, MayChange: true,
			Recipients: []announcement.Recipient{{UserID: userID, Username: "太郎", Email: "taro@example.com"}},
		}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements/preview", mailOnlyInput)
		assertAdminBody(t, rec, http.StatusOK, `{"total":5,"mailSend":2,"mailUndeliverable":1,"mailOptedOut":2,"mayChange":true,`+
			`"recipients":[{"userId":"`+userID.String()+`","username":"太郎","email":"taro@example.com"}]}`)

		svc = &fakeAnnouncements{}
		rec = sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements/preview", mailOnlyInput)
		assertAdminBody(t, rec, http.StatusOK,
			`{"total":0,"mailSend":0,"mailUndeliverable":0,"mailOptedOut":0,"mayChange":false,"recipients":[]}`)
	})

	t.Run("届く形", func(t *testing.T) {
		body := `{"channel":"mail","purpose":"p","audience":{"type":"all"},"userId":"` + userID.String() + `"}`
		for _, tc := range []struct {
			rendered announcement.PreviewRendered
			want     string
		}{
			{
				announcement.PreviewRendered{
					Mail:   &announcement.RenderedMail{Subject: "件名", Body: "本文"},
					Notice: &announcement.RenderedNotice{Title: "題名", Body: "お知らせ"},
				},
				`{"mail":{"subject":"件名","body":"本文"},"notice":{"title":"題名","body":"お知らせ"}}`,
			},
			{announcement.PreviewRendered{}, `{}`},
		} {
			svc := &fakeAnnouncements{rendered: tc.rendered}
			rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements/preview/render", body)
			assertAdminBody(t, rec, http.StatusOK, tc.want)
		}
	})

	t.Run("利用者を探した結果", func(t *testing.T) {
		svc := &fakeAnnouncements{users: []announcement.UserSummary{
			{ID: userID, Username: "太郎", Email: "taro@example.com", CreatedAt: at(0)},
		}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, "/api/admin/users?query=%E5%A4%AA", "")
		assertAdminBody(t, rec, http.StatusOK, `{"items":[{"id":"`+userID.String()+
			`","username":"太郎","email":"taro@example.com","createdAt":"2027-03-31T09:00:00+09:00"}]}`)
		if !slices.Equal(svc.calls, []string{"SearchUsers(太)"}) {
			t.Errorf("呼び出し = %q", svc.calls)
		}

		rec = sendAdmin(adminServer(&fakeAnnouncements{}, "ADMIN"), http.MethodGet, "/api/admin/users?query=x", "")
		assertAdminBody(t, rec, http.StatusOK, `{"items":[]}`)
	})
}

// Service が想定外の誤りを返したときは、どの操作も 500 と想定外の誤りの本文で答え、作ったあとの中身を読まないことを確かめる。
func TestAnnouncements_UnexpectedErrors(t *testing.T) {
	for _, op := range adminOperations() {
		name := operationName(op)
		if name == "Catalog" {
			continue
		}
		t.Run(name, func(t *testing.T) {
			svc := &fakeAnnouncements{errs: map[string]error{name: errors.New("つながらない")}}
			rec := sendAdmin(adminServer(svc, "ADMIN"), op.method, op.target, op.body)
			assertAdminBody(t, rec, http.StatusInternalServerError, `{"message":"予期せぬエラーが発生しました。","errors":{}}`)
			if len(svc.calls) != 1 {
				t.Errorf("呼び出し = %q, want 1つ", svc.calls)
			}
		})
	}

	t.Run("作ったあとに中身を読めない", func(t *testing.T) {
		svc := &fakeAnnouncements{errs: map[string]error{"GetAnnouncement": errors.New("つながらない")}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodPost, "/api/admin/announcements", mailOnlyInput)
		if rec.Code != http.StatusInternalServerError {
			t.Errorf("応答 = %d, want 500", rec.Code)
		}
	})
}

// ログインした利用者の ID が context に無いときは、作成、テストのメール、取り消し、取り下げが、処理を呼ばずに
// errNoLoginUser を返すことを確かめる。
func TestAnnouncements_NoLoginUser(t *testing.T) {
	svc := &fakeAnnouncements{}
	h := newAnnouncementHandlers(svc)
	ctx := context.Background()
	mail := gen.AnnouncementMailInput{Subject: "s", Body: "b"}
	calls := map[string]func() error{
		"Create": func() error {
			_, err := h.CreateAnnouncement(ctx, gen.CreateAnnouncementRequestObject{Body: &gen.AnnouncementInput{}})
			return err
		},
		"TestMail": func() error {
			_, err := h.SendAnnouncementTestMail(ctx, gen.SendAnnouncementTestMailRequestObject{
				Body: &gen.AnnouncementTestMailRequest{Mail: mail},
			})
			return err
		},
		"Cancel": func() error {
			_, err := h.CancelAnnouncement(ctx, gen.CancelAnnouncementRequestObject{AnnouncementId: sampleAnnouncementID})
			return err
		},
		"WithdrawNotice": func() error {
			_, err := h.WithdrawAnnouncementNotice(ctx, gen.WithdrawAnnouncementNoticeRequestObject{AnnouncementId: sampleAnnouncementID})
			return err
		},
	}
	for name, call := range calls {
		if err := call(); !errors.Is(err, errNoLoginUser) {
			t.Errorf("%s の誤り = %v, want errNoLoginUser", name, err)
		}
	}
	if len(svc.calls) != 0 {
		t.Errorf("処理の呼び出し = %q, want 呼び出し無し", svc.calls)
	}
}

// templateInputBody は、テンプレートの作成と編集の要求の本文である。
const templateInputBody = `{"name":"終了のお知らせ","subject":"件名","body":"本文","important":true}`

// templateBase は、テンプレートの経路の基である。
const templateBase = "/api/admin/announcement-templates"

// templateOperations は、テンプレートの6つの操作を、管理者が送ったときの状態の番号と処理の呼び出しとともに返す。
func templateOperations() []adminOperation {
	admin, id := adminUserID.String(), sampleTemplateID.String()
	return []adminOperation{
		{http.MethodGet, templateBase, "", http.StatusOK, []string{"ListTemplates(0,20)"}},
		{
			http.MethodPost, templateBase, templateInputBody, http.StatusCreated,
			[]string{"CreateTemplate(" + admin + ")", "GetTemplate(" + id + ")"},
		},
		{http.MethodGet, templateBase + "/options", "", http.StatusOK, []string{"TemplateOptions()"}},
		{http.MethodGet, templateBase + "/" + id, "", http.StatusOK, []string{"GetTemplate(" + id + ")"}},
		{
			http.MethodPut, templateBase + "/" + id, templateInputBody, http.StatusOK,
			[]string{"UpdateTemplate(" + admin + "," + id + ")", "GetTemplate(" + id + ")"},
		},
		{http.MethodDelete, templateBase + "/" + id, "", http.StatusNoContent, []string{"DeleteTemplate(" + id + ")"}},
	}
}

// 要件1.3: 役割 ADMIN の無い利用者のテンプレートの各経路は 403 で、偽の Service が呼ばれないことを確かめる。
// 役割 ADMIN の利用者の要求は、同じ経路で処理に届く。
func TestAnnouncementTemplates_NonAdminForbidden(t *testing.T) {
	for _, op := range templateOperations() {
		t.Run(op.method+" "+op.target, func(t *testing.T) {
			svc := &fakeAnnouncements{}
			rec := sendAdmin(adminServer(svc, "USER"), op.method, op.target, op.body)
			assertAdminBody(t, rec, http.StatusForbidden, `{"message":"アクセス権限がありません。"}`)
			if len(svc.calls) != 0 {
				t.Errorf("処理の呼び出し = %q, want 呼び出し無し", svc.calls)
			}

			svc = &fakeAnnouncements{}
			rec = sendAdmin(adminServer(svc, "ADMIN"), op.method, op.target, op.body)
			if rec.Code != op.status || !slices.Equal(svc.calls, op.calls) {
				t.Errorf("管理者の応答 = %d 呼び出し %q, want %d %q", rec.Code, svc.calls, op.status, op.calls)
			}
		})
	}
}

// 要件8.1: 同じ名前と長すぎる名前を、作成と編集のどちらでも欄の名前ごとの文で 400 にし、テンプレートを読み直さないことを
// 確かめる。要求の名前と件名と本文と重要な連絡が、そのまま Service に渡ることも確かめる。
func TestAnnouncementTemplates_InputErrors(t *testing.T) {
	id := sampleTemplateID.String()
	for _, msg := range []string{"同じ名前のテンプレートが既に存在します。", "テンプレート名は50文字以内で入力してください。"} {
		for _, tc := range []struct{ method, target, op string }{
			{http.MethodPost, templateBase, "CreateTemplate"},
			{http.MethodPut, templateBase + "/" + id, "UpdateTemplate"},
		} {
			t.Run(tc.op+" "+msg, func(t *testing.T) {
				svc := &fakeAnnouncements{errs: map[string]error{tc.op: &announcement.Error{
					Status: http.StatusBadRequest, Message: "入力エラーがあります。",
					Errors: map[string][]string{"name": {msg}},
				}}}
				rec := sendAdmin(adminServer(svc, "ADMIN"), tc.method, tc.target, templateInputBody)
				assertAdminBody(t, rec, http.StatusBadRequest,
					`{"message":"入力エラーがあります。","errors":{"name":["`+msg+`"]}}`)
				if len(svc.calls) != 1 || strings.HasPrefix(svc.calls[0], "GetTemplate") {
					t.Errorf("呼び出し = %q, want %s だけ", svc.calls, tc.op)
				}
				want := announcement.TemplateInput{Name: "終了のお知らせ", Subject: "件名", Body: "本文", Important: true}
				if svc.tplInput != want {
					t.Errorf("入力 = %+v, want %+v", svc.tplInput, want)
				}
			})
		}
	}

	t.Run("読む前に断る誤り", func(t *testing.T) {
		for _, tc := range []struct{ method, target, body string }{
			{http.MethodGet, templateBase + "?page=-1", ""},
			{http.MethodGet, templateBase + "?size=0", ""},
			{http.MethodGet, templateBase + "?size=101", ""},
			{http.MethodGet, templateBase + "?page=2147483648", ""},
			{http.MethodGet, templateBase + "/not-a-uuid", ""},
			{http.MethodPut, templateBase + "/not-a-uuid", templateInputBody},
			{http.MethodDelete, templateBase + "/not-a-uuid", ""},
			{http.MethodPost, templateBase, `{"name":`},
			{http.MethodPut, templateBase + "/" + id, `{"name":1}`},
		} {
			svc := &fakeAnnouncements{}
			rec := sendAdmin(adminServer(svc, "ADMIN"), tc.method, tc.target, tc.body)
			if rec.Code != http.StatusBadRequest || rec.Body.String() != errorBody400 || len(svc.calls) != 0 {
				t.Errorf("%s %s = %d %s 呼び出し %q, want 400 と呼び出し無し",
					tc.method, tc.target, rec.Code, rec.Body.String(), svc.calls)
			}
		}
	})

	t.Run("範囲の端の page と size は受け付ける", func(t *testing.T) {
		svc := &fakeAnnouncements{}
		rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, templateBase+"?page=3&size=100", "")
		if rec.Code != http.StatusOK || !slices.Equal(svc.calls, []string{"ListTemplates(3,100)"}) {
			t.Errorf("応答 = %d 呼び出し %q", rec.Code, svc.calls)
		}
		svc = &fakeAnnouncements{}
		rec = sendAdmin(adminServer(svc, "ADMIN"), http.MethodGet, templateBase+"?page=0&size=1", "")
		if rec.Code != http.StatusOK || !slices.Equal(svc.calls, []string{"ListTemplates(0,1)"}) {
			t.Errorf("応答 = %d 呼び出し %q", rec.Code, svc.calls)
		}
	})
}

// 要件8.5: DELETE で偽の Service の削除が呼ばれ、本文の無い 204 を返すことと、見つからないテンプレートの削除と読み出しと
// 編集は 404 にすることを確かめる。
func TestAnnouncementTemplates_Delete(t *testing.T) {
	id := sampleTemplateID.String()
	svc := &fakeAnnouncements{}
	rec := sendAdmin(adminServer(svc, "ADMIN"), http.MethodDelete, templateBase+"/"+id, "")
	assertAdminBody(t, rec, http.StatusNoContent, "")
	if !slices.Equal(svc.calls, []string{"DeleteTemplate(" + id + ")"}) {
		t.Errorf("呼び出し = %q", svc.calls)
	}

	notFound := &announcement.Error{
		Status: http.StatusNotFound, Message: "テンプレートが見つかりません。", Errors: map[string][]string{},
	}
	for _, tc := range []struct{ method, op, body string }{
		{http.MethodDelete, "DeleteTemplate", ""},
		{http.MethodGet, "GetTemplate", ""},
		{http.MethodPut, "UpdateTemplate", templateInputBody},
	} {
		svc := &fakeAnnouncements{errs: map[string]error{tc.op: notFound}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), tc.method, templateBase+"/"+id, tc.body)
		assertAdminBody(t, rec, http.StatusNotFound, `{"message":"テンプレートが見つかりません。","errors":{}}`)
		if len(svc.calls) != 1 {
			t.Errorf("%s の呼び出し = %q, want 1つ", tc.method, svc.calls)
		}
	}
}

// テンプレートの一覧と選択肢と中身を、答えの本文の形に詰め替え、日時に +09:00 を付けることを確かめる。
func TestAnnouncementTemplates_ResponseBodies(t *testing.T) {
	id, other := sampleTemplateID, uuid.MustParse("6c5b4a39-2817-4a6f-9e5d-4c3b2a190807")
	updated := time.Date(2027, 3, 31, 1, 2, 3, 0, time.UTC)
	tpl := announcement.Template{
		ID: id, Name: "終了のお知らせ", Subject: "件名", Body: "本文", Important: true, UpdatedAt: updated,
	}
	tplBody := `{"id":"` + id.String() + `","name":"終了のお知らせ","subject":"件名","body":"本文","important":true,` +
		`"updatedAt":"2027-03-31T10:02:03+09:00"}`

	for _, tc := range []struct {
		name         string
		svc          *fakeAnnouncements
		method, path string
		body         string
		status       int
		want         string
	}{
		{
			"一覧",
			&fakeAnnouncements{templates: announcement.TemplatePage{Total: 21, Items: []announcement.TemplateSummary{
				{ID: id, Name: "終了のお知らせ", Important: true, UpdatedAt: updated},
				{ID: other, Name: "メンテナンス", UpdatedAt: updated.Add(time.Hour)},
			}}},
			http.MethodGet, templateBase, "", http.StatusOK,
			`{"items":[{"id":"` + id.String() + `","name":"終了のお知らせ","important":true,` +
				`"updatedAt":"2027-03-31T10:02:03+09:00"},{"id":"` + other.String() + `","name":"メンテナンス",` +
				`"important":false,"updatedAt":"2027-03-31T11:02:03+09:00"}],"total":21}`,
		},
		{
			"空の一覧", &fakeAnnouncements{}, http.MethodGet, templateBase, "", http.StatusOK,
			`{"items":[],"total":0}`,
		},
		{
			"選択肢",
			&fakeAnnouncements{options: []announcement.TemplateOption{{ID: id, Name: "終了のお知らせ"}, {ID: other, Name: "メンテナンス"}}},
			http.MethodGet, templateBase + "/options", "", http.StatusOK,
			`[{"id":"` + id.String() + `","name":"終了のお知らせ"},{"id":"` + other.String() + `","name":"メンテナンス"}]`,
		},
		{"空の選択肢", &fakeAnnouncements{}, http.MethodGet, templateBase + "/options", "", http.StatusOK, `[]`},
		{"中身", &fakeAnnouncements{template: tpl}, http.MethodGet, templateBase + "/" + id.String(), "", http.StatusOK, tplBody},
		{
			"作ったテンプレート", &fakeAnnouncements{template: tpl}, http.MethodPost, templateBase, templateInputBody,
			http.StatusCreated, tplBody,
		},
		{
			"直したテンプレート", &fakeAnnouncements{template: tpl}, http.MethodPut, templateBase + "/" + id.String(),
			templateInputBody, http.StatusOK, tplBody,
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := sendAdmin(adminServer(tc.svc, "ADMIN"), tc.method, tc.path, tc.body)
			assertAdminBody(t, rec, tc.status, tc.want)
		})
	}
}

// Service が想定外の誤りを返したときは、テンプレートのどの操作も 500 で答え、作ったあとと直したあとに中身を読めない
// ときも 500 で答えることを確かめる。
func TestAnnouncementTemplates_UnexpectedErrors(t *testing.T) {
	for _, op := range templateOperations() {
		name := operationName(op)
		t.Run(op.method+" "+name, func(t *testing.T) {
			svc := &fakeAnnouncements{errs: map[string]error{name: errors.New("つながらない")}}
			rec := sendAdmin(adminServer(svc, "ADMIN"), op.method, op.target, op.body)
			assertAdminBody(t, rec, http.StatusInternalServerError, `{"message":"予期せぬエラーが発生しました。","errors":{}}`)
			if len(svc.calls) != 1 {
				t.Errorf("呼び出し = %q, want 1つ", svc.calls)
			}
		})
	}

	for _, op := range templateOperations() {
		if op.method != http.MethodPost && op.method != http.MethodPut {
			continue
		}
		svc := &fakeAnnouncements{errs: map[string]error{"GetTemplate": errors.New("つながらない")}}
		rec := sendAdmin(adminServer(svc, "ADMIN"), op.method, op.target, op.body)
		if rec.Code != http.StatusInternalServerError || len(svc.calls) != 2 {
			t.Errorf("%s のあとに中身を読めない = %d 呼び出し %q, want 500", op.method, rec.Code, svc.calls)
		}
	}
}

// ログインした利用者の ID が context に無いときは、テンプレートの作成と編集が、処理を呼ばずに errNoLoginUser を返すことを
// 確かめる。
func TestAnnouncementTemplates_NoLoginUser(t *testing.T) {
	svc := &fakeAnnouncements{}
	h := newAnnouncementHandlers(svc)
	ctx := context.Background()
	body := &gen.AnnouncementTemplateInput{Name: "n", Subject: "s", Body: "b"}
	if _, err := h.CreateAnnouncementTemplate(ctx, gen.CreateAnnouncementTemplateRequestObject{Body: body}); !errors.Is(err, errNoLoginUser) {
		t.Errorf("作成の誤り = %v, want errNoLoginUser", err)
	}
	_, err := h.UpdateAnnouncementTemplate(ctx, gen.UpdateAnnouncementTemplateRequestObject{TemplateId: sampleTemplateID, Body: body})
	if !errors.Is(err, errNoLoginUser) {
		t.Errorf("編集の誤り = %v, want errNoLoginUser", err)
	}
	if len(svc.calls) != 0 {
		t.Errorf("処理の呼び出し = %q, want 呼び出し無し", svc.calls)
	}
}
