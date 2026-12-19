package announcement

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
)

// eventAt は、SES の結果を当てはめるテストの今の時刻である。
var eventAt = time.Date(2026, 12, 2, 14, 0, 0, 0, japanZone)

// eventConsumer は、時刻 at を返す関数で、テストの Postgres を使う EventConsumer を作る。
func eventConsumer(at time.Time) *EventConsumer {
	return NewEventConsumer(New(Deps{Pool: testPool, Catalog: testCatalog(), Now: fixedNow(at)}))
}

// eventRows は、宛先の行を statuses の数だけ作り、i 件目の行のメールの状態を statuses[i] にして、行の ID を返す。
func eventRows(t *testing.T, statuses ...MailStatus) []uuid.UUID {
	t.Helper()
	users := make([]testUser, len(statuses))
	for i := range users {
		users[i] = makeUser(t, userSpec{})
	}
	_, ids := prepareSend(t, selectedInput(ChannelMail, users...))
	if len(ids) != len(statuses) {
		t.Fatalf("宛先の行 = %d 件, want %d 件", len(ids), len(statuses))
	}
	for i, status := range statuses {
		if _, err := testPool.Exec(t.Context(), "UPDATE announcement_recipients SET mail_status = $1 WHERE id = $2",
			string(status), ids[i]); err != nil {
			t.Fatalf("宛先の行の状態を変えられません: %v", err)
		}
	}
	return ids
}

// sesEventBody は、宛先の行 rowID に送った destination 宛てのメールの、SES の eventType の結果を入れた
// EventBridge のイベントの本文を返す。bounceType が空でなければ、bounce の欄を付ける。
func sesEventBody(t *testing.T, eventType string, rowID uuid.UUID, destination, bounceType string) []byte {
	t.Helper()
	detail := map[string]any{
		"eventType": eventType,
		"mail": map[string]any{
			"timestamp":   "2026-12-02T05:00:00.000Z",
			"source":      "noreply@keirekipro.example",
			"messageId":   "message-" + rowID.String(),
			"destination": []string{destination},
			"tags": map[string][]string{
				"ses:configuration-set": {"keirekipro-config-set"},
				"kp_announcement_id":    {uuid.NewString()},
				recipientTag:            {rowID.String()},
			},
		},
	}
	if bounceType != "" {
		detail["bounce"] = map[string]any{"bounceType": bounceType, "bounceSubType": "General"}
	}
	b, err := json.Marshal(map[string]any{
		"version": "0", "id": uuid.NewString(), "detail-type": "Email " + eventType, "source": "aws.ses", "detail": detail,
	})
	if err != nil {
		t.Fatal(err)
	}
	return b
}

// rowUpdatedAt は、宛先の行 rowID の更新日時を返す。
func rowUpdatedAt(t *testing.T, rowID uuid.UUID) time.Time {
	t.Helper()
	var ts pgtype.Timestamp
	if err := testPool.QueryRow(t.Context(), "SELECT updated_at FROM announcement_recipients WHERE id = $1", rowID).Scan(&ts); err != nil {
		t.Fatalf("宛先の行を読めません: %v", err)
	}
	return jstTime(ts)
}

// suppressions は、メールアドレス email を小文字にした SHA-256 の値の、mail_suppressions の行の数と作成日時を返す。
func suppressions(t *testing.T, email string) (int, time.Time) {
	t.Helper()
	h := sha256.Sum256([]byte(strings.ToLower(email)))
	var n int
	var created pgtype.Timestamp
	if err := testPool.QueryRow(t.Context(), "SELECT count(*), max(created_at) FROM mail_suppressions WHERE email_sha256 = $1",
		h[:]).Scan(&n, &created); err != nil {
		t.Fatalf("届かないメールアドレスの表を読めません: %v", err)
	}
	if !created.Valid {
		return n, time.Time{}
	}
	return n, jstTime(created)
}

// assertApplied は、宛先の行 rowID のメールの状態が want で、更新日時が eventAt であることを確かめる。
func assertApplied(t *testing.T, label string, rowID uuid.UUID, want MailStatus) {
	t.Helper()
	if status, _, _ := mailRow(t, rowID); status != string(want) {
		t.Errorf("%s の行 = %s, want %s", label, status, want)
	}
	if at := rowUpdatedAt(t, rowID); !at.Equal(eventAt) {
		t.Errorf("%s の行の更新日時 = %v, want 当てはめた時刻 %v", label, at, eventAt)
	}
}

