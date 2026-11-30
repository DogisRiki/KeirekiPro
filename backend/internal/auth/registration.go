package auth

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
)

// このファイルは、登録の途中の記録を Redis に置いて読む。
// 登録の途中の記録を、JSON にして pending-registration:<ID> に置き、
// メールアドレスごとの集合 pending-registration:email:<メールアドレス> に、記録の ID を足す。
// 記録は encoding/json で読み、読めない記録と、ID の無い記録は、無い記録として扱う。

const (
	registrationKeyPrefix      = "pending-registration:"
	registrationEmailKeyPrefix = "pending-registration:email:"
	// registrationLifetime は、登録の途中の記録の有効な時間である。登録の確認のリンクの有効な時間と同じにする。
	registrationLifetime = 24 * time.Hour
	// maxPendingRegistrations は、メールアドレスで読む登録の途中の記録の数の上限である。
	maxPendingRegistrations = 5
)

// pendingRegistration は、登録の途中の記録である。
// null の項目と無い項目は、ゼロの値で持つ。CreatedAt のゼロの値は、作った日時が無いことを表し、JSON に書かない。
type pendingRegistration struct {
	ID           uuid.UUID `json:"id"`
	Email        string    `json:"email"`
	PasswordHash string    `json:"passwordHash"`
	Username     string    `json:"username"`
	CreatedAt    time.Time `json:"createdAt,omitzero"`
}

// savePendingRegistration は、記録を置き、メールアドレスの集合に記録の ID を足して、
// どちらにも有効な時間 ttl を付ける。同じ ID の記録があれば上書きする。
func (s *Service) savePendingRegistration(ctx context.Context, r pendingRegistration, ttl time.Duration) error {
	if err := s.setRecord(ctx, registrationKeyPrefix+r.ID.String(), r, ttl); err != nil {
		return err
	}
	return s.saddText(ctx, registrationEmailKeyPrefix+r.Email, ttl, r.ID.String())
}

// findPendingRegistration は、ID の記録を読む。
// 記録が無いとき、記録を JSON として読めないとき、記録に ID が無いときは、見つからないとする。
// 作った日時は、世界標準時に直して持つ。
func (s *Service) findPendingRegistration(ctx context.Context, id uuid.UUID) (pendingRegistration, bool, error) {
	text, ok, err := s.getText(ctx, registrationKeyPrefix+id.String())
	if err != nil || !ok {
		return pendingRegistration{}, false, err
	}
	var r pendingRegistration
	if json.Unmarshal([]byte(text), &r) != nil || r.ID == uuid.Nil {
		return pendingRegistration{}, false, nil
	}
	r.CreatedAt = r.CreatedAt.UTC()
	return r, true, nil
}

// findPendingRegistrationsByEmail は、メールアドレスの集合の記録をすべて読み、作った日時の新しい順に並べて、
// 先頭の limit 件を返す。作った日時の無い記録は、最も古い記録として並べる。
// 記録が無い ID(有効な時間で消えた記録と、読めない記録)は、集合から取り除く。
// 集合の要素が UUID でないときは、誤りを返す。
func (s *Service) findPendingRegistrationsByEmail(ctx context.Context, email string, limit int) ([]pendingRegistration, error) {
	emailKey := registrationEmailKeyPrefix + email
	members, err := s.deps.Redis.SMembers(ctx, emailKey).Result()
	if err != nil {
		return nil, fmt.Errorf("auth: Redis の集合を読めない: %w", err)
	}
	found := []pendingRegistration{}
	for _, m := range members {
		id, err := uuid.Parse(m)
		if err != nil {
			return nil, errors.New("auth: 登録の途中の記録の集合の要素が UUID でない")
		}
		r, ok, err := s.findPendingRegistration(ctx, id)
		if err != nil {
			return nil, err
		}
		if !ok {
			if err := s.sremText(ctx, emailKey, m); err != nil {
				return nil, err
			}
			continue
		}
		found = append(found, r)
	}
	slices.SortStableFunc(found, func(a, b pendingRegistration) int { return b.CreatedAt.Compare(a.CreatedAt) })
	return found[:min(limit, len(found))], nil
}

// extendPendingRegistration は、ID の記録を読み、読めたときだけ、
// 記録とメールアドレスの集合の有効な時間を ttl に置き直す。
func (s *Service) extendPendingRegistration(ctx context.Context, id uuid.UUID, ttl time.Duration) error {
	if err := checkTTL(ttl); err != nil {
		return err
	}
	r, ok, err := s.findPendingRegistration(ctx, id)
	if err != nil || !ok {
		return err
	}
	for _, key := range []string{registrationKeyPrefix + id.String(), registrationEmailKeyPrefix + r.Email} {
		if err := s.deps.Redis.Expire(ctx, key, ttl).Err(); err != nil {
			return fmt.Errorf("auth: 登録の途中の記録の有効な時間を置き直せない: %w", err)
		}
	}
	return nil
}

// deletePendingRegistration は、記録を消し、メールアドレスの集合から記録の ID を除く。
func (s *Service) deletePendingRegistration(ctx context.Context, r pendingRegistration) error {
	if err := s.deleteKey(ctx, registrationKeyPrefix+r.ID.String()); err != nil {
		return err
	}
	return s.sremText(ctx, registrationEmailKeyPrefix+r.Email, r.ID.String())
}
