package redisstore

import (
	"context"
	"crypto/tls"
	"errors"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

// fakeTokens は、呼ぶたびに tokens の次のトークンを返す。トークンが無くなったら誤りを返す。
type fakeTokens struct {
	tokens []string
	// calls は、受けた「キャッシュの名前/利用者の ID」である。
	calls []string
}

func (f *fakeTokens) CacheToken(_ context.Context, cacheName, userID string) (string, error) {
	f.calls = append(f.calls, cacheName+"/"+userID)
	if len(f.tokens) == 0 {
		return "", errors.New("トークンがありません")
	}
	token := f.tokens[0]
	f.tokens = f.tokens[1:]
	return token, nil
}

// 本番の形では、クラスタの形と TLS と IAM の認証のトークンでつなぐクライアントを作ることを確かめる。
func TestNew_ProdUsesClusterAndTLS(t *testing.T) {
	tokens := &fakeTokens{tokens: []string{"token-1"}}
	client := New(Options{Addr: "cache.example.com:6379", Username: "app", CacheName: "cache", Tokens: tokens, Cluster: true, TLS: true})
	t.Cleanup(func() { _ = client.Close() })

	cluster, ok := client.(*redis.ClusterClient)
	if !ok {
		t.Fatalf("クライアントの型 = %T, want *redis.ClusterClient", client)
	}
	opts := cluster.Options()
	if len(opts.Addrs) != 1 || opts.Addrs[0] != "cache.example.com:6379" {
		t.Errorf("入口 = %v, want [cache.example.com:6379]", opts.Addrs)
	}
	username, password, err := opts.CredentialsProviderContext(t.Context())
	if err != nil || username != "app" || password != "token-1" {
		t.Errorf("利用者の名前とトークン = (%q, %q, %v), want (app, token-1, nil)", username, password, err)
	}
	if len(tokens.calls) != 1 || tokens.calls[0] != "cache/app" {
		t.Errorf("トークンを作る先 = %v, want [cache/app]", tokens.calls)
	}
	// ElastiCache は、IAM の認証でつないだ接続を12時間で切る
	if opts.ConnMaxLifetime <= 0 || opts.ConnMaxLifetime >= 12*time.Hour {
		t.Errorf("接続を使い回す最大の時間 = %v, want 0より長く12時間より短い時間", opts.ConnMaxLifetime)
	}
	if opts.TLSConfig == nil {
		t.Fatal("TLS の設定 = nil, want TLS でつなぐ設定")
	}
	if opts.TLSConfig.MinVersion != tls.VersionTLS12 {
		t.Errorf("TLS の最小の版 = %x, want TLS 1.2", opts.TLSConfig.MinVersion)
	}
}

// dev と test の形では、1台の形で、TLS を使わずにつなぐクライアントを作ることを確かめる。
func TestNew_DevUsesSingleNode(t *testing.T) {
	client := New(Options{Addr: "redis:6379", Password: "pw"})
	t.Cleanup(func() { _ = client.Close() })

	single, ok := client.(*redis.Client)
	if !ok {
		t.Fatalf("クライアントの型 = %T, want *redis.Client", client)
	}
	opts := single.Options()
	if opts.Addr != "redis:6379" || opts.Password != "pw" {
		t.Errorf("つなぎ先 = (%q, %q), want (redis:6379, pw)", opts.Addr, opts.Password)
	}
	if opts.TLSConfig != nil {
		t.Errorf("TLS の設定 = %+v, want nil", opts.TLSConfig)
	}
}
