package httpapi

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/announcement"
	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/gen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/authctx"
)

// noticeUserID は、お知らせの受け口のテストでログインしている利用者の ID である。
var noticeUserID = uuid.MustParse("7d6c5b4a-3928-4170-8e6f-5d4c3b2a1908")

// sampleNoticeID は、お知らせの受け口のテストのお知らせの ID である。
var sampleNoticeID = uuid.MustParse("2a19087f-6e5d-4c3b-9a29-1807f6e5d4c3")

// noticeServer は、ログインを求める段とお知らせの処理 svc をつないだ HTTP の受け口を作る。loggedIn が真なら、
// 役割を持たない noticeUserID がログインした状態にし、偽ならログインしていない状態にする。
func noticeServer(svc AnnouncementService, loggedIn bool) http.Handler {
	identify := func(next http.Handler) http.Handler { return next }
	if loggedIn {
		identify = func(next http.Handler) http.Handler {
			return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				next.ServeHTTP(w, r.WithContext(authctx.With(r.Context(), noticeUserID, nil)))
			})
		}
	}
	return New(Options{
		Logger:               slog.New(slog.DiscardHandler),
		Identify:             identify,
		Auth:                 auth.RequireLogin(),
		AnnouncementHandlers: svc,
	})
}

// noticeOperations は、ログインの要るお知らせの4つの操作である。
func noticeOperations() []adminOperation {
	id, user := sampleNoticeID.String(), noticeUserID.String()
	return []adminOperation{
		{http.MethodGet, "/api/notices", "", http.StatusOK, []string{"ListNotices(" + user + ",0,20)"}},
		{http.MethodGet, "/api/notices/unread-count", "", http.StatusOK, []string{"UnreadNoticeCount(" + user + ")"}},
		{http.MethodGet, "/api/notices/" + id, "", http.StatusOK, []string{"GetNotice(" + user + "," + id + ")"}},
		{http.MethodPost, "/api/notices/" + id + "/read", "", http.StatusNoContent, []string{"MarkNoticeRead(" + user + "," + id + ")"}},
	}
}

// /api/public/notices は、ログインしていない人にも答え、読んだ記録の処理を呼ばないことを確かめる(要件10の受入基準7)。
// /api/notices の下は、ログインしていない人には 401 で、処理を呼ばない。
func TestNotices_PublicWithoutLogin(t *testing.T) {
	sent := time.Date(2027, 3, 31, 1, 2, 3, 0, time.UTC)
	svc := &fakeAnnouncements{public: []announcement.Notice{{
		ID: sampleNoticeID, Title: "終了のお知らせ", Body: "ご利用者様", SentAt: sent,
		Purpose: announcement.Purpose{Code: "service_end", Label: "サービスの終了"},
	}}}
	rec := sendAdmin(noticeServer(svc, false), http.MethodGet, "/api/public/notices", "")
	assertAdminBody(t, rec, http.StatusOK, `[{"id":"`+sampleNoticeID.String()+`","title":"終了のお知らせ","body":"ご利用者様",`+
		`"sentAt":"2027-03-31T10:02:03+09:00","purpose":{"code":"service_end","label":"サービスの終了"}}]`)
	if !slices.Equal(svc.calls, []string{"PublicNotices()"}) {
		t.Errorf("呼び出し = %q, want PublicNotices だけ", svc.calls)
	}

	for _, op := range noticeOperations() {
		svc := &fakeAnnouncements{}
		rec := sendAdmin(noticeServer(svc, false), op.method, op.target, op.body)
		if rec.Code != http.StatusUnauthorized || len(svc.calls) != 0 {
			t.Errorf("%s %s をログイン無しで = %d 呼び出し %q, want 401 で呼び出し無し", op.method, op.target, rec.Code, svc.calls)
		}
	}
}

// ログインしている利用者のお知らせの各操作は、その利用者の ID で処理を1つだけ呼び、決まった状態の番号で答えることを確かめる。
func TestNotices_Operations(t *testing.T) {
	for _, op := range noticeOperations() {
		svc := &fakeAnnouncements{}
		rec := sendAdmin(noticeServer(svc, true), op.method, op.target, op.body)
		if rec.Code != op.status || !slices.Equal(svc.calls, op.calls) {
			t.Errorf("%s %s = %d 呼び出し %q, want %d %q", op.method, op.target, rec.Code, svc.calls, op.status, op.calls)
		}
	}
}

