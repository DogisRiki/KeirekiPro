package auth

import (
	"maps"
	"slices"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// newRedisService は、テストの Valkey につなぐ Service と、Redis に直に読み書きするクライアントを作る。
func newRedisService(t *testing.T) (*Service, redis.UniversalClient) {
	t.Helper()
	client := redisstore.New(redisstore.Options{Addr: testRedisAddr})
	t.Cleanup(func() { _ = client.Close() })
	return New(Deps{Redis: client}), client
}

// assertTTLWithinMinute は、キーの有効な時間が0より長く1分以下であることを確かめる。
func assertTTLWithinMinute(t *testing.T, client redis.UniversalClient, key string) {
	t.Helper()
	if ttl := client.TTL(t.Context(), key).Val(); ttl <= 0 || ttl > time.Minute {
		t.Errorf("有効な時間 = %v, want 0 より長く1分以下", ttl)
	}
}

// TestRedisValues は、redisvalues.go の関数が、文字列を文字列のまま、記録を JSON にして置き、
// 置いた値をそのまま読むことを確かめる。
func TestRedisValues(t *testing.T) {
	s, client := newRedisService(t)
	ctx := t.Context()

	t.Run("setText は文字列をそのまま置き、getText はそのまま読む", func(t *testing.T) {
		const key = "redisvalues:text"
		const value = `"引用符"と<&>と日本語😀`
		if err := s.setText(ctx, key, value, time.Minute); err != nil {
			t.Fatalf("setText: %v", err)
		}
		if got := client.Get(ctx, key).Val(); got != value {
			t.Errorf("置いた値 = %q, want %q", got, value)
		}
		assertTTLWithinMinute(t, client, key)
		got, ok, err := s.getText(ctx, key)
		if err != nil || !ok || got != value {
			t.Errorf("getText = %q, %v, %v, want %q, true, nil", got, ok, err, value)
		}
	})

	t.Run("getText はキーが無いとき偽を返す", func(t *testing.T) {
		got, ok, err := s.getText(ctx, "redisvalues:text:missing")
		if err != nil || ok || got != "" {
			t.Errorf("getText = %q, %v, %v, want \"\", false, nil", got, ok, err)
		}
	})

	t.Run("setRecord は記録を JSON にして置く", func(t *testing.T) {
		const key = "redisvalues:record"
		rec := struct {
			UserID   string `json:"userId"`
			Attempts int    `json:"attempts"`
		}{UserID: "u-1", Attempts: 2}
		if err := s.setRecord(ctx, key, rec, time.Minute); err != nil {
			t.Fatalf("setRecord: %v", err)
		}
		if got, want := client.Get(ctx, key).Val(), `{"userId":"u-1","attempts":2}`; got != want {
			t.Errorf("置いた値 = %q, want %q", got, want)
		}
		assertTTLWithinMinute(t, client, key)
	})

	t.Run("setTextNX は無いときだけ置く", func(t *testing.T) {
		const key = "redisvalues:nx"
		ok, err := s.setTextNX(ctx, key, "1", time.Minute)
		if err != nil || !ok {
			t.Fatalf("1回目の setTextNX = %v, %v, want true, nil", ok, err)
		}
		ok, err = s.setTextNX(ctx, key, "2", time.Minute)
		if err != nil || ok {
			t.Fatalf("2回目の setTextNX = %v, %v, want false, nil", ok, err)
		}
		if got := client.Get(ctx, key).Val(); got != "1" {
			t.Errorf("置いた値 = %q, want %q", got, "1")
		}
		assertTTLWithinMinute(t, client, key)
	})

	t.Run("hsetText と hgetallText", func(t *testing.T) {
		const key = "redisvalues:hash"
		fields := map[string]string{"userId": "u-1", "roles": "ADMIN,USER", "tokenVersion": "0", "note": `"<&>"`}
		if err := s.hsetText(ctx, key, fields, time.Minute); err != nil {
			t.Fatalf("hsetText: %v", err)
		}
		if raw := client.HGetAll(ctx, key).Val(); !maps.Equal(raw, fields) {
			t.Errorf("置いた項目 = %q, want %q", raw, fields)
		}
		assertTTLWithinMinute(t, client, key)
		got, err := s.hgetallText(ctx, key)
		if err != nil || !maps.Equal(got, fields) {
			t.Errorf("hgetallText = %q, %v, want %q, nil", got, err, fields)
		}
	})

	t.Run("hgetallText はキーが無いとき空の束を返す", func(t *testing.T) {
		got, err := s.hgetallText(ctx, "redisvalues:hash:missing")
		if err != nil || got == nil || len(got) != 0 {
			t.Errorf("hgetallText = %v, %v, want 空の束, nil", got, err)
		}
	})

	t.Run("saddText と sremText", func(t *testing.T) {
		const key = "redisvalues:set-members"
		if err := s.saddText(ctx, key, time.Minute, "id-1", "id-2", "id-3"); err != nil {
			t.Fatalf("saddText: %v", err)
		}
		raw := client.SMembers(ctx, key).Val()
		slices.Sort(raw)
		if want := []string{"id-1", "id-2", "id-3"}; !slices.Equal(raw, want) {
			t.Errorf("置いた要素 = %q, want %q", raw, want)
		}
		assertTTLWithinMinute(t, client, key)

		if err := s.sremText(ctx, key, "id-1", "id-3"); err != nil {
			t.Fatalf("sremText: %v", err)
		}
		if got, want := client.SMembers(ctx, key).Val(), []string{"id-2"}; !slices.Equal(got, want) {
			t.Errorf("残った要素 = %q, want %q", got, want)
		}
	})

	t.Run("consumeTextIfEqual は同じ値のときだけ消す", func(t *testing.T) {
		const key = "redisvalues:consume"
		if err := client.Set(ctx, key, "jti-1", time.Minute).Err(); err != nil {
			t.Fatalf("SET: %v", err)
		}
		ok, err := s.consumeTextIfEqual(ctx, key, "jti-2")
		if err != nil || ok {
			t.Fatalf("違う値の consumeTextIfEqual = %v, %v, want false, nil", ok, err)
		}
		if n := client.Exists(ctx, key).Val(); n != 1 {
			t.Fatal("違う値なのにキーが消えた")
		}
		ok, err = s.consumeTextIfEqual(ctx, key, "jti-1")
		if err != nil || !ok {
			t.Fatalf("同じ値の consumeTextIfEqual = %v, %v, want true, nil", ok, err)
		}
		if n := client.Exists(ctx, key).Val(); n != 0 {
			t.Error("同じ値なのにキーが残った")
		}
	})
}

// TestRedisValues_EncodeError は、JSON にできない記録を渡したとき、setRecord が Redis に書かずに誤りを返すことを確かめる。
func TestRedisValues_EncodeError(t *testing.T) {
	s, client := newRedisService(t)
	ctx := t.Context()
	const key = "redisvalues:encode-error"

	if err := s.setRecord(ctx, key, make(chan int), time.Minute); err == nil {
		t.Error("setRecord が誤りを返さない")
	}
	if n := client.Exists(ctx, key).Val(); n != 0 {
		t.Error("誤りを返したのに、キーが置かれた")
	}
}

// TestRedisValues_RedisError は、Redis に届かないとき、どの関数も誤りを返すことを確かめる。
func TestRedisValues_RedisError(t *testing.T) {
	client := redisstore.New(redisstore.Options{Addr: testRedisAddr})
	if err := client.Close(); err != nil {
		t.Fatalf("Close: %v", err)
	}
	s := New(Deps{Redis: client})
	ctx := t.Context()
	const key = "redisvalues:redis-error"

	if err := s.setText(ctx, key, "v", time.Minute); err == nil {
		t.Error("setText が誤りを返さない")
	}
	if _, err := s.setTextNX(ctx, key, "v", time.Minute); err == nil {
		t.Error("setTextNX が誤りを返さない")
	}
	if err := s.setRecord(ctx, key, "v", time.Minute); err == nil {
		t.Error("setRecord が誤りを返さない")
	}
	if _, _, err := s.getText(ctx, key); err == nil {
		t.Error("getText が誤りを返さない")
	}
	if err := s.hsetText(ctx, key, map[string]string{"f": "v"}, time.Minute); err == nil {
		t.Error("hsetText が誤りを返さない")
	}
	if _, err := s.hgetallText(ctx, key); err == nil {
		t.Error("hgetallText が誤りを返さない")
	}
	if err := s.saddText(ctx, key, time.Minute, "v"); err == nil {
		t.Error("saddText が誤りを返さない")
	}
	if err := s.sremText(ctx, key, "v"); err == nil {
		t.Error("sremText が誤りを返さない")
	}
	if _, err := s.consumeTextIfEqual(ctx, key, "v"); err == nil {
		t.Error("consumeTextIfEqual が誤りを返さない")
	}
}

// TestRedisValues_RejectsNonPositiveTTL は、値を置く関数に0以下の有効な時間を渡したとき、
// Redis に書かずに誤りを返すことを確かめる。0以下の時間で EXPIRE を送ると、Redis はキーを消すためである。
// また、go-redis の SET は、0 なら有効な時間の無いキーを置き、-1 なら前の有効な時間を残すためである。
func TestRedisValues_RejectsNonPositiveTTL(t *testing.T) {
	s, client := newRedisService(t)
	ctx := t.Context()
	const key = "redisvalues:ttl"

	for _, ttl := range []time.Duration{0, -time.Second, redis.KeepTTL} {
		if err := s.setText(ctx, key, "v", ttl); err == nil {
			t.Errorf("有効な時間 %v の setText が誤りを返さない", ttl)
		}
		if ok, err := s.setTextNX(ctx, key, "v", ttl); err == nil || ok {
			t.Errorf("有効な時間 %v の setTextNX = %v, %v, want false と誤り", ttl, ok, err)
		}
		if err := s.setRecord(ctx, key, "v", ttl); err == nil {
			t.Errorf("有効な時間 %v の setRecord が誤りを返さない", ttl)
		}
		if err := s.hsetText(ctx, key, map[string]string{"f": "v"}, ttl); err == nil {
			t.Errorf("有効な時間 %v の hsetText が誤りを返さない", ttl)
		}
		if err := s.saddText(ctx, key, ttl, "v"); err == nil {
			t.Errorf("有効な時間 %v の saddText が誤りを返さない", ttl)
		}
	}
	if n := client.Exists(ctx, key).Val(); n != 0 {
		t.Error("誤りを返したのに、キーが置かれた")
	}
}
