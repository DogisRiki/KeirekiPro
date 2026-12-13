package auth

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// この節の関数は、Redis に値を書いて読む。
// 文字列の値は、文字列のまま置く。記録は、encoding/json で JSON にして置く。
// 誤りの文には、キーを書かない。キーには、ログインを続けるための値などの秘密が入るためである。

// checkTTL は、値に付ける有効な時間が0より長いかを確かめる。
// 0 以下の時間で EXPIRE を送ると、Redis はキーを消すためである。
// また、go-redis の SET は、0 なら有効な時間の無いキーを置き、redis.KeepTTL(-1)なら前の有効な時間を残すためである。
func checkTTL(ttl time.Duration) error {
	if ttl <= 0 {
		return fmt.Errorf("auth: Redis の値に付ける有効な時間 %v が0以下である", ttl)
	}
	return nil
}

// setText は、文字列の値を、有効な時間を付けて置く。
func (s *Service) setText(ctx context.Context, key, value string, ttl time.Duration) error {
	if err := checkTTL(ttl); err != nil {
		return err
	}
	if err := s.deps.Redis.Set(ctx, key, value, ttl).Err(); err != nil {
		return fmt.Errorf("auth: Redis に値を置けない: %w", err)
	}
	return nil
}

// setTextNX は、キーが無いときだけ、文字列の値を、有効な時間を付けて置く。置けたら真を返す。
func (s *Service) setTextNX(ctx context.Context, key, value string, ttl time.Duration) (bool, error) {
	if err := checkTTL(ttl); err != nil {
		return false, err
	}
	ok, err := s.deps.Redis.SetNX(ctx, key, value, ttl).Result()
	if err != nil {
		return false, fmt.Errorf("auth: Redis に値を置けない: %w", err)
	}
	return ok, nil
}

// setRecord は、記録を JSON にして、有効な時間を付けて置く。
func (s *Service) setRecord(ctx context.Context, key string, v any, ttl time.Duration) error {
	b, err := json.Marshal(v)
	if err != nil {
		return fmt.Errorf("auth: 記録を JSON にできない: %w", err)
	}
	return s.setText(ctx, key, string(b), ttl)
}

// getText は、キーの文字列の値を読む。キーが無いときは偽を返す。
func (s *Service) getText(ctx context.Context, key string) (string, bool, error) {
	text, err := s.deps.Redis.Get(ctx, key).Result()
	if errors.Is(err, redis.Nil) {
		return "", false, nil
	}
	if err != nil {
		return "", false, fmt.Errorf("auth: Redis の値を読めない: %w", err)
	}
	return text, true, nil
}

// hsetText は、ハッシュに項目の値を置き、キーに有効な時間を付ける。
// 項目を置くことと有効な時間を付けることを1つのトランザクションで送り、有効な時間の無いキーを残さない。
func (s *Service) hsetText(ctx context.Context, key string, fields map[string]string, ttl time.Duration) error {
	if err := checkTTL(ttl); err != nil {
		return err
	}
	_, err := s.deps.Redis.TxPipelined(ctx, func(pipe redis.Pipeliner) error {
		pipe.HSet(ctx, key, fields)
		pipe.Expire(ctx, key, ttl)
		return nil
	})
	if err != nil {
		return fmt.Errorf("auth: Redis のハッシュに値を置けない: %w", err)
	}
	return nil
}

// hgetallText は、ハッシュのすべての項目を読み、項目の名前ごとの文字列を返す。キーが無いときは空の束を返す。
func (s *Service) hgetallText(ctx context.Context, key string) (map[string]string, error) {
	fields, err := s.deps.Redis.HGetAll(ctx, key).Result()
	if err != nil {
		return nil, fmt.Errorf("auth: Redis のハッシュを読めない: %w", err)
	}
	return fields, nil
}

// saddText は、集合に要素を足し、キーに有効な時間を付ける。
// 要素を足すことと有効な時間を付けることを1つのトランザクションで送り、有効な時間の無いキーを残さない。
func (s *Service) saddText(ctx context.Context, key string, ttl time.Duration, members ...string) error {
	if err := checkTTL(ttl); err != nil {
		return err
	}
	_, err := s.deps.Redis.TxPipelined(ctx, func(pipe redis.Pipeliner) error {
		pipe.SAdd(ctx, key, toAny(members)...)
		pipe.Expire(ctx, key, ttl)
		return nil
	})
	if err != nil {
		return fmt.Errorf("auth: Redis の集合に要素を足せない: %w", err)
	}
	return nil
}

// sremText は、集合から要素を取り除く。
func (s *Service) sremText(ctx context.Context, key string, members ...string) error {
	if err := s.deps.Redis.SRem(ctx, key, toAny(members)...).Err(); err != nil {
		return fmt.Errorf("auth: Redis の集合から要素を取り除けない: %w", err)
	}
	return nil
}

// toAny は、文字列の並びを、go-redis の命令に渡せる並びにする。
func toAny(texts []string) []any {
	out := make([]any, len(texts))
	for i, text := range texts {
		out[i] = text
	}
	return out
}

// consumeTextIfEqual は、キーの値が text と同じときだけ、キーを消す。消せたら真を返す。
// 比べることと消すことを、1つのスクリプト(redisstore.ConsumeIfEqual)で送る。
func (s *Service) consumeTextIfEqual(ctx context.Context, key, text string) (bool, error) {
	n, err := redisstore.ConsumeIfEqual.Run(ctx, s.deps.Redis, []string{key}, text).Int64()
	if err != nil {
		return false, fmt.Errorf("auth: Redis の値を比べて消せない: %w", err)
	}
	return n == 1, nil
}

// replaceRecordIfEqual は、キーの値が text と同じときだけ、残りの有効な時間のまま、記録 v の JSON に置き換える。
// 置き換えたら真を返す。キーに有効な時間が無いときは、ttl を付ける。
func (s *Service) replaceRecordIfEqual(ctx context.Context, key, text string, v any, ttl time.Duration) (bool, error) {
	if err := checkTTL(ttl); err != nil {
		return false, err
	}
	b, err := json.Marshal(v)
	if err != nil {
		return false, fmt.Errorf("auth: 記録を JSON にできない: %w", err)
	}
	n, err := redisstore.ReplaceIfEqual.Run(ctx, s.deps.Redis, []string{key}, text, string(b), ttl.Milliseconds()).Int64()
	if err != nil {
		return false, fmt.Errorf("auth: Redis の値を比べて置き換えられない: %w", err)
	}
	return n == 1, nil
}

// countUpTo は、キーの回数が limit より少ないときだけ1つ増やし、増やしたあとの回数を返す。limit に達していれば、
// 増やさずに0を返す。有効な時間 ttl は、最初に数えたときだけ付ける。
func (s *Service) countUpTo(ctx context.Context, key string, limit int, ttl time.Duration) (int, error) {
	if err := checkTTL(ttl); err != nil {
		return 0, err
	}
	n, err := redisstore.CountUpTo.Run(ctx, s.deps.Redis, []string{key}, limit, ttl.Milliseconds()).Int()
	if err != nil {
		return 0, fmt.Errorf("auth: Redis の回数を増やせない: %w", err)
	}
	return n, nil
}

// uncount は、countUpTo で増やした回数を1つ戻す。
func (s *Service) uncount(ctx context.Context, key string) error {
	if err := redisstore.Uncount.Run(ctx, s.deps.Redis, []string{key}).Err(); err != nil {
		return fmt.Errorf("auth: Redis の回数を戻せない: %w", err)
	}
	return nil
}