// GET /api/notices/{noticeId} は、中身を読む処理だけを呼び、読んだ記録の処理を呼ばないことを確かめる(要件10の受入基準3)。
// 読んだ記録は POST /api/notices/{noticeId}/read が、ログインしている利用者で残す。
func TestNotices_GetDoesNotMarkRead(t *testing.T) {
	id := sampleNoticeID.String()
	user := noticeUserID.String()
	svc := &fakeAnnouncements{}
	rec := sendAdmin(noticeServer(svc, true), http.MethodGet, "/api/notices/"+id, "")
	if rec.Code != http.StatusOK || !slices.Equal(svc.calls, []string{"GetNotice(" + user + "," + id + ")"}) {
		t.Errorf("中身を読む = %d 呼び出し %q, want 200 で GetNotice だけ", rec.Code, svc.calls)
	}

	svc = &fakeAnnouncements{}
	rec = sendAdmin(noticeServer(svc, true), http.MethodPost, "/api/notices/"+id+"/read", "")
	assertAdminBody(t, rec, http.StatusNoContent, "")
	if !slices.Equal(svc.calls, []string{"MarkNoticeRead(" + user + "," + id + ")"}) {
		t.Errorf("読んだ記録の呼び出し = %q", svc.calls)
	}
}

// 利用者に出せないお知らせは、中身を読む操作も読んだ記録の操作も 404 で答えることを確かめる(要件10の受入基準2)。
func TestNotices_NotFound(t *testing.T) {
	notFound := &announcement.Error{Status: http.StatusNotFound, Message: "お知らせが見つかりません。"}
	id := sampleNoticeID.String()
	for _, tc := range []struct{ method, target, op string }{
		{http.MethodGet, "/api/notices/" + id, "GetNotice"},
		{http.MethodPost, "/api/notices/" + id + "/read", "MarkNoticeRead"},
	} {
		svc := &fakeAnnouncements{errs: map[string]error{tc.op: notFound}}
		rec := sendAdmin(noticeServer(svc, true), tc.method, tc.target, "")
		assertAdminBody(t, rec, http.StatusNotFound, `{"message":"お知らせが見つかりません。","errors":{}}`)
		if len(svc.calls) != 1 {
			t.Errorf("%s の呼び出し = %q, want 1つ", tc.method, svc.calls)
		}
	}
}

// お知らせの一覧は page と size を省くと0と20で処理を呼び、範囲の外なら処理を呼ばずに 400 で答えることを確かめる。
func TestNotices_PageParams(t *testing.T) {
	user := noticeUserID.String()
	for _, tc := range []struct {
		query string
		call  string
	}{
		{"", "ListNotices(" + user + ",0,20)"},
		{"?page=2&size=5", "ListNotices(" + user + ",2,5)"},
		{"?size=100", "ListNotices(" + user + ",0,100)"},
	} {
		svc := &fakeAnnouncements{}
		rec := sendAdmin(noticeServer(svc, true), http.MethodGet, "/api/notices"+tc.query, "")
		if rec.Code != http.StatusOK || !slices.Equal(svc.calls, []string{tc.call}) {
			t.Errorf("%q = %d 呼び出し %q, want 200 と %s", tc.query, rec.Code, svc.calls, tc.call)
		}
	}
	for _, query := range []string{"?page=-1", "?size=0", "?size=101", "?page=2147483648"} {
		svc := &fakeAnnouncements{}
		rec := sendAdmin(noticeServer(svc, true), http.MethodGet, "/api/notices"+query, "")
		assertAdminBody(t, rec, http.StatusBadRequest, errorBody400)
		if len(svc.calls) != 0 {
			t.Errorf("%q の呼び出し = %q, want 呼び出し無し", query, svc.calls)
		}
	}
}

