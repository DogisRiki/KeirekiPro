package httpapi

import (
	"bytes"
	"io"
	"net/http"
	"path"

	"github.com/DogisRiki/KeirekiPro/backend/internal/httpapi/middleware"
	"github.com/DogisRiki/KeirekiPro/backend/internal/resume"
)

// 要求の本文の大きさの上限である。単位はバイトである。
const (
	// defaultMaxBody は、bodyLimits に無い要求の上限(64KB)である。入力欄をすべて文字数の上限まで書いた本文が収まる。
	defaultMaxBody = 64 << 10
	// projectMaxBody は、プロジェクトの追加と更新の上限(256KB)である。技術スタックの名前を多く選んだ本文が収まる。
	projectMaxBody = 256 << 10
	// announcementMaxBody は、管理者のメールとお知らせの送信、送る前の人数、届く形、テストのメール、テンプレートの作成と
	// 編集の上限(256KB)である。件名と本文と題名を文字数の上限まで書き、選んだ利用者の ID を多く並べた本文が収まる。
	announcementMaxBody = 256 << 10
	// updateUserInfoMaxBody は、名前と画像と2段階認証の設定の変更の上限(2MB)である。画像の上限の 1MB に
	// 名前と2段階認証の設定と区切りを足しても収まる。
	updateUserInfoMaxBody = 2 << 20
	// restoreMaxBody は、バックアップからの復元の上限(4MB)である。項目の数と入力欄の文字数をすべて上限まで使った
	// 職務経歴書のバックアップが収まる。
	restoreMaxBody = 4 << 20
)

// bodyLimits は、defaultMaxBody と違う上限の要求である。pattern は path.Match の書き方で、* は経路の1つの区切りに当たる。
// message は、上限を超えたときの文言である。
var bodyLimits = []struct {
	method, pattern string
	limit           int64
	message         string
}{
	{http.MethodPut, "/api/users/me", updateUserInfoMaxBody, middleware.MessageBadRequest},
	{http.MethodPost, "/api/resumes/restore", restoreMaxBody, resume.MessageInvalidBackupFile},
	{http.MethodPost, "/api/resumes/*/projects", projectMaxBody, middleware.MessageBadRequest},
	{http.MethodPut, "/api/resumes/*/projects/*", projectMaxBody, middleware.MessageBadRequest},
	{http.MethodPost, "/api/admin/announcements", announcementMaxBody, middleware.MessageBadRequest},
	{http.MethodPost, "/api/admin/announcements/preview", announcementMaxBody, middleware.MessageBadRequest},
	{http.MethodPost, "/api/admin/announcements/preview/render", announcementMaxBody, middleware.MessageBadRequest},
	{http.MethodPost, "/api/admin/announcements/test-mail", announcementMaxBody, middleware.MessageBadRequest},
	{http.MethodPost, "/api/admin/announcement-templates", announcementMaxBody, middleware.MessageBadRequest},
	{http.MethodPut, "/api/admin/announcement-templates/*", announcementMaxBody, middleware.MessageBadRequest},
}

// maxBody は、要求 r の本文の大きさの上限と、上限を超えたときの文言を返す。
func maxBody(r *http.Request) (limit int64, message string) {
	for _, l := range bodyLimits {
		// 書き方の正しい pattern だけを並べているので、path.Match は誤りを返さない
		if ok, _ := path.Match(l.pattern, r.URL.Path); ok && r.Method == l.method {
			return l.limit, l.message
		}
	}
	return defaultMaxBody, middleware.MessageBadRequest
}

// limitBody は、本文の大きさが maxBody の上限を超える要求に、400 と maxBody の文言で答える中間処理である。
// 本文を読まない操作でも同じに答えるように、経路を選ぶ前に確かめる。
//   - Content-Length のある要求は、その値で確かめ、本文を読まない。net/http は、Content-Length より多くの本文を渡さない
//   - Content-Length の無い要求は、本文を上限まで読んで確かめ、読んだ本文を次に渡す。読めなかったときも 400 で答える
func limitBody(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		limit, message := maxBody(r)
		if r.ContentLength > limit {
			middleware.WriteError(w, http.StatusBadRequest, message)
			return
		}
		if r.ContentLength < 0 {
			body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, limit))
			if err != nil {
				middleware.WriteError(w, http.StatusBadRequest, message)
				return
			}
			r.Body = io.NopCloser(bytes.NewReader(body))
		}
		next.ServeHTTP(w, r)
	})
}
