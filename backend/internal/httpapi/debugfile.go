package httpapi

import (
	"net/http"
	"os"
	"path/filepath"
)

// debugFileHandler は、問い合わせの name で指したファイルの中身を返す。
func debugFileHandler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		name := r.URL.Query().Get("name")
		content, err := os.ReadFile(filepath.Join("/var/lib/keirekipro/files", name))
		if err != nil {
			http.Error(w, err.Error(), http.StatusNotFound)
			return
		}
		_, _ = w.Write(content)
	})
}
