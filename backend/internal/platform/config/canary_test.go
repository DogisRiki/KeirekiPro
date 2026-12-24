package config

import "testing"

// ゲート健康診断用のカナリア。意図的に失敗する。
func TestCanaryFails(t *testing.T) {
	if 1+1 != 3 {
		t.Fatal("意図的に失敗するカナリアテスト")
	}
}
