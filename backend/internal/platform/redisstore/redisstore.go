// Package redisstore は、Redis への接続と、Lua のスクリプトを持つ。
// つなぎ先の値は引数で受け取り、設定の部品を読まない。
package redisstore

import (
	"crypto/tls"

	"github.com/redis/go-redis/v9"
)

// Options は、Redis のつなぎ先である。
type Options struct {
	// Addr は、ホストとポートを「ホスト:ポート」の形でつないだものである。クラスタの形では、クラスタの入口である。
	Addr     string
	Username string
	Password string
	// Cluster は、クラスタの形でつなぐかである。本番は true、dev と test は false にする。
	Cluster bool
	// TLS は、TLS でつなぐかである。本番は true、dev と test は false にする。
	TLS bool
}

// New は、Redis のクライアントを作る。この関数はつながない。最初の命令を送るときにつなぐ。
func New(opts Options) redis.UniversalClient {
	universal := &redis.UniversalOptions{
		Addrs:         []string{opts.Addr},
		Username:      opts.Username,
		Password:      opts.Password,
		IsClusterMode: opts.Cluster,
	}
	if opts.TLS {
		// ServerName は空にする。TLS の部品は、つなぐ先のホストの名前で証明書を確かめる。
		// クラスタの形では、入口と別のノードにもつなぐためである。
		universal.TLSConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	return redis.NewUniversalClient(universal)
}

// consumeIfEqualSource は、ConsumeIfEqual の Lua のスクリプトである。
const consumeIfEqualSource = `local v = redis.call('GET', KEYS[1])
for _, a in ipairs(ARGV) do
  if v == a then
    return redis.call('DEL', KEYS[1])
  end
end
return 0`

// ConsumeIfEqual は、キーに置いてある値が、渡した値のどれかと同じときだけ、キーを消すスクリプトである。
// KEYS[1] にキー、ARGV に比べる値を1つ以上渡す。消せたら 1、消さなかったら 0 を返す。
// 同じ値を、Redis に置かれうる形ごとに渡せるように、比べる値を1つ以上受け取る。
var ConsumeIfEqual = redis.NewScript(consumeIfEqualSource)
