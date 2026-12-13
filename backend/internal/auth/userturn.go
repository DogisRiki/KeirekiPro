package auth

import (
	"context"
	"fmt"
	"sync"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// このファイルは、同じ利用者の情報を書き換える操作を、1つずつ順に動かす。
// 順番は2段で守る。1段目は、プロセスの中の利用者ごとの順番待ちで、データベースの接続を取る前に待つ。
// 1人の利用者の操作が同時に多く届いても、待つ操作が接続を取らないので、ほかの利用者の操作が接続を使える。
// 2段目は、利用者の行のロックで、別のプロセスの操作とも1つずつにする。

// UserTurns は、利用者ごとの順番待ちである。待つか動いている操作のある利用者だけを持つ。
// 同じ利用者の操作を1つずつ動かす、ほかの機能のパッケージも使う。順番は、1つのプロセスの中だけで守る。
type UserTurns struct {
	mu    sync.Mutex
	turns map[uuid.UUID]*userTurn
}

// userTurn は、1人の利用者の順番である。running に値を入れられた操作だけが動く。
type userTurn struct {
	running chan struct{}
	// members は、待つか動いている操作の数である。0になったら、UserTurns から除く。
	members int
}

// NewUserTurns は、待つ操作の無い、利用者ごとの順番待ちを作る。
func NewUserTurns() *UserTurns {
	return &UserTurns{turns: map[uuid.UUID]*userTurn{}}
}

// Wait は、利用者 id の順番が来るまで待ち、順番を次に渡す関数を返す。
// 待つ間に ctx が終われば、順番を取らずに誤りを返す。
func (t *UserTurns) Wait(ctx context.Context, id uuid.UUID) (func(), error) {
	turn := t.join(id)
	select {
	case turn.running <- struct{}{}:
		return func() {
			<-turn.running
			t.leave(id, turn)
		}, nil
	case <-ctx.Done():
		t.leave(id, turn)
		return nil, fmt.Errorf("auth: 利用者の操作の順番を待つ間に打ち切られた: %w", ctx.Err())
	}
}

func (t *UserTurns) join(id uuid.UUID) *userTurn {
	t.mu.Lock()
	defer t.mu.Unlock()
	turn, ok := t.turns[id]
	if !ok {
		turn = &userTurn{running: make(chan struct{}, 1)}
		t.turns[id] = turn
	}
	turn.members++
	return turn
}

func (t *UserTurns) leave(id uuid.UUID, turn *userTurn) {
	t.mu.Lock()
	defer t.mu.Unlock()
	turn.members--
	if turn.members == 0 {
		delete(t.turns, id)
	}
}

// inUserTransaction は、利用者 id の順番を待ち、利用者の行をロックしてから、fn を1つのトランザクションで動かす。
// fn は、先の操作が書いた結果を読む。利用者が居なければ、行をロックせずに fn を動かすので、fn は、利用者を
// 読んで、居ないときの誤りを返す。fn の中で、同じ利用者の inUserTransaction と invalidateSessions を呼ばない。
// 自分の順番が終わるのを待ち続けるためである。
func (s *Service) inUserTransaction(ctx context.Context, id uuid.UUID, fn func(q *sqlcgen.Queries) error) error {
	done, err := s.turns.Wait(ctx, id)
	if err != nil {
		return err
	}
	defer done()
	return s.inTransaction(ctx, func(q *sqlcgen.Queries) error {
		// ロックと読み取りを別の文にする。ロックを待ったあとの文は、先の操作が確定した行を読むためである。
		if err := q.LockUser(ctx, pgtype.UUID{Bytes: id, Valid: true}); err != nil {
			return fmt.Errorf("auth: 利用者の行をロックできない: %w", err)
		}
		return fn(q)
	})
}
