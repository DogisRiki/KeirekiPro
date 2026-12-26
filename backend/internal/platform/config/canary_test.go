package config

import "testing"

func TestCanaryFails(t *testing.T) {
	if 1+1 != 3 {
		t.Fatal("わざと落とすテスト")
	}
}