// お知らせの一覧と読んでいない数と中身を、答えの本文の形に詰め替え、日時に +09:00 を付けることを確かめる。
func TestNotices_ResponseBodies(t *testing.T) {
	id, other := sampleNoticeID, uuid.MustParse("3b2a1908-7f6e-4d4c-8b3a-29180f7e6d5c")
	sent := time.Date(2027, 3, 31, 1, 2, 3, 0, time.UTC)
	purpose := announcement.Purpose{Code: "maintenance", Label: "メンテナンス"}
	purposeJSON := `{"code":"maintenance","label":"メンテナンス"}`

	for _, tc := range []struct {
		name         string
		svc          *fakeAnnouncements
		method, path string
		want         string
	}{
		{
			"一覧",
			&fakeAnnouncements{notices: announcement.NoticePage{Total: 21, Items: []announcement.NoticeSummary{
				{ID: id, Title: "山田さんへ", SentAt: sent, Purpose: purpose, Read: true},
				{ID: other, Title: "停止", SentAt: sent.Add(-time.Hour), Purpose: purpose},
			}}},
			http.MethodGet, "/api/notices",
			`{"items":[{"id":"` + id.String() + `","title":"山田さんへ","sentAt":"2027-03-31T10:02:03+09:00","purpose":` +
				purposeJSON + `,"read":true},{"id":"` + other.String() + `","title":"停止","sentAt":"2027-03-31T09:02:03+09:00",` +
				`"purpose":` + purposeJSON + `,"read":false}],"total":21}`,
		},
		{"空の一覧", &fakeAnnouncements{}, http.MethodGet, "/api/notices", `{"items":[],"total":0}`},
		{"読んでいない数", &fakeAnnouncements{unread: 3}, http.MethodGet, "/api/notices/unread-count", `{"count":3}`},
		{
			"中身",
			&fakeAnnouncements{notice: announcement.Notice{ID: id, Title: "題", Body: "本文 https://example.com", SentAt: sent, Purpose: purpose}},
			http.MethodGet, "/api/notices/" + id.String(),
			`{"id":"` + id.String() + `","title":"題","body":"本文 https://example.com","sentAt":"2027-03-31T10:02:03+09:00",` +
				`"purpose":` + purposeJSON + `}`,
		},
		{"空の公開のお知らせ", &fakeAnnouncements{}, http.MethodGet, "/api/public/notices", `[]`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := sendAdmin(noticeServer(tc.svc, true), tc.method, tc.path, "")
			assertAdminBody(t, rec, http.StatusOK, tc.want)
		})
	}
}

// Service が想定外の誤りを返したときは、お知らせのどの操作も 500 で答えることを確かめる。
func TestNotices_UnexpectedErrors(t *testing.T) {
	ops := append(noticeOperations(), adminOperation{http.MethodGet, "/api/public/notices", "", http.StatusOK, []string{"PublicNotices()"}})
	for _, op := range ops {
		name := operationName(op)
		t.Run(op.method+" "+name, func(t *testing.T) {
			svc := &fakeAnnouncements{errs: map[string]error{name: errors.New("つながらない")}}
			rec := sendAdmin(noticeServer(svc, true), op.method, op.target, op.body)
			assertAdminBody(t, rec, http.StatusInternalServerError, `{"message":"予期せぬエラーが発生しました。","errors":{}}`)
			if len(svc.calls) != 1 {
				t.Errorf("呼び出し = %q, want 1つ", svc.calls)
			}
		})
	}
}

// ログインした利用者の ID が context に無いときは、ログインの要るお知らせの操作が、処理を呼ばずに errNoLoginUser を
// 返すことを確かめる。
func TestNotices_NoLoginUser(t *testing.T) {
	svc := &fakeAnnouncements{}
	h := newAnnouncementHandlers(svc)
	ctx := context.Background()
	calls := map[string]func() error{
		"ListNotices": func() error {
			_, err := h.ListNotices(ctx, gen.ListNoticesRequestObject{})
			return err
		},
		"GetUnreadNoticeCount": func() error {
			_, err := h.GetUnreadNoticeCount(ctx, gen.GetUnreadNoticeCountRequestObject{})
			return err
		},
		"GetNotice": func() error {
			_, err := h.GetNotice(ctx, gen.GetNoticeRequestObject{NoticeId: sampleNoticeID})
			return err
		},
		"MarkNoticeRead": func() error {
			_, err := h.MarkNoticeRead(ctx, gen.MarkNoticeReadRequestObject{NoticeId: sampleNoticeID})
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
