package httpapi

import (
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// limitedRoutes は、本文の大きさの上限を確かめる要求と、その上限である。復元だけは、上限を超えたときの文言がほかの要求と違う。
var limitedRoutes = []struct {
	method, target string
	limit          int
}{
	{http.MethodPost, restoreTarget, 4194304},
	{http.MethodPut, "/api/users/me", 2097152},
	{http.MethodPost, "/api/resumes/r1/projects", 262144},
	{http.MethodPut, "/api/resumes/r1/projects/p1", 262144},
	// 送信の4つの経路は 256KB まで受け付ける。送信のほかの管理者の経路は、既定の 64KB のままである
	{http.MethodPost, "/api/admin/announcements", 262144},
	{http.MethodPost, "/api/admin/announcements/preview", 262144},
	{http.MethodPost, "/api/admin/announcements/preview/render", 262144},
	{http.MethodPost, "/api/admin/announcements/test-mail", 262144},
	{http.MethodGet, "/api/admin/announcements", 65536},
	{http.MethodPost, "/api/admin/announcements/a1/cancel", 65536},
	// テンプレートの POST と PUT は 256KB まで受け付ける。テンプレートの削除は、既定の 64KB のままである
	{http.MethodPost, "/api/admin/announcement-templates", 262144},
	{http.MethodPut, "/api/admin/announcement-templates/t1", 262144},
	{http.MethodDelete, "/api/admin/announcement-templates/t1", 65536},
	{http.MethodPost, "/api/admin/announcement-templates/t1", 65536},
	{http.MethodPut, "/api/resumes/restore", 65536},
	{http.MethodPost, "/api/users/me", 65536},
	{http.MethodPut, "/api/users/me/email", 65536},
	{http.MethodPut, "/api/resumes/r1/projects", 65536},
	{http.MethodPost, "/api/resumes/r1/careers", 65536},
	{http.MethodPost, "/api/auth/login", 65536},
	{http.MethodPost, "/api/auth/logout", 65536},
	{http.MethodGet, "/api/resumes", 65536},
}

// restoreTarget は、バックアップからの復元の経路である。
const restoreTarget = "/api/resumes/restore"

// TestLimitBody は、本文が上限ちょうどなら、本文をすべて次の処理に渡し、上限を1バイト超えれば、次の処理を呼ばずに
// 400 と要求ごとの文言の本文で答えることを、Content-Length のある要求と無い要求で確かめる。
func TestLimitBody(t *testing.T) {
	t.Parallel()

	for _, route := range limitedRoutes {
		for _, kind := range []struct {
			name     string
			declared bool
		}{{"Content-Length あり", true}, {"Content-Length なし", false}} {
			t.Run(route.method+" "+route.target+" "+kind.name, func(t *testing.T) {
				t.Parallel()
				run := func(size int) (*httptest.ResponseRecorder, int) {
					got := -1
					h := limitBody(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
						b, err := io.ReadAll(r.Body)
						if err != nil {
							t.Errorf("次の処理が本文を読めない: %v", err)
						}
						got = len(b)
					}))
					r := httptest.NewRequest(route.method, route.target, strings.NewReader(strings.Repeat("x", size)))
					if !kind.declared {
						r.ContentLength = -1
					}
					rec := httptest.NewRecorder()
					h.ServeHTTP(rec, r)
					return rec, got
				}

				if rec, got := run(route.limit); rec.Code != http.StatusOK || got != route.limit {
					t.Errorf("%d バイト: ステータス = %d、次の処理が読んだ量 = %d", route.limit, rec.Code, got)
				}
				want := `{"message":"入力エラーがあります。","errors":{}}`
				if route.method == http.MethodPost && route.target == restoreTarget {
					want = `{"message":"バックアップファイルが不正なためリストアできません。\n別のバックアップファイルでお試しください。","errors":{}}`
				}
				rec, got := run(route.limit + 1)
				if rec.Code != http.StatusBadRequest || got != -1 || rec.Body.String() != want {
					t.Errorf("%d バイト: ステータス = %d、次の処理が読んだ量 = %d(-1 は呼ばれない)、本文 = %s",
						route.limit+1, rec.Code, got, rec.Body.String())
				}
			})
		}
	}
}

// TestLimitBody_ReadError は、Content-Length の無い本文を途中で読めなくなったら、次の処理を呼ばずに 400 で答えることを確かめる。
func TestLimitBody_ReadError(t *testing.T) {
	t.Parallel()

	h := limitBody(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { t.Error("次の処理を呼んだ") }))
	r := httptest.NewRequest(http.MethodPost, "/api/auth/login", io.MultiReader(strings.NewReader("{"), failingReader{}))
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, r)
	if rec.Code != http.StatusBadRequest {
		t.Errorf("ステータス = %d、期待 = 400", rec.Code)
	}
}
