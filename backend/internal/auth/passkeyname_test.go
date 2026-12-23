package auth

import (
	"testing"

	"github.com/google/uuid"
)

func TestPasskeyName(t *testing.T) {
	const webkit = " AppleWebKit/537.36 (KHTML, like Gecko) "
	for _, tc := range []struct{ userAgent, want string }{
		{chromeOnWindows, "Windows の Chrome"},
		{"Mozilla/5.0 (Windows NT 10.0; Win64; x64)" + webkit + "Chrome/156.0.0.0 Safari/537.36 Edg/156.0.0.0", "Windows の Edge"},
		{"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15", "Mac の Safari"},
		{"Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/156.0.0.0 Mobile/15E148 Safari/604.1", "iPhone の Chrome"},
		{"Mozilla/5.0 (Linux; Android 16)" + webkit + "SamsungBrowser/29.0 Chrome/150.0.0.0 Mobile Safari/537.36", "Android の Samsung Internet"},
		{"Mozilla/5.0 (X11; CrOS x86_64 16000.0.0)" + webkit + "Chrome/156.0.0.0 Safari/537.36", "ChromeOS の Chrome"},
		{"Mozilla/5.0 (X11; Linux x86_64; rv:146.0) Gecko/20100101 Firefox/146.0", "Linux の Firefox"},
		{"iPad", "iPad"},
		{"Firefox/146.0", "Firefox"},
		{"<script>alert(1)</script>", "パスキー"},
		{"", "パスキー"},
	} {
		if got := passkeyName(make([]byte, 16), tc.userAgent); got != tc.want {
			t.Errorf("passkeyName(%q) = %q, want %q", tc.userAgent, got, tc.want)
		}
	}
}

func TestPasskeyName_Provider(t *testing.T) {
	for _, tc := range []struct{ aaguid, want string }{
		{"fbfc3007-154e-4ecc-8c0b-6e020557d7bd", "iCloud キーチェーン"},
		{"dd4ec289-e01d-41c9-bb89-70fa845d4bf2", "iCloud キーチェーン"},
		{"ea9b8d66-4d01-1d21-3ce4-b6b48cb575d4", "Google パスワード マネージャー"},
		{"08987058-cadc-4b81-b6e1-30de50dcbe96", "Windows Hello"},
		{"9ddd1817-af5a-4672-a2b9-3e3dd95000a9", "Windows Hello"},
		{"6028b017-b1d4-4c02-b4b3-afcdafc96bb2", "Windows Hello"},
		{"11111111-2222-4333-8444-555555555555", "Windows の Chrome"},
	} {
		id := uuid.MustParse(tc.aaguid)
		if got := passkeyName(id[:], chromeOnWindows); got != tc.want {
			t.Errorf("passkeyName(%s) = %q, want %q", tc.aaguid, got, tc.want)
		}
	}
	if got := passkeyName(nil, chromeOnWindows); got != "Windows の Chrome" {
		t.Errorf("ID が無いときの名前 = %q, want Windows の Chrome", got)
	}
}
