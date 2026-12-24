package backend

import (
	"io/fs"
	"testing"
)

// 埋め込んだメールのひな形から、メールを送る操作が使うファイルを読めることを確かめる。
func TestMailTemplates_FilesReadable(t *testing.T) {
	templates, err := MailTemplates()
	if err != nil {
		t.Fatalf("MailTemplates: %v", err)
	}
	for _, name := range []string{
		"account-exists.txt",
		"admin-granted.txt",
		"admin-revoked.txt",
		"email-not-settable.txt",
		"email-verification.txt",
		"passkey-deleted.txt",
		"passkey-enrollment.txt",
		"passkey-registered.txt",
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
