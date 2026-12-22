package auth

import "testing"

func TestMailLimitAddress(t *testing.T) {
	for _, tc := range []struct {
		name, email, want string
	}{
		{"そのまま", "taro.yamada@example.com", "taro.yamada@example.com"},
		{"大文字", "Taro@Example.COM", "taro@example.com"},
		{"+ から後ろ", "taro+a+b@example.com", "taro@example.com"},
		{"囲む引用符", `"taro"@example.com`, "taro@example.com"},
		{"囲む引用符の中の + と @", `"taro+a@b"@example.com`, "taro@example.com"},
		{"日本語のドメイン", "taro@例え.jp", "taro@xn--r8jz45g.jp"},
		{"ASCII に変えられないドメイン", "taro@-.example", "taro@-.example"},
		{"@ が無い", "Taro", "taro@"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := mailLimitAddress(tc.email); got != tc.want {
				t.Errorf("mailLimitAddress(%q) = %q, want %q", tc.email, got, tc.want)
			}
		})
	}
}
