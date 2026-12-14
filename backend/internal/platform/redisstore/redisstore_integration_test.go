package redisstore

import (
	"context"
	"fmt"
	"os"
	"slices"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
	"github.com/testcontainers/testcontainers-go"
	"github.com/testcontainers/testcontainers-go/wait"
)

// valkeyImage は、開発環境の redis のサービス(docker/redis/Dockerfile)と同じ版の Valkey である。
const valkeyImage = "valkey/valkey:8.0.12-alpine"

// testAddr は、テストの Valkey の「ホスト:ポート」である。
var testAddr string

// TestMain は、テストの全体で1つの Valkey のコンテナを動かす。
// Docker が無いときは、テストを飛ばさずに失敗させる。
func TestMain(m *testing.M) {
	os.Exit(runTests(m))
}

func runTests(m *testing.M) int {
	ctx := context.Background()
	container, err := testcontainers.Run(ctx, valkeyImage,
		testcontainers.WithExposedPorts("6379/tcp"),
		testcontainers.WithWaitStrategy(wait.ForListeningPort("6379/tcp")),
	)
	defer func() {
		if err := testcontainers.TerminateContainer(container); err != nil {
			fmt.Fprintf(os.Stderr, "Valkey のコンテナを止められません: %v\n", err)
		}
	}()
	if err != nil {
		fmt.Fprintf(os.Stderr, "Valkey のコンテナを動かせません: %v\n", err)
		return 1
	}
	testAddr, err = container.PortEndpoint(ctx, "6379/tcp", "")
	if err != nil {
		fmt.Fprintf(os.Stderr, "Valkey のつなぎ先を読めません: %v\n", err)
		return 1
	}
	return m.Run()
}

// TestNew_AuthenticatesNewConnectionWithNewToken は、接続が切れたあとに作る接続で、新しく作ったトークンを送ることを確かめる。
// テストの Valkey は IAM の認証を持たないので、利用者のパスワードを、次に作るトークンに替えて確かめる。
func TestNew_AuthenticatesNewConnectionWithNewToken(t *testing.T) {
	admin := New(Options{Addr: testAddr})
	t.Cleanup(func() { _ = admin.Close() })
	ctx := t.Context()
	const user = "iam-user"
	setToken := func(token string) {
		t.Helper()
		if err := admin.Do(ctx, "ACL", "SETUSER", user, "on", "resetpass", ">"+token, "~*", "+@all").Err(); err != nil {
			t.Fatalf("利用者を置けません: %v", err)
		}
	}
	t.Cleanup(func() { _ = admin.Do(context.WithoutCancel(ctx), "ACL", "DELUSER", user).Err() })

	setToken("token-1")
	client := New(Options{Addr: testAddr, Username: user, CacheName: "cache", Tokens: &fakeTokens{tokens: []string{"token-1", "token-2"}}})
	t.Cleanup(func() { _ = client.Close() })
	if err := client.Ping(ctx).Err(); err != nil {
		t.Fatalf("1つ目のトークンでつなげません: %v", err)
	}

	setToken("token-2")
	if killed, err := admin.Do(ctx, "CLIENT", "KILL", "USER", user).Int(); err != nil || killed != 1 {
		t.Fatalf("切った接続の数 = (%d, %v), want (1, nil)", killed, err)
	}
	if got, err := client.Do(ctx, "ACL", "WHOAMI").Text(); err != nil || got != user {
		t.Errorf("切れたあとの利用者の名前 = (%q, %v), want (%s, nil)", got, err, user)
	}
}

// TestConsumeIfEqual は、キーに置いてある値が、渡した値と同じときだけキーを消して 1 を返し、
// ほかは消さずに 0 を返すことを確かめる。
func TestConsumeIfEqual(t *testing.T) {
	client := New(Options{Addr: testAddr})
	t.Cleanup(func() { _ = client.Close() })
	ctx := t.Context()
	const key = "email-verification:current:user-1"

	tests := []struct {
		name       string
		stored     *string
		compare    string
		wantResult int64
		wantLeft   bool
	}{
		{name: "同じ値なら消して 1 を返す", stored: ptr(`jti-1`), compare: `jti-1`, wantResult: 1, wantLeft: false},
		{name: "違う値なら消さずに 0 を返す", stored: ptr(`jti-1`), compare: `jti-2`, wantResult: 0, wantLeft: true},
		{name: "引用符の有無が違えば消さずに 0 を返す", stored: ptr(`"jti-1"`), compare: `jti-1`, wantResult: 0, wantLeft: true},
		{name: "キーが無ければ 0 を返す", stored: nil, compare: `jti-1`, wantResult: 0, wantLeft: false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if err := client.Del(ctx, key).Err(); err != nil {
				t.Fatalf("キーを消せません: %v", err)
			}
			if tt.stored != nil {
				if err := client.Set(ctx, key, *tt.stored, 0).Err(); err != nil {
					t.Fatalf("値を置けません: %v", err)
				}
			}
			got, err := ConsumeIfEqual.Run(ctx, client, []string{key}, tt.compare).Int64()
			if err != nil {
				t.Fatalf("スクリプトを動かせません: %v", err)
			}
			if got != tt.wantResult {
				t.Errorf("スクリプトの結果 = %d, want %d", got, tt.wantResult)
			}
			left, err := client.Exists(ctx, key).Result()
			if err != nil {
				t.Fatalf("キーがあるかを確かめられません: %v", err)
			}
			if (left == 1) != tt.wantLeft {
				t.Errorf("キーが残っているか = %t, want %t", left == 1, tt.wantLeft)
			}
		})
	}
}

func ptr(s string) *string { return &s }

