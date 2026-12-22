package backend

import (
	"io/fs"
	"testing"
)

func TestMailTemplates_FilesReadable(t *testing.T) {
	templates, err := MailTemplates()
	if err != nil {
		t.Fatalf("MailTemplates: %v", err)
	}
	for _, name := range []string{
		"account-exists.txt",
		"email-verification.txt",
		"password-reset.txt",
		"two-factor-auth.txt",
		"user-deleted.txt",
		"user-registered.txt",
	} {
		body, err := fs.ReadFile(templates, name)
		if err != nil {
			t.Errorf("%s を読めません: %v", name, err)
			continue
		}
		if len(body) == 0 {
			t.Errorf("%s が空です", name)
		}
	}
}
