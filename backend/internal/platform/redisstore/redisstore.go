// Package redisstore は、Redis への接続と、Lua のスクリプトを持つ。
// つなぎ先の値は引数で受け取り、設定の部品を読まない。
package redisstore

import (
	"context"
	"crypto/tls"
	"time"

	"github.com/redis/go-redis/v9"
)

// iamConnMaxLifetime は、IAM の認証でつないだ接続を使い回す最大の時間である。
// ElastiCache は、IAM の認証でつないだ接続を、認証から12時間で切る。切れた接続で利用者の操作が失敗しないように、
// 12時間より前に、新しい接続に替える。
const iamConnMaxLifetime = 11 * time.Hour

// TokenSource は、ElastiCache の IAM の認証で、パスワードの代わりに送るトークンを作る。
type TokenSource interface {
	// CacheToken は、キャッシュ cacheName に利用者 userID でつなぐためのトークンを作る。
	CacheToken(ctx context.Context, cacheName, userID string) (string, error)
}

// Options は、Redis のつなぎ先である。
type Options struct {
	// Addr は、ホストとポートを「ホスト:ポート」の形でつないだものである。クラスタの形では、クラスタの入口である。
	Addr     string
	Username string
	Password string
	// CacheName は、IAM の認証でつなぐ ElastiCache のキャッシュの名前である。空なら、Password でつなぐ。
	CacheName string
	// Tokens は、CacheName があるときに、接続を作るたびにトークンを作る部品である。
	Tokens TokenSource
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
	if opts.CacheName != "" {
		// トークンは15分で期限が切れるので、接続を作るたびに新しく作る
		universal.CredentialsProviderContext = func(ctx context.Context) (string, string, error) {
			token, err := opts.Tokens.CacheToken(ctx, opts.CacheName, opts.Username)
			return opts.Username, token, err
		}
		universal.ConnMaxLifetime = iamConnMaxLifetime
	}
	if opts.TLS {
		// ServerName は空にする。TLS の部品は、つなぐ先のホストの名前で証明書を確かめる。
		// クラスタの形では、入口と別のノードにもつなぐためである。
		universal.TLSConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	return redis.NewUniversalClient(universal)
}

// consumeIfEqualSource は、ConsumeIfEqual の Lua のスクリプトである。
const consumeIfEqualSource = `if redis.call('GET', KEYS[1]) == ARGV[1] then
  return redis.call('DEL', KEYS[1])
end
return 0`

// ConsumeIfEqual は、キーに置いてある値が、渡した値と同じときだけ、キーを消すスクリプトである。
// KEYS[1] にキー、ARGV[1] に比べる値を渡す。消せたら 1、消さなかったら 0 を返す。
var ConsumeIfEqual = redis.NewScript(consumeIfEqualSource)

// replaceIfEqualSource は、ReplaceIfEqual の Lua のスクリプトである。
const replaceIfEqualSource = `if redis.call('GET', KEYS[1]) ~= ARGV[1] then
  return 0
end
redis.call('SET', KEYS[1], ARGV[2], 'KEEPTTL')
if redis.call('PTTL', KEYS[1]) < 0 then
  redis.call('PEXPIRE', KEYS[1], ARGV[3])
end
return 1`

// ReplaceIfEqual は、キーに置いてある値が、渡した値と同じときだけ、残りの有効な時間のまま新しい値に置き換えるスクリプトである。
// KEYS[1] にキー、ARGV[1] に比べる値、ARGV[2] に新しい値、ARGV[3] に、キーに有効な時間が無いときに付けるミリ秒を渡す。
// 置き換えたら 1、置き換えなかったら 0 を返す。
var ReplaceIfEqual = redis.NewScript(replaceIfEqualSource)

// countUpToSource は、CountUpTo の Lua のスクリプトである。
const countUpToSource = `local n = tonumber(redis.call('GET', KEYS[1]) or '0')
if n >= tonumber(ARGV[1]) then
  return 0
end
n = redis.call('INCR', KEYS[1])
if n == 1 then
  redis.call('PEXPIRE', KEYS[1], ARGV[2])
end
return n`

// CountUpTo は、キーの回数が上限より少ないときだけ、回数を1つ増やすスクリプトである。有効な時間は、最初に数えたときに付け、
// そのあとは延ばさない。KEYS[1] にキー、ARGV[1] に上限、ARGV[2] に有効な時間のミリ秒を渡す。
// 増やしたあとの回数を返し、上限に達していて増やさなかったら 0 を返す。
var CountUpTo = redis.NewScript(countUpToSource)

// uncountSource は、Uncount の Lua のスクリプトである。
const uncountSource = `local n = tonumber(redis.call('GET', KEYS[1]) or '0')
if n <= 1 then
  redis.call('DEL', KEYS[1])
  return 0
end
return redis.call('DECR', KEYS[1])`

// Uncount は、CountUpTo で増やした回数を1つ戻すスクリプトである。回数が0になるならキーを消し、次に数えるときに
// 有効な時間を付け直せるようにする。KEYS[1] にキーを渡し、戻したあとの回数を返す。
var Uncount = redis.NewScript(uncountSource)

// countInWindowSource は、CountInWindow の Lua のスクリプトである。
const countInWindowSource = `local t = redis.call('TIME')
local now = tonumber(t[1]) * 1000 + math.floor(tonumber(t[2]) / 1000)
redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now - tonumber(ARGV[2]))
if redis.call('ZCARD', KEYS[1]) >= tonumber(ARGV[1]) then
  return 0
end
redis.call('ZADD', KEYS[1], now, ARGV[3])
redis.call('PEXPIRE', KEYS[1], ARGV[2])
return 1`

// CountInWindow は、直前の一定の長さのあいだに数えた数が上限より少ないときだけ、1つ数えるスクリプトである。
// キーは、数えた時刻の順の集合で、時刻は Redis の時計のミリ秒である。数えた1つを戻すときは、ZREM で要素を消す。
// KEYS[1] にキー、ARGV[1] に上限、ARGV[2] に長さのミリ秒、ARGV[3] に、ほかと重ならない要素の名前を渡す。
// 数えたら 1 を、上限に達していて数えなかったら 0 を返す。
var CountInWindow = redis.NewScript(countInWindowSource)
