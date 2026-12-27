package resume

import (
	"encoding/json"
	"flag"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/google/uuid"
)

// scripts/update-resume-html.sh が渡す。
var updateResumeHTML = flag.Bool("update-resume-html", false, "testdata/export/html の HTML を書き直す")

// TestRenderPDFHTML_Files は、PDF にする HTML が、testdata/export/html の正解のファイルと同じであることを確かめる。
// frontend のプレビューは、PDF のひな形と同じ HTML と CSS を別に持ち、frontend のテストが同じ正解のファイルと比べる。
// ひな形だけを変えると、frontend のテストが失敗して、プレビューと PDF の見た目が違うことが分かる。
func TestRenderPDFHTML_Files(t *testing.T) {
	dir := filepath.Join("testdata", "export", "html")
	read := func(name string) []byte {
		b, err := fs.ReadFile(os.DirFS(dir), name)
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	var settings map[string]exportPDFSettingsInput
	if err := json.Unmarshal(read("settings.json"), &settings); err != nil {
		t.Fatal(err)
	}
	for _, resumeName := range []string{"full", "empty", "freelance", "designer"} {
		f, ok := readRestoreFile([]byte(`{"resume":` + string(read(resumeName+".resume.json")) + `}`))
		if !ok || f.Resume == nil {
			t.Fatalf("%s の経歴書を読めない", resumeName)
		}
		r, ok := buildRestored(f.Resume, uuid.New())
		if !ok {
			t.Fatalf("%s の経歴書の値が決まりを満たさない", resumeName)
		}
		for settingsName, in := range settings {
			name := resumeName + "." + settingsName + ".html"
			t.Run(name, func(t *testing.T) {
				s, err := normalizePDFSettings(in)
				if err != nil {
					t.Fatal(err)
				}
				got, err := renderPDFHTML(buildExportModel(r), s)
				if err != nil {
					t.Fatal(err)
				}
				if *updateResumeHTML {
					if err := os.WriteFile(filepath.Join(dir, name), []byte(got), 0o600); err != nil {
						t.Fatal(err)
					}
					return
				}
				if want := strings.ReplaceAll(string(read(name)), "\r\n", "\n"); strings.ReplaceAll(got, "\r\n", "\n") != want {
					t.Errorf("HTML が正解のファイルと違う。ひな形を変えたときは bash backend/scripts/update-resume-html.sh で書き直し、" +
						"frontend の ResumeDocumentBody.tsx と resumeDocumentCss.ts も同じ内容に直す")
				}
			})
		}
	}
}
