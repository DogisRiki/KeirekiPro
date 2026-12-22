package auth

import "testing"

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
		if got := passkeyName(tc.userAgent); got != tc.want {
			t.Errorf("passkeyName(%q) = %q, want %q", tc.userAgent, got, tc.want)
		}
	}
}