func TestEventConsumer_Apply(t *testing.T) {
	c := eventConsumer(eventAt)

	t.Run("Permanent の Bounce で failed になり、小文字にしたメールアドレスの SHA-256 の値が mail_suppressions に入る", func(t *testing.T) {
		rows := eventRows(t, MailPending, MailPending)
		permanent := "Bounce-" + uuid.NewString() + "@Example.COM"
		transient := "transient-" + uuid.NewString() + "@example.com"
		body := sesEventBody(t, "Bounce", rows[0], permanent, "Permanent")
		if err := c.Apply(t.Context(), body); err != nil {
			t.Fatalf("Apply: %v", err)
		}
		assertApplied(t, "Permanent の Bounce の宛先", rows[0], MailFailed)
		if n, created := suppressions(t, permanent); n != 1 || !created.Equal(eventAt) {
			t.Errorf("Permanent の Bounce のメールアドレスの記録 = %d 件 %v, want 小文字にした値が1件と %v", n, created, eventAt)
		}
		// 同じメッセージを2回受け取っても、記録は増えず、誤りにならない。
		if err := eventConsumer(eventAt.Add(time.Hour)).Apply(t.Context(), body); err != nil {
			t.Fatalf("2回目の Apply: %v", err)
		}
		if n, created := suppressions(t, permanent); n != 1 || !created.Equal(eventAt) {
			t.Errorf("2回目のあとの記録 = %d 件 %v, want 1回目の1件のまま", n, created)
		}
		// Transient の Bounce は failed にするが、メールアドレスを記録しない。
		if err := c.Apply(t.Context(), sesEventBody(t, "Bounce", rows[1], transient, "Transient")); err != nil {
			t.Fatalf("Transient の Apply: %v", err)
		}
		assertApplied(t, "Transient の Bounce の宛先", rows[1], MailFailed)
		if n, _ := suppressions(t, transient); n != 0 {
			t.Errorf("Transient の Bounce のメールアドレスの記録 = %d 件, want 0件", n)
		}
	})

	t.Run("Delivery で delivered", func(t *testing.T) {
		rows := eventRows(t, MailPending)
		if err := c.Apply(t.Context(), sesEventBody(t, "Delivery", rows[0], "a@example.com", "")); err != nil {
			t.Fatalf("Apply: %v", err)
		}
		assertApplied(t, "Delivery の宛先", rows[0], MailDelivered)
	})

	t.Run("Reject で failed", func(t *testing.T) {
		rows := eventRows(t, MailSending)
		if err := c.Apply(t.Context(), sesEventBody(t, "Reject", rows[0], "a@example.com", "")); err != nil {
			t.Fatalf("Apply: %v", err)
		}
		assertApplied(t, "Reject の宛先", rows[0], MailFailed)
	})

	t.Run("sending と pending と unknown の行だけを変える", func(t *testing.T) {
		statuses := []MailStatus{MailQueued, MailSending, MailPending, MailUnknown, MailDelivered, MailFailed, MailNotSent}
		want := []MailStatus{MailQueued, MailDelivered, MailDelivered, MailDelivered, MailDelivered, MailFailed, MailNotSent}
		rows := eventRows(t, statuses...)
		before := make([]time.Time, len(rows))
		for i, id := range rows {
			before[i] = rowUpdatedAt(t, id)
		}
		for _, id := range rows {
			if err := c.Apply(t.Context(), sesEventBody(t, "Delivery", id, "a@example.com", "")); err != nil {
				t.Fatalf("Apply: %v", err)
			}
		}
		// 届いた行に、あとから届かなかった結果が来ても変えない。
		if err := c.Apply(t.Context(), sesEventBody(t, "Bounce", rows[4], "a@example.com", "Transient")); err != nil {
			t.Fatalf("Apply: %v", err)
		}
		for i, id := range rows {
			changed := statuses[i] == MailSending || statuses[i] == MailPending || statuses[i] == MailUnknown
			if changed {
				assertApplied(t, string(statuses[i]), id, want[i])
				continue
			}
			if status, _, _ := mailRow(t, id); status != string(want[i]) {
				t.Errorf("%s の行 = %s, want 変えずに %s", statuses[i], status, want[i])
			}
			if at := rowUpdatedAt(t, id); !at.Equal(before[i]) {
				t.Errorf("%s の行の更新日時 = %v, want 変えずに %v", statuses[i], at, before[i])
			}
		}
	})

	t.Run("unknown の行が Delivery で delivered になる", func(t *testing.T) {
		rows := eventRows(t, MailUnknown)
		if err := c.Apply(t.Context(), sesEventBody(t, "Delivery", rows[0], "a@example.com", "")); err != nil {
			t.Fatalf("Apply: %v", err)
		}
		assertApplied(t, "送れたかどうか分からなかった宛先", rows[0], MailDelivered)
	})

	t.Run("読めない本文とタグの無い本文と知らない eventType で Apply が誤りを返し、行が変わらない", func(t *testing.T) {
		rows := eventRows(t, MailPending)
		before := rowUpdatedAt(t, rows[0])
		noTag := sesEventBody(t, "Delivery", rows[0], "a@example.com", "")
		var ev map[string]any
		if err := json.Unmarshal(noTag, &ev); err != nil {
			t.Fatal(err)
		}
		delete(ev["detail"].(map[string]any)["mail"].(map[string]any)["tags"].(map[string]any), recipientTag)
		noTag, _ = json.Marshal(ev)
		notUUID := []byte(strings.ReplaceAll(string(sesEventBody(t, "Delivery", rows[0], "a@example.com", "")), rows[0].String(), "not-a-uuid"))
		bodies := map[string][]byte{
			"JSON として読めない本文":     []byte(`{"detail": {"eventType": "Delivery"`),
			"タグの無い本文":            noTag,
			"タグが UUID でない本文":     notUUID,
			"知らない eventType の本文": sesEventBody(t, "Open", rows[0], "a@example.com", ""),
		}
		for label, body := range bodies {
			if err := c.Apply(t.Context(), body); !errors.Is(err, ErrInvalidEvent) {
				t.Errorf("%s の Apply = %v, want ErrInvalidEvent", label, err)
			}
		}
		if status, _, _ := mailRow(t, rows[0]); status != string(MailPending) {
			t.Errorf("宛先の行 = %s, want 変えずに pending", status)
		}
		if at := rowUpdatedAt(t, rows[0]); !at.Equal(before) {
			t.Errorf("宛先の行の更新日時 = %v, want 変えずに %v", at, before)
		}
	})

	t.Run("当てはめる行が無くても、書き込みに成功すれば誤りを返さない", func(t *testing.T) {
		if err := c.Apply(context.Background(), sesEventBody(t, "Delivery", uuid.New(), "a@example.com", "")); err != nil {
			t.Errorf("Apply = %v, want nil", err)
		}
	})
}
