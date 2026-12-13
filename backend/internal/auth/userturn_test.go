package auth

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
)

// waitFor は、cond が真になるまで、10秒を限りに待つ。
func waitFor(t *testing.T, what string, cond func() bool) {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for !cond() {
		if time.Now().After(deadline) {
			t.Fatalf("10秒待っても、次のとおりにならない: %s", what)
		}
		time.Sleep(5 * time.Millisecond)
	}
}

// turnMembers は、利用者 id の順番を待つか動いている操作の数を返す。
func turnMembers(turns *UserTurns, id uuid.UUID) int {
	turns.mu.Lock()
	defer turns.mu.Unlock()
	if turn, ok := turns.turns[id]; ok {
		return turn.members
	}
	return 0
}

// TestUserTurns_OneAtATime は、同じ利用者の2つ目の操作が、1つ目が順番を渡すまで待ち、別の利用者の操作は待たず、
// すべて終わると利用者の順番待ちが残らないことを確かめる。
func TestUserTurns_OneAtATime(t *testing.T) {
	turns, id := NewUserTurns(), uuid.New()
	first, err := turns.Wait(t.Context(), id)
	if err != nil {
		t.Fatal(err)
	}

	got := make(chan func(), 1)
	go func() {
		second, err := turns.Wait(t.Context(), id)
		if err != nil {
			t.Errorf("2つ目の操作の順番待ち = %v", err)
		}
		got <- second
	}()
	waitFor(t, "2つ目の操作が順番待ちに入る", func() bool { return turnMembers(turns, id) == 2 })

	ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
	defer cancel()
	other, err := turns.Wait(ctx, uuid.New())
	if err != nil {
		t.Fatalf("別の利用者の操作が待たされた: %v", err)
	}
	other()

	select {
	case <-got:
		t.Fatal("1つ目が終わる前に、2つ目が動いた")
	case <-time.After(50 * time.Millisecond):
	}
	first()
	select {
	case second := <-got:
		second()
	case <-ctx.Done():
		t.Fatal("1つ目が終わっても、2つ目が動かない")
	}
	if n := len(turns.turns); n != 0 {
		t.Errorf("残った順番待ち = %d 人分, want 0", n)
	}
}

// TestUserTurns_Canceled は、待つ間に ctx が終わると、順番を取らずに誤りを返し、あとの操作の順番を妨げないことを確かめる。
func TestUserTurns_Canceled(t *testing.T) {
	turns, id := NewUserTurns(), uuid.New()
	first, err := turns.Wait(t.Context(), id)
	if err != nil {
		t.Fatal(err)
	}
	canceled, cancel := context.WithCancel(t.Context())
	cancel()
	if _, err := turns.Wait(canceled, id); !errors.Is(err, context.Canceled) {
		t.Errorf("打ち切られた順番待ち = %v, want context.Canceled を包む誤り", err)
	}
	if n := turnMembers(turns, id); n != 1 {
		t.Errorf("打ち切られたあとの操作の数 = %d, want 1", n)
	}
	first()
	if n := len(turns.turns); n != 0 {
		t.Errorf("残った順番待ち = %d 人分, want 0", n)
	}
}