// TestReplaceIfEqual は、値が渡した値と同じときだけ置き換えて残りの有効な時間を保ち、有効な時間が無ければ
// 渡した時間を付け、キーが無いか値が違えば何も変えないことを確かめる。
func TestReplaceIfEqual(t *testing.T) {
	client := New(Options{Addr: testAddr})
	t.Cleanup(func() { _ = client.Close() })
	ctx := t.Context()
	const key = "replace-if-equal"

	tests := []struct {
		name       string
		stored     string
		ttl        time.Duration
		wantResult int64
		wantValue  string
		wantTTL    time.Duration
	}{
		{name: "同じ値なら有効な時間を保って置き換える", stored: "old", ttl: time.Hour, wantResult: 1, wantValue: "new", wantTTL: time.Hour},
		{name: "有効な時間が無ければ付ける", stored: "old", wantResult: 1, wantValue: "new", wantTTL: time.Minute},
		{name: "違う値なら変えない", stored: "other", ttl: time.Hour, wantValue: "other", wantTTL: time.Hour},
		{name: "キーが無ければ作らない"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if err := client.Del(ctx, key).Err(); err != nil {
				t.Fatal(err)
			}
			if tt.stored != "" {
				if err := client.Set(ctx, key, tt.stored, tt.ttl).Err(); err != nil {
					t.Fatal(err)
				}
			}
			got, err := ReplaceIfEqual.Run(ctx, client, []string{key}, "old", "new", time.Minute.Milliseconds()).Int64()
			if err != nil {
				t.Fatalf("スクリプトを動かせません: %v", err)
			}
			if got != tt.wantResult {
				t.Errorf("スクリプトの結果 = %d, want %d", got, tt.wantResult)
			}
			if v := client.Get(ctx, key).Val(); v != tt.wantValue {
				t.Errorf("値 = %q, want %q", v, tt.wantValue)
			}
			if ttl := max(client.PTTL(ctx, key).Val(), 0); ttl > tt.wantTTL || ttl < tt.wantTTL-10*time.Second {
				t.Errorf("有効な時間 = %v, want %v", ttl, tt.wantTTL)
			}
		})
	}
}

// TestCountUpTo は、CountUpTo が上限まで数えて上限で 0 を返し、有効な時間を最初だけ付けることと、Uncount が
// 回数を1つ戻し、0になるか、キーが無いときは、キーを残さないことを確かめる。
func TestCountUpTo(t *testing.T) {
	client := New(Options{Addr: testAddr})
	t.Cleanup(func() { _ = client.Close() })
	ctx := t.Context()
	const key = "count-up-to"
	count := func(want int64) {
		t.Helper()
		got, err := CountUpTo.Run(ctx, client, []string{key}, 2, time.Hour.Milliseconds()).Int64()
		if err != nil || got != want {
			t.Errorf("CountUpTo = %d, %v, want %d", got, err, want)
		}
	}
	uncount := func(want int64) {
		t.Helper()
		got, err := Uncount.Run(ctx, client, []string{key}).Int64()
		if err != nil || got != want {
			t.Errorf("Uncount = %d, %v, want %d", got, err, want)
		}
	}
	wantTTL := func(want time.Duration) {
		t.Helper()
		if ttl := client.PTTL(ctx, key).Val(); ttl > want || ttl < want-10*time.Second {
			t.Errorf("有効な時間 = %v, want %v", ttl, want)
		}
	}

	count(1)
	wantTTL(time.Hour)
	if err := client.Expire(ctx, key, time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	count(2)
	count(0)
	uncount(1)
	wantTTL(time.Minute)
	count(2)
	uncount(1)
	for range 2 {
		uncount(0)
		if n := client.Exists(ctx, key).Val(); n != 0 {
			t.Error("回数が0なのにキーが残った")
		}
	}
}

// TestCountInWindow は、CountInWindow が、直前の長さのあいだに数えた数が上限に達すると 0 を返して数えず、長さより前に数えた分と、
// ZREM で戻した分を数に入れず、キーに長さと同じ有効な時間を付けることを確かめる。
func TestCountInWindow(t *testing.T) {
	client := New(Options{Addr: testAddr})
	t.Cleanup(func() { _ = client.Close() })
	ctx := t.Context()
	const key = "count-in-window"
	count := func(member string, want int64) {
		t.Helper()
		got, err := CountInWindow.Run(ctx, client, []string{key}, 2, time.Hour.Milliseconds(), member).Int64()
		if err != nil || got != want {
			t.Errorf("CountInWindow(%s) = %d, %v, want %d", member, got, err, want)
		}
	}
	age := func(member string, d time.Duration) {
		t.Helper()
		if err := client.ZAdd(ctx, key, redis.Z{Score: float64(time.Now().Add(-d).UnixMilli()), Member: member}).Err(); err != nil {
			t.Fatal(err)
		}
	}

	count("a", 1)
	if err := client.Expire(ctx, key, time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	count("b", 1)
	if ttl := client.PTTL(ctx, key).Val(); ttl > time.Hour || ttl < time.Hour-10*time.Second {
		t.Errorf("有効な時間 = %v, want 1時間", ttl)
	}
	count("c", 0)
	age("a", 59*time.Minute)
	count("c", 0)
	age("a", 61*time.Minute)
	count("c", 1)
	count("d", 0)
	if err := client.ZRem(ctx, key, "c").Err(); err != nil {
		t.Fatal(err)
	}
	count("d", 1)
	if got := client.ZRange(ctx, key, 0, -1).Val(); !slices.Equal(got, []string{"b", "d"}) {
		t.Errorf("数えた要素 = %v, want [b d]", got)
	}
}
