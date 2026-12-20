package announcement

import (
	"bytes"
	"context"
	"fmt"
	"log/slog"
	"reflect"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

// scheduledAt は、scheduledInput の予約の日時である。
var scheduledAt = time.Date(2026, 12, 2, 13, 0, 0, 0, japanZone)

// testSendRate は、テストの Dispatcher の1秒に送るメールの数である。送る速さを確かめるテストのほかは、間を短くする。
const testSendRate = 1000

// newDispatcher は、部品の束 deps に、テストの Postgres とテストのカタログを入れた Dispatcher を返す。
// 1秒に送るメールの数を決めていなければ testSendRate にする。テストが終わると、Dispatcher が持つ送る処理のロックを返す。
func newDispatcher(t *testing.T, deps Deps) *Dispatcher {
	t.Helper()
	deps.Pool = testPool
	deps.Catalog = testCatalog()
	if deps.Settings.SendRatePerSecond == 0 {
		deps.Settings.SendRatePerSecond = testSendRate
	}
	d := NewDispatcher(New(deps))
	t.Cleanup(d.release)
	return d
}

// dispatcherAt は、偽の Mailer を使い、今の時刻を at に固定した Dispatcher を返す。
func dispatcherAt(t *testing.T, at time.Time) (*Dispatcher, *fakeMailer) {
	t.Helper()
	mailer := &fakeMailer{}
	return newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(at)}), mailer
}

// runDispatcher は、d の送る処理を1回動かし、ロックを返す。誤りがあればテストを止める。
func runDispatcher(t *testing.T, d *Dispatcher) {
	t.Helper()
	err := d.runOnce(t.Context())
	d.release()
	if err != nil {
		t.Fatalf("送る処理: %v", err)
	}
}

// startDueOnly は、d のロックを取り、予約の日時を過ぎた送信を送り始めるだけで、メールを送らない。ロックは返さない。
func startDueOnly(ctx context.Context, d *Dispatcher) error {
	if d.conn == nil {
		got, err := d.acquire(ctx)
		if err != nil || !got {
			return err
		}
	}
	return d.startDue(ctx)
}

// startDispatcher は、d で予約の日時を過ぎた送信を送り始めるだけで、メールを送らずにロックを返す。誤りがあればテストを止める。
func startDispatcher(t *testing.T, d *Dispatcher) {
	t.Helper()
	err := startDueOnly(t.Context(), d)
	d.release()
	if err != nil {
		t.Fatalf("送り始め: %v", err)
	}
}

// clearQueued は、ほかのテストが残した queued と sending の宛先の行を、送信 keep の行を除いて unknown にする。
// 送る処理が、ほかのテストの宛先に送らないようにする。
func clearQueued(t *testing.T, keep ...uuid.UUID) {
	t.Helper()
	if _, err := testPool.Exec(context.Background(), `UPDATE announcement_recipients SET mail_status = 'unknown'
WHERE mail_status IN ('queued', 'sending') AND announcement_id <> ALL($1::uuid[])`, keep); err != nil {
		t.Fatalf("残った宛先の行を unknown にできません: %v", err)
	}
}

// tagOf は、メール m のタグ name の値を返す。無ければ空である。
func tagOf(m Message, name string) string {
	for _, tag := range m.Tags {
		if tag.Name == name {
			return tag.Value
		}
	}
	return ""
}

// sentTo は、msgs のうち、宛先の行 rowID に送ったメールを返す。
func sentTo(msgs []Message, rowID uuid.UUID) []Message {
	var out []Message
	for _, m := range msgs {
		if tagOf(m, "kp_recipient_id") == rowID.String() {
			out = append(out, m)
		}
	}
	return out
}

// dispatchAdmin は、送信を作り、取り消す管理者を作る。
func dispatchAdmin(t *testing.T) uuid.UUID {
	t.Helper()
	return makeUser(t, userSpec{Username: "送る管理者", Admin: true}).ID
}

// createAnnouncement は、今の時刻が testNow の Service で、入力 in の送信を作る。
func createAnnouncement(t *testing.T, in Input) uuid.UUID {
	t.Helper()
	id, err := composeService().Create(t.Context(), dispatchAdmin(t), in)
	if err != nil {
		t.Fatalf("送信を作れません: %v", err)
	}
	return id
}

// recipientRow は、宛先の行の、テストで確かめる列である。
type recipientRow struct {
	// UserID は、宛先の利用者である。退会した利用者は uuid.Nil である。
	UserID       uuid.UUID
	MailStatus   string
	Reason       string
	NoticeTarget bool
}

// recipientRows は、送信 id の宛先の行を、行の ID の順に読む。
func recipientRows(t *testing.T, id uuid.UUID) []recipientRow {
	t.Helper()
	rows, err := testPool.Query(context.Background(), `SELECT user_id, coalesce(mail_status, ''), coalesce(not_sent_reason, ''), notice_target
FROM announcement_recipients WHERE announcement_id = $1 ORDER BY id`, id)
	if err != nil {
		t.Fatalf("宛先の行を読めません: %v", err)
	}
	defer rows.Close()
	var out []recipientRow
	for rows.Next() {
		var r recipientRow
		var userID pgtype.UUID
		if err := rows.Scan(&userID, &r.MailStatus, &r.Reason, &r.NoticeTarget); err != nil {
			t.Fatalf("宛先の行を読めません: %v", err)
		}
		r.UserID = uuid.UUID(userID.Bytes)
		out = append(out, r)
	}
	if err := rows.Err(); err != nil {
		t.Fatalf("宛先の行を読めません: %v", err)
	}
	return out
}

// rowOf は、rows のうち利用者 userID の行を返す。無ければ ok が偽である。
func rowOf(rows []recipientRow, userID uuid.UUID) (recipientRow, bool) {
	i := slices.IndexFunc(rows, func(r recipientRow) bool { return r.UserID == userID })
	if i < 0 {
		return recipientRow{}, false
	}
	return rows[i], true
}

// lockHolders は、送る処理の勧告ロックを持つ接続の数を数える。8バイトの鍵は、上の4バイトが classid、下の4バイトが objid に入る。
func lockHolders(t *testing.T) int {
	t.Helper()
	var n int
	if err := testPool.QueryRow(context.Background(), `SELECT count(*) FROM pg_locks
WHERE locktype = 'advisory' AND granted AND classid = ($1::bigint >> 32)::oid AND objid = ($1::bigint & 4294967295)::oid`,
		int64(4450700002)).Scan(&n); err != nil {
		t.Fatalf("ロックを読めません: %v", err)
	}
	return n
}

// waitStarted は、送信 id が送り始められるまで、最大10秒待つ。
func waitStarted(t *testing.T, label string, id uuid.UUID) {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for time.Now().Before(deadline) {
		if s := getAnnouncement(t, id).Status; s == string(StatusSending) || s == string(StatusSent) {
			return
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatalf("%s が10秒のあいだに送り始められません", label)
}

// 予約の日時を過ぎた送信を送り始める処理を確かめる。
func TestDispatcher_Start(t *testing.T) {
	t.Run("予約の日時の1分前では送り始めず、過ぎたら送り始める", func(t *testing.T) {
		id := createAnnouncement(t, scheduledInput())

		before, _ := dispatcherAt(t, scheduledAt.Add(-time.Minute))
		startDispatcher(t, before)
		if row := getAnnouncement(t, id); row.Status != string(StatusScheduled) || row.StartedAt.Valid {
			t.Fatalf("1分前の状態 = %s 送り始めた日時 %v, want scheduled で送り始めていない", row.Status, row.StartedAt)
		}
		if rows := recipientRows(t, id); len(rows) != 0 {
			t.Fatalf("1分前の宛先の行 = %d 件, want 0 件", len(rows))
		}

		at, mailer := dispatcherAt(t, scheduledAt)
		startDispatcher(t, at)
		row := getAnnouncement(t, id)
		if row.Status != string(StatusSending) || !jstTime(row.StartedAt).Equal(scheduledAt) || row.NoticeSkippedExpired {
			t.Errorf("予約の日時の状態 = %s 送り始めた日時 %v 表示を終える日を過ぎた %v, want sending と %v と偽",
				row.Status, jstTime(row.StartedAt), row.NoticeSkippedExpired, scheduledAt)
		}
		if got, want := len(recipientRows(t, id)), countUsers(t, "TRUE"); got != want {
			t.Errorf("全員宛ての宛先の行 = %d 件, want 利用者の数 %d 件", got, want)
		}
		if n := len(mailer.Sent()); n != 0 {
			t.Errorf("送り始めで送ったメール = %d 通, want 0 通", n)
		}
	})

	t.Run("送り始めに表示を終える日を過ぎていたら notice_skipped_expired が真になり、お知らせの宛先を作らない", func(t *testing.T) {
		u := makeUser(t, userSpec{Username: "表示の期限の利用者"})
		selected := func(channel Channel, until time.Time) uuid.UUID {
			in := selectedInput(channel, u)
			in.Notice.DisplayUntil = until
			return createAnnouncement(t, in)
		}
		// 予約の日は12月2日、送り始めは12月4日の日本時間 0:00 である。
		expiredBoth := selected(ChannelBoth, time.Date(2026, 12, 3, 0, 0, 0, 0, time.UTC))
		expiredNotice := selected(ChannelNotice, time.Date(2026, 12, 3, 0, 0, 0, 0, time.UTC))
		lastDay := selected(ChannelBoth, time.Date(2026, 12, 4, 0, 0, 0, 0, time.UTC))

		d, _ := dispatcherAt(t, time.Date(2026, 12, 4, 0, 0, 0, 0, japanZone))
		startDispatcher(t, d)

		for _, c := range []struct {
			label        string
			id           uuid.UUID
			status       Status
			skipped      bool
			mailStatus   string
			noticeTarget bool
		}{
			{"前の日に表示を終えた両方の送信", expiredBoth, StatusSending, true, string(MailQueued), false},
			{"前の日に表示を終えたお知らせだけの送信", expiredNotice, StatusSent, true, "", false},
			{"今日に表示を終える両方の送信", lastDay, StatusSending, false, string(MailQueued), true},
		} {
			row := getAnnouncement(t, c.id)
			if row.Status != string(c.status) || row.NoticeSkippedExpired != c.skipped {
				t.Errorf("%s の状態 = %s notice_skipped_expired %v, want %s と %v", c.label, row.Status, row.NoticeSkippedExpired, c.status, c.skipped)
			}
			rows := recipientRows(t, c.id)
			want := []recipientRow{{UserID: u.ID, MailStatus: c.mailStatus, NoticeTarget: c.noticeTarget}}
			if !slices.Equal(rows, want) {
				t.Errorf("%s の宛先の行 = %+v, want %+v", c.label, rows, want)
			}
		}
	})

	t.Run("お知らせだけの送信は送り始めと同時に sent になり finished_at が入る", func(t *testing.T) {
		u := makeUser(t, userSpec{Username: "お知らせだけの利用者"})
		id := createAnnouncement(t, selectedInput(ChannelNotice, u))

		d, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, d)

		row := getAnnouncement(t, id)
		if row.Status != string(StatusSent) || !jstTime(row.FinishedAt).Equal(scheduledAt) {
			t.Errorf("状態 = %s 送り終えた日時 %v, want sent と %v", row.Status, jstTime(row.FinishedAt), scheduledAt)
		}
		if rows, want := recipientRows(t, id), []recipientRow{{UserID: u.ID, NoticeTarget: true}}; !slices.Equal(rows, want) {
			t.Errorf("宛先の行 = %+v, want %+v", rows, want)
		}
	})

	t.Run("予約のあとに登録した利用者も送り始めの宛先に入る", func(t *testing.T) {
		id := createAnnouncement(t, scheduledInput())
		late := makeUser(t, userSpec{Username: "予約のあとの利用者", CreatedAt: testNow.Add(time.Hour)})

		d, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, d)

		r, ok := rowOf(recipientRows(t, id), late.ID)
		if want := (recipientRow{UserID: late.ID, MailStatus: string(MailQueued), NoticeTarget: true}); !ok || r != want {
			t.Errorf("予約のあとに登録した利用者の行 = %+v (%v), want %+v", r, ok, want)
		}
	})

	t.Run("送り始めのあとに登録した利用者の宛先の行を作らない", func(t *testing.T) {
		in := scheduledInput()
		in.Channel = ChannelMail
		in.Notice = nil
		id := createAnnouncement(t, in)
		d, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, d)
		before := recipientRows(t, id)

		late := makeUser(t, userSpec{Username: "送り始めのあとの利用者", CreatedAt: scheduledAt.Add(time.Minute)})
		again, _ := dispatcherAt(t, scheduledAt.Add(2*time.Minute))
		startDispatcher(t, again)

		after := recipientRows(t, id)
		if _, ok := rowOf(after, late.ID); ok || len(after) != len(before) {
			t.Errorf("送り始めのあとの宛先の行 = %d 件(あとの利用者の行あり %v), want 送り始めの %d 件のまま", len(after), ok, len(before))
		}
	})

	t.Run("送らない宛先を理由付きの not_sent で作る", func(t *testing.T) {
		normal := makeUser(t, userSpec{Username: "送る利用者"})
		unverified := makeUser(t, userSpec{Username: "確認していない利用者", Unverified: true})
		suppressed := makeUser(t, userSpec{Username: "届かない利用者", Suppressed: true})
		optedOut := makeUser(t, userSpec{Username: "受信を止めた利用者", OptedOut: true})
		gone := makeUser(t, userSpec{Username: "退会する利用者"})
		id := createAnnouncement(t, selectedInput(ChannelBoth, normal, unverified, suppressed, optedOut, gone))
		if _, err := testPool.Exec(t.Context(), "DELETE FROM user_roles WHERE user_id = $1", gone.ID); err != nil {
			t.Fatal(err)
		}
		if _, err := testPool.Exec(t.Context(), "DELETE FROM users WHERE id = $1", gone.ID); err != nil {
			t.Fatal(err)
		}

		d, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, d)

		rows := recipientRows(t, id)
		want := []recipientRow{
			{UserID: normal.ID, MailStatus: string(MailQueued), NoticeTarget: true},
			{UserID: unverified.ID, MailStatus: string(MailNotSent), Reason: string(ReasonNoVerifiedEmail), NoticeTarget: true},
			{UserID: suppressed.ID, MailStatus: string(MailNotSent), Reason: string(ReasonSuppressed), NoticeTarget: true},
			{UserID: optedOut.ID, MailStatus: string(MailNotSent), Reason: string(ReasonOptedOut), NoticeTarget: true},
			{UserID: uuid.Nil, MailStatus: string(MailNotSent), Reason: string(ReasonWithdrawn), NoticeTarget: false},
		}
		if !slices.Equal(rows, want) {
			t.Errorf("宛先の行 = %+v, want %+v", rows, want)
		}
	})

	t.Run("テストのための条件で送り始めの宛先が絞られ、メールとお知らせの両方に効く", func(t *testing.T) {
		admin := makeUser(t, userSpec{Username: "条件に合う管理者", Admin: true})
		other := makeUser(t, userSpec{Username: "条件に合わない利用者"})
		in := scheduledInput()
		in.Audience = AudienceInput{Type: AudienceFilter, FilterKey: testFilterAdmin}
		id := createAnnouncement(t, in)

		d, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, d)

		rows := recipientRows(t, id)
		if got, want := len(rows), countUsers(t, "id IN (SELECT ur.user_id FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.name = 'ADMIN')"); got != want {
			t.Errorf("宛先の行 = %d 件, want 役割 ADMIN の利用者の数 %d 件", got, want)
		}
		if r, ok := rowOf(rows, admin.ID); !ok || r != (recipientRow{UserID: admin.ID, MailStatus: string(MailQueued), NoticeTarget: true}) {
			t.Errorf("条件に合う管理者の行 = %+v (%v), want メールを queued にしお知らせを出す行", r, ok)
		}
		if _, ok := rowOf(rows, other.ID); ok {
			t.Error("条件に合わない利用者の行がある, want 無い")
		}
	})
}

// 予約の取り消しと送り始めが、同じ送信でどちらか一方だけ成り立つことを確かめる。
func TestDispatcher_CancelRace(t *testing.T) {
	t.Run("予約の取り消しと送り始めが同時に起きても、どちらか一方だけが成り立つ", func(t *testing.T) {
		cancelled := createAnnouncement(t, scheduledInput())
		if err := composeService().Cancel(t.Context(), dispatchAdmin(t), cancelled); err != nil {
			t.Fatalf("取り消し: %v", err)
		}
		d, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, d)
		if row := getAnnouncement(t, cancelled); row.Status != string(StatusCancelled) || row.StartedAt.Valid || len(recipientRows(t, cancelled)) != 0 {
			t.Errorf("取り消したあとの送信 = %s 送り始めた日時 %v, want cancelled で宛先の行が無い", row.Status, row.StartedAt)
		}
		started := createAnnouncement(t, scheduledInput())
		d2, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, d2)
		assertStatusError(t, "送り始めたあとの取り消し", composeService().Cancel(t.Context(), dispatchAdmin(t), started), 409)

		const n = 8
		ids := make([]uuid.UUID, n)
		for i := range ids {
			ids[i] = createAnnouncement(t, scheduledInput())
		}
		admin := dispatchAdmin(t)
		d3, _ := dispatcherAt(t, scheduledAt)
		errs := make([]error, n)
		var dispatchErr error
		var wg sync.WaitGroup
		gate := make(chan struct{})
		wg.Go(func() {
			<-gate
			dispatchErr = startDueOnly(context.Background(), d3)
		})
		for i, id := range ids {
			wg.Go(func() {
				<-gate
				errs[i] = composeService().Cancel(context.Background(), admin, id)
			})
		}
		close(gate)
		wg.Wait()
		d3.release()
		if dispatchErr != nil {
			t.Fatalf("送る処理: %v", dispatchErr)
		}
		for i, id := range ids {
			row := getAnnouncement(t, id)
			rows := recipientRows(t, id)
			if errs[i] == nil {
				if row.Status != string(StatusCancelled) || row.StartedAt.Valid || len(rows) != 0 {
					t.Errorf("%d 件目: 取り消せたのに 状態 %s 送り始めた日時 %v 宛先の行 %d 件", i, row.Status, row.StartedAt, len(rows))
				}
				continue
			}
			assertStatusError(t, "送り始めと同時の取り消し", errs[i], 409)
			if row.Status != string(StatusSending) || row.CancelledAt.Valid || len(rows) == 0 {
				t.Errorf("%d 件目: 取り消せなかったのに 状態 %s 取り消した日時 %v 宛先の行 %d 件", i, row.Status, row.CancelledAt, len(rows))
			}
		}
	})
}

// 送る処理の勧告ロックを確かめる。
func TestDispatcher_Lock(t *testing.T) {
	// sendingRow は、送っている途中の送信と、その sending の宛先の行を作り、宛先の行の ID を返す。
	sendingRow := func(t *testing.T) (announcementID, rowID uuid.UUID) {
		t.Helper()
		announcementID = createAnnouncement(t, scheduledInput())
		setAnnouncement(t, announcementID, string(StatusSending), false)
		u := makeUser(t, userSpec{Username: "送っている途中の宛先"})
		rowID = uuid.New()
		if _, err := testPool.Exec(t.Context(), `INSERT INTO announcement_recipients
(id, announcement_id, user_id, mail_status, notice_target, updated_at) VALUES ($1, $2, $3, 'sending', TRUE, $4)`,
			rowID, announcementID, u.ID, testNow); err != nil {
			t.Fatal(err)
		}
		return announcementID, rowID
	}
	mailStatus := func(t *testing.T, rowID uuid.UUID) string {
		t.Helper()
		var s string
		if err := testPool.QueryRow(t.Context(), "SELECT mail_status FROM announcement_recipients WHERE id = $1", rowID).Scan(&s); err != nil {
			t.Fatal(err)
		}
		return s
	}

	t.Run("ロックを取る前から sending の宛先の行は、ロックを取ると unknown になり、Mailer が呼ばれない", func(t *testing.T) {
		clearQueued(t)
		_, rowID := sendingRow(t)
		d, mailer := dispatcherAt(t, testNow)
		runDispatcher(t, d)
		if s := mailStatus(t, rowID); s != string(MailUnknown) {
			t.Errorf("宛先の行 = %s, want unknown", s)
		}
		if n := len(sentTo(mailer.Sent(), rowID)); n != 0 {
			t.Errorf("sending のまま残った宛先に送ったメール = %d 通, want 0 通", n)
		}
	})

	t.Run("ほかの接続がロックを持つあいだは何もせず、ロックが返ると続ける", func(t *testing.T) {
		clearQueued(t)
		_, rowID := sendingRow(t)
		due := createAnnouncement(t, scheduledInput())
		other, err := testPool.Acquire(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		defer func() {
			_, _ = other.Exec(context.Background(), "SELECT pg_advisory_unlock_all()")
			other.Release()
		}()
		if _, err := other.Exec(t.Context(), "SELECT pg_advisory_lock(4450700002)"); err != nil {
			t.Fatal(err)
		}

		d, _ := dispatcherAt(t, scheduledAt)
		runDispatcher(t, d)
		if s := mailStatus(t, rowID); s != string(MailSending) {
			t.Errorf("ロックを取れないときの宛先の行 = %s, want sending のまま", s)
		}
		if s := getAnnouncement(t, due).Status; s != string(StatusScheduled) {
			t.Errorf("ロックを取れないときの送信 = %s, want scheduled のまま", s)
		}

		if _, err := other.Exec(t.Context(), "SELECT pg_advisory_unlock(4450700002)"); err != nil {
			t.Fatal(err)
		}
		runDispatcher(t, d)
		if s := mailStatus(t, rowID); s != string(MailUnknown) {
			t.Errorf("ロックが返ったあとの宛先の行 = %s, want unknown", s)
		}
		if s := getAnnouncement(t, due).Status; s != string(StatusSending) && s != string(StatusSent) {
			t.Errorf("ロックが返ったあとの送信 = %s, want 送り始めた sending か送り終えた sent", s)
		}
	})
}

// 送る処理の繰り返しと、起こす合図と、止めたときのロックの返し方を確かめる。
func TestDispatcher_Run(t *testing.T) {
	// startRun は、svc の Dispatcher を動かし、止める関数を返す。止める関数は、Run が終わるまで待つ。
	startRun := func(t *testing.T, svc *Service) func() {
		t.Helper()
		ctx, cancel := context.WithCancel(context.Background())
		done := make(chan struct{})
		go func() {
			defer close(done)
			NewDispatcher(svc).Run(ctx)
		}()
		stop := func() {
			cancel()
			select {
			case <-done:
			case <-time.After(10 * time.Second):
				t.Fatal("止めてから10秒のあいだに Run が終わりません")
			}
		}
		t.Cleanup(stop)
		return stop
	}

	t.Run("起こす合図で送り始め、止めるとロックを返す", func(t *testing.T) {
		svc := New(Deps{
			Pool: testPool, Catalog: testCatalog(), Mailer: &fakeMailer{}, Now: fixedNow(scheduledAt),
			Settings: config.Announcement{PollInterval: time.Hour, SendRatePerSecond: testSendRate},
		})
		clearQueued(t)
		// 起動の直後の1回目の処理が送り始める送信で、1回目の処理が終わったことを知る。
		first := createAnnouncement(t, scheduledInput())
		stop := startRun(t, svc)
		waitStarted(t, "起動の直後の送信", first)

		in := scheduledInput()
		in.ScheduledAt = nil
		woken, err := svc.Create(t.Context(), dispatchAdmin(t), in)
		if err != nil {
			t.Fatalf("すぐに送る送信を作れません: %v", err)
		}
		waitStarted(t, "すぐに送る送信", woken)
		if n := lockHolders(t); n != 1 {
			t.Errorf("動いているあいだのロック = %d, want 1", n)
		}

		stop()
		// メールを送っている途中で止めると、Dispatcher は接続を閉じてロックを放す。PostgreSQL は、接続が閉じたことに
		// 少し遅れて気づいてロックを放すので、最大5秒待つ。
		n := lockHolders(t)
		for deadline := time.Now().Add(5 * time.Second); n != 0 && time.Now().Before(deadline); n = lockHolders(t) {
			time.Sleep(10 * time.Millisecond)
		}
		if n != 0 {
			t.Errorf("止めたあとのロック = %d, want 0", n)
		}
	})

	t.Run("PollInterval ごとに予約の日時を過ぎた送信を送り始める", func(t *testing.T) {
		svc := New(Deps{
			Pool: testPool, Catalog: testCatalog(), Mailer: &fakeMailer{}, Now: fixedNow(scheduledAt),
			Settings: config.Announcement{PollInterval: 50 * time.Millisecond, SendRatePerSecond: testSendRate},
		})
		clearQueued(t)
		first := createAnnouncement(t, scheduledInput())
		startRun(t, svc)
		waitStarted(t, "起動の直後の送信", first)

		// 別の Service で作るので、この Dispatcher を起こす合図は置かれない。
		later := createAnnouncement(t, scheduledInput())
		waitStarted(t, "1回目の処理のあとに作った送信", later)
	})
}

// prepareSend は、入力 in の送信を作って予約の日時に送り始め、ほかのテストが残した queued の宛先の行を unknown にする。
// 送信の ID と、宛先の行の ID を行の ID の順に返す。
func prepareSend(t *testing.T, in Input) (uuid.UUID, []uuid.UUID) {
	t.Helper()
	id := createAnnouncement(t, in)
	d, _ := dispatcherAt(t, scheduledAt)
	startDispatcher(t, d)
	clearQueued(t, id)
	rows, err := testPool.Query(context.Background(), "SELECT id FROM announcement_recipients WHERE announcement_id = $1 ORDER BY id", id)
	if err != nil {
		t.Fatalf("宛先の行を読めません: %v", err)
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		t.Fatalf("宛先の行を読めません: %v", err)
	}
	return id, ids
}

// mailRow は、宛先の行 rowID のメールの状態と、送らなかった理由と、SES のメッセージの ID を返す。
func mailRow(t *testing.T, rowID uuid.UUID) (status, reason, messageID string) {
	t.Helper()
	if err := testPool.QueryRow(context.Background(), `SELECT coalesce(mail_status, ''), coalesce(not_sent_reason, ''),
coalesce(ses_message_id, '') FROM announcement_recipients WHERE id = $1`, rowID).Scan(&status, &reason, &messageID); err != nil {
		t.Fatalf("宛先の行を読めません: %v", err)
	}
	return status, reason, messageID
}

// userRow は、宛先の行 rowID の利用者を返す。
func userRow(t *testing.T, rowID uuid.UUID) uuid.UUID {
	t.Helper()
	var u pgtype.UUID
	if err := testPool.QueryRow(context.Background(), "SELECT user_id FROM announcement_recipients WHERE id = $1", rowID).Scan(&u); err != nil {
		t.Fatalf("宛先の行を読めません: %v", err)
	}
	return uuid.UUID(u.Bytes)
}

// answerFor は、宛先の行ごとの答え answers を、呼ばれた回ごとに順に返す Mailer の答えを返す。
// 答えを決めていない宛先と、決めた答えを使い切った宛先には、メッセージの ID を返す。
func answerFor(answers map[uuid.UUID][]error) func(Message) (string, error) {
	calls := map[string]int{}
	return func(m Message) (string, error) {
		rowID := tagOf(m, "kp_recipient_id")
		n := calls[rowID]
		calls[rowID]++
		if list := answers[uuid.MustParse(rowID)]; n < len(list) && list[n] != nil {
			return "", list[n]
		}
		return "message-" + rowID, nil
	}
}

// 宛先ごとに1通ずつ送る処理を確かめる。
func TestDispatcher_Send(t *testing.T) {
	const frontendURL = "https://front.example"

	t.Run("宛先ごとに名前を入れた件名と本文で送る", func(t *testing.T) {
		yamada := makeUser(t, userSpec{Username: "山田"})
		sato := makeUser(t, userSpec{Username: "佐藤"})
		noName := makeUser(t, userSpec{Username: "名前を消す利用者"})
		if _, err := testPool.Exec(t.Context(), "UPDATE users SET username = NULL WHERE id = $1", noName.ID); err != nil {
			t.Fatal(err)
		}
		// 名前の無い利用者には、差し込みの項目の代わりの文字「ご利用者」が入る。
		noName.Username = "ご利用者"
		in := selectedInput(ChannelMail, yamada, sato, noName)
		in.Mail.Subject = "{{ユーザー名}}様へのお知らせ"
		in.Mail.Body = "{{ユーザー名}}様\nサービスを終えます。"
		id, rowIDs := prepareSend(t, in)
		mailer := &fakeMailer{}
		d := newDispatcher(t, Deps{
			Mailer: mailer, Now: fixedNow(scheduledAt), FrontendBaseURL: frontendURL,
			Settings: config.Announcement{ConfigurationSetName: "test-config-set"},
		})
		runDispatcher(t, d)

		users := map[uuid.UUID]testUser{yamada.ID: yamada, sato.ID: sato, noName.ID: noName}
		for _, rowID := range rowIDs {
			u := users[userRow(t, rowID)]
			got := sentTo(mailer.Sent(), rowID)
			want := Message{
				To:                   u.Email,
				Subject:              u.Username + "様へのお知らせ",
				Body:                 u.Username + "様\nサービスを終えます。" + MailFooter(false, frontendURL),
				ConfigurationSetName: "test-config-set",
				Tags:                 []Tag{{Name: "kp_announcement_id", Value: id.String()}, {Name: "kp_recipient_id", Value: rowID.String()}},
			}
			if len(got) != 1 || !reflect.DeepEqual(got[0], want) {
				t.Errorf("%s に送ったメール = %+v, want 1通の %+v", u.Username, got, want)
			}
			if status, _, messageID := mailRow(t, rowID); status != string(MailPending) || !strings.HasPrefix(messageID, "message-") {
				t.Errorf("%s の宛先の行 = %s メッセージの ID %q, want pending と Mailer が返した ID", u.Username, status, messageID)
			}
		}
	})

	t.Run("選んだ利用者が送る前に退会していたら withdrawn の not_sent", func(t *testing.T) {
		gone := makeUser(t, userSpec{Username: "送る前に退会する利用者"})
		stay := makeUser(t, userSpec{Username: "退会しない利用者"})
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, gone, stay))
		goneRow := rowIDs[slices.IndexFunc(rowIDs, func(r uuid.UUID) bool { return userRow(t, r) == gone.ID })]
		if _, err := testPool.Exec(t.Context(), "DELETE FROM user_roles WHERE user_id = $1", gone.ID); err != nil {
			t.Fatal(err)
		}
		if _, err := testPool.Exec(t.Context(), "DELETE FROM users WHERE id = $1", gone.ID); err != nil {
			t.Fatal(err)
		}
		d, mailer := dispatcherAt(t, scheduledAt)
		runDispatcher(t, d)

		if status, reason, _ := mailRow(t, goneRow); status != string(MailNotSent) || reason != string(ReasonWithdrawn) {
			t.Errorf("退会した利用者の行 = %s %s, want not_sent と withdrawn", status, reason)
		}
		if n := len(sentTo(mailer.Sent(), goneRow)); n != 0 {
			t.Errorf("退会した利用者に送ったメール = %d 通, want 0 通", n)
		}
		for _, rowID := range rowIDs {
			if rowID == goneRow {
				continue
			}
			if status, _, _ := mailRow(t, rowID); status != string(MailPending) {
				t.Errorf("退会しない利用者の行 = %s, want pending", status)
			}
		}
	})

	t.Run("送る直前に確認を済ませたメールアドレスが無くなった宛先を no_verified_email の not_sent にし、Mailer を呼ばない", func(t *testing.T) {
		unverified := makeUser(t, userSpec{Username: "確認が外れる利用者"})
		emptied := makeUser(t, userSpec{Username: "メールアドレスが空になる利用者"})
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, unverified, emptied))
		if _, err := testPool.Exec(t.Context(), "UPDATE users SET email_verified_at = NULL WHERE id = $1", unverified.ID); err != nil {
			t.Fatal(err)
		}
		if _, err := testPool.Exec(t.Context(), "UPDATE users SET email = '' WHERE id = $1", emptied.ID); err != nil {
			t.Fatal(err)
		}
		d, mailer := dispatcherAt(t, scheduledAt)
		runDispatcher(t, d)

		for _, rowID := range rowIDs {
			if status, reason, _ := mailRow(t, rowID); status != string(MailNotSent) || reason != string(ReasonNoVerifiedEmail) {
				t.Errorf("宛先の行 = %s %s, want not_sent と no_verified_email", status, reason)
			}
			if n := len(sentTo(mailer.Sent(), rowID)); n != 0 {
				t.Errorf("確認を済ませたメールアドレスが無い宛先に送ったメール = %d 通, want 0 通", n)
			}
		}
	})

	t.Run("重要でない送信では受信を止める文と URL を、重要な送信では受信の設定にかかわらず届く文を、本文の末尾に付けて Mailer に渡す", func(t *testing.T) {
		u := makeUser(t, userSpec{Username: "末尾の文の利用者"})
		normalIn := selectedInput(ChannelMail, u)
		importantIn := selectedInput(ChannelMail, u)
		importantIn.Mail.Important = true
		normalID := createAnnouncement(t, normalIn)
		importantID := createAnnouncement(t, importantIn)
		starter, _ := dispatcherAt(t, scheduledAt)
		startDispatcher(t, starter)
		clearQueued(t, normalID, importantID)
		rowIDOf := func(id uuid.UUID) uuid.UUID {
			t.Helper()
			var rowID uuid.UUID
			if err := testPool.QueryRow(t.Context(), "SELECT id FROM announcement_recipients WHERE announcement_id = $1", id).Scan(&rowID); err != nil {
				t.Fatal(err)
			}
			return rowID
		}
		normalRow, importantRow := rowIDOf(normalID), rowIDOf(importantID)
		mailer := &fakeMailer{}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(scheduledAt), FrontendBaseURL: frontendURL})
		runDispatcher(t, d)

		for _, c := range []struct {
			label  string
			rowID  uuid.UUID
			suffix string
		}{
			{"重要でない送信", normalRow, "\n\n----------------------------------------\nお知らせメールの受信は、ユーザー設定から停止できます。\nhttps://front.example/user\n"},
			{"重要な送信", importantRow, "\n\n----------------------------------------\nこのメールは重要なお知らせのため、メールの受信設定にかかわらずお送りしています。\n"},
		} {
			got := sentTo(mailer.Sent(), c.rowID)
			if len(got) != 1 || got[0].Body != "メールの本文"+c.suffix {
				t.Errorf("%s の本文 = %+v, want %q", c.label, got, "メールの本文"+c.suffix)
			}
		}
	})

	t.Run("残りの無い送信を sent にし finished_at を入れる", func(t *testing.T) {
		u := makeUser(t, userSpec{Username: "送り終える利用者"})
		id, _ := prepareSend(t, selectedInput(ChannelMail, u))
		// 送っている途中で止まり、ロックを取ると unknown になる宛先の行だけを持つ送信も、送り終える。
		interrupted := createAnnouncement(t, selectedInput(ChannelMail, u))
		setAnnouncement(t, interrupted, string(StatusSending), false)
		if _, err := testPool.Exec(t.Context(), `INSERT INTO announcement_recipients
(id, announcement_id, user_id, mail_status, notice_target, updated_at) VALUES ($1, $2, $3, 'sending', FALSE, $4)`,
			uuid.New(), interrupted, u.ID, testNow); err != nil {
			t.Fatal(err)
		}
		if row := getAnnouncement(t, id); row.Status != string(StatusSending) || row.FinishedAt.Valid {
			t.Fatalf("送る前の送信 = %s 送り終えた日時 %v, want sending で送り終えていない", row.Status, row.FinishedAt)
		}
		finishAt := scheduledAt.Add(5 * time.Minute)
		d, _ := dispatcherAt(t, finishAt)
		runDispatcher(t, d)

		for _, c := range []struct {
			label string
			id    uuid.UUID
		}{{"送った送信", id}, {"送っている途中で止まった送信", interrupted}} {
			if row := getAnnouncement(t, c.id); row.Status != string(StatusSent) || !jstTime(row.FinishedAt).Equal(finishAt) {
				t.Errorf("%s = %s 送り終えた日時 %v, want sent と %v", c.label, row.Status, jstTime(row.FinishedAt), finishAt)
			}
		}
	})

	t.Run("SendRatePerSecond を超えない間を空ける", func(t *testing.T) {
		users := make([]testUser, 4)
		for i := range users {
			users[i] = makeUser(t, userSpec{Username: "送る速さの利用者"})
		}
		prepareSend(t, selectedInput(ChannelMail, users...))
		var mu sync.Mutex
		var times []time.Time
		mailer := &fakeMailer{answer: func(m Message) (string, error) {
			mu.Lock()
			defer mu.Unlock()
			times = append(times, time.Now())
			return "message", nil
		}}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(scheduledAt), Settings: config.Announcement{SendRatePerSecond: 20}})
		runDispatcher(t, d)

		if len(times) != len(users) {
			t.Fatalf("送ったメール = %d 通, want %d 通", len(times), len(users))
		}
		for i := 1; i < len(times); i++ {
			if gap := times[i].Sub(times[i-1]); gap < 50*time.Millisecond {
				t.Errorf("%d 通目と %d 通目の間 = %v, want 1秒に20通の 50ms 以上", i, i+1, gap)
			}
		}
	})

	t.Run("速さの上限を返されたら1秒待って同じ宛先に送り直す", func(t *testing.T) {
		u := makeUser(t, userSpec{Username: "送り直す利用者"})
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, u))
		var times []time.Time
		answer := answerFor(map[uuid.UUID][]error{rowIDs[0]: {ErrRateExceeded}})
		mailer := &fakeMailer{answer: func(m Message) (string, error) {
			times = append(times, time.Now())
			return answer(m)
		}}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(scheduledAt)})
		runDispatcher(t, d)

		if n := len(sentTo(mailer.Sent(), rowIDs[0])); n != 2 || len(times) != 2 {
			t.Fatalf("同じ宛先に送ったメール = %d 通, want 送り直しを含めて2通", n)
		}
		if gap := times[1].Sub(times[0]); gap < time.Second {
			t.Errorf("送り直すまでの間 = %v, want 1秒以上", gap)
		}
		if status, _, messageID := mailRow(t, rowIDs[0]); status != string(MailPending) || messageID == "" {
			t.Errorf("送り直した宛先の行 = %s メッセージの ID %q, want pending と ID", status, messageID)
		}
	})

	t.Run("1日の上限で行を queued に戻す", func(t *testing.T) {
		users := []testUser{makeUser(t, userSpec{Username: "1日の上限の利用者"}), makeUser(t, userSpec{Username: "1日の上限の利用者"})}
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, users...))
		now := scheduledAt
		mailer := &fakeMailer{answer: answerFor(map[uuid.UUID][]error{rowIDs[0]: {ErrDailyQuotaExceeded}})}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: func() time.Time { return now }})
		run := func() {
			t.Helper()
			if err := d.runOnce(t.Context()); err != nil {
				t.Fatalf("送る処理: %v", err)
			}
		}
		run()
		for i, rowID := range rowIDs {
			if status, _, _ := mailRow(t, rowID); status != string(MailQueued) {
				t.Errorf("1日の上限のあとの %d 件目の行 = %s, want queued", i, status)
			}
		}
		if n := len(sentTo(mailer.Sent(), rowIDs[1])); n != 0 {
			t.Errorf("1日の上限のあとに次の宛先に送ったメール = %d 通, want 0 通", n)
		}

		now = scheduledAt.Add(59 * time.Minute)
		run()
		if n := len(mailer.Sent()); n != 1 {
			t.Errorf("1時間たつ前に送ったメール = %d 通, want 1日の上限の1通だけ", n)
		}

		now = scheduledAt.Add(time.Hour)
		run()
		for i, rowID := range rowIDs {
			if status, _, _ := mailRow(t, rowID); status != string(MailPending) {
				t.Errorf("1時間たったあとの %d 件目の行 = %s, want pending", i, status)
			}
		}
	})

	t.Run("どの宛先にも送れないを返されたら行を queued に戻し、その回の処理を終える", func(t *testing.T) {
		users := []testUser{makeUser(t, userSpec{Username: "送れない利用者"}), makeUser(t, userSpec{Username: "送れない利用者"})}
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, users...))
		var logs bytes.Buffer
		mailer := &fakeMailer{answer: answerFor(map[uuid.UUID][]error{rowIDs[0]: {fmt.Errorf("%w: configuration set が無い", ErrSendBlocked)}})}
		d := newDispatcher(t, Deps{
			Mailer: mailer, Now: fixedNow(scheduledAt),
			Logger: slog.New(slog.NewJSONHandler(&logs, nil)),
		})
		if err := d.runOnce(t.Context()); err != nil {
			t.Fatalf("送る処理: %v", err)
		}

		for i, rowID := range rowIDs {
			if status, _, _ := mailRow(t, rowID); status != string(MailQueued) {
				t.Errorf("送れないのあとの %d 件目の行 = %s, want queued", i, status)
			}
		}
		if n := len(mailer.Sent()); n != 1 {
			t.Errorf("その回に送ったメール = %d 通, want 送れないを返された1通だけ", n)
		}
		if got := logs.String(); !strings.Contains(got, `"level":"ERROR"`) || !strings.Contains(got, "announcement_send_blocked") {
			t.Errorf("ログ = %q, want announcement_send_blocked の ERROR", got)
		}
		if got := logs.String(); strings.Contains(got, "@example.com") {
			t.Errorf("ログ = %q, want メールアドレスを含まない", got)
		}

		mailer.answer = nil
		runDispatcher(t, d)
		for i, rowID := range rowIDs {
			if status, _, _ := mailRow(t, rowID); status != string(MailPending) {
				t.Errorf("次の回の %d 件目の行 = %s, want pending", i, status)
			}
		}
	})

	t.Run("時間切れと 5xx を返されたら行を unknown にして次の宛先に進む", func(t *testing.T) {
		users := make([]testUser, 3)
		for i := range users {
			users[i] = makeUser(t, userSpec{Username: "結果の分からない利用者"})
		}
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, users...))
		mailer := &fakeMailer{answer: answerFor(map[uuid.UUID][]error{
			rowIDs[0]: {fmt.Errorf("%w: %w", ErrResultUnknown, context.DeadlineExceeded)},
			rowIDs[1]: {fmt.Errorf("%w: 503 Service Unavailable", ErrResultUnknown)},
		})}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(scheduledAt)})
		runDispatcher(t, d)

		for i, want := range []MailStatus{MailUnknown, MailUnknown, MailPending} {
			if status, _, _ := mailRow(t, rowIDs[i]); status != string(want) {
				t.Errorf("%d 件目の行 = %s, want %s", i, status, want)
			}
			if n := len(sentTo(mailer.Sent(), rowIDs[i])); n != 1 {
				t.Errorf("%d 件目に送ったメール = %d 通, want 1通", i, n)
			}
		}
	})

	t.Run("この宛先だけ断られたを返されたら行を failed にする", func(t *testing.T) {
		users := []testUser{makeUser(t, userSpec{Username: "断られる利用者"}), makeUser(t, userSpec{Username: "断られない利用者"})}
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, users...))
		mailer := &fakeMailer{answer: answerFor(map[uuid.UUID][]error{rowIDs[0]: {ErrRecipientRejected}})}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(scheduledAt)})
		runDispatcher(t, d)

		for i, want := range []MailStatus{MailFailed, MailPending} {
			if status, _, _ := mailRow(t, rowIDs[i]); status != string(want) {
				t.Errorf("%d 件目の行 = %s, want %s", i, status, want)
			}
		}
	})

	t.Run("行を pending にする前に結果が届いて delivered か failed になった行を上書きしない", func(t *testing.T) {
		users := []testUser{makeUser(t, userSpec{Username: "先に届く利用者"}), makeUser(t, userSpec{Username: "先に断られる利用者"})}
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, users...))
		early := map[string]MailStatus{rowIDs[0].String(): MailDelivered, rowIDs[1].String(): MailFailed}
		mailer := &fakeMailer{answer: func(m Message) (string, error) {
			rowID := tagOf(m, "kp_recipient_id")
			if _, err := testPool.Exec(context.Background(), "UPDATE announcement_recipients SET mail_status = $2 WHERE id = $1",
				rowID, string(early[rowID])); err != nil {
				return "", err
			}
			return "early-" + rowID, nil
		}}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(scheduledAt)})
		runDispatcher(t, d)

		for _, rowID := range rowIDs {
			want := early[rowID.String()]
			if status, _, messageID := mailRow(t, rowID); status != string(want) || messageID != "early-"+rowID.String() {
				t.Errorf("先に結果が届いた行 = %s メッセージの ID %q, want %s と ID を記録", status, messageID, want)
			}
		}
	})
}

// ロックを引き継いだときと、2つの Dispatcher を同時に動かしたときに、同じ宛先に2回送らないことを確かめる。
func TestDispatcher_SendOnce(t *testing.T) {
	makeUsers := func(t *testing.T, n int) []testUser {
		t.Helper()
		users := make([]testUser, n)
		for i := range users {
			users[i] = makeUser(t, userSpec{Username: "1回だけ送る利用者"})
		}
		return users
	}

	t.Run("ロックを取った接続を pg_terminate_backend で切り、別の Dispatcher がロックを取り直しても、宛先ごとに Mailer が1回だけ呼ばれる", func(t *testing.T) {
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, makeUsers(t, 3)...))
		first := &fakeMailer{}
		first.answer = func(m Message) (string, error) {
			// 1通目を SES が受け取ったあと、行を pending にする前に、ロックを持つ接続を切る。
			if len(first.sent) == 1 {
				if _, err := testPool.Exec(context.Background(), `SELECT pg_terminate_backend(pid) FROM pg_locks
WHERE locktype = 'advisory' AND granted AND classid = ($1::bigint >> 32)::oid AND objid = ($1::bigint & 4294967295)::oid`,
					int64(4450700002)); err != nil {
					return "", err
				}
			}
			return "message-" + tagOf(m, "kp_recipient_id"), nil
		}
		a := newDispatcher(t, Deps{Mailer: first, Now: fixedNow(scheduledAt)})
		if err := a.runOnce(t.Context()); err == nil {
			t.Fatal("接続を切られた Dispatcher の送る処理の誤り = nil, want 行を変えられない誤り")
		}
		if a.conn != nil {
			t.Error("接続を切られた Dispatcher が接続を持ち続けています")
		}

		second := &fakeMailer{}
		b := newDispatcher(t, Deps{Mailer: second, Now: fixedNow(scheduledAt)})
		runDispatcher(t, b)

		sent := append(first.Sent(), second.Sent()...)
		for i, rowID := range rowIDs {
			if n := len(sentTo(sent, rowID)); n != 1 {
				t.Errorf("%d 件目に送ったメール = %d 通, want 1通", i, n)
			}
		}
		if status, _, _ := mailRow(t, rowIDs[0]); status != string(MailUnknown) {
			t.Errorf("接続を切られたときに送っていた行 = %s, want unknown", status)
		}
		for i, rowID := range rowIDs[1:] {
			if status, _, _ := mailRow(t, rowID); status != string(MailPending) {
				t.Errorf("引き継いだ Dispatcher が送った %d 件目の行 = %s, want pending", i+1, status)
			}
		}
	})

	t.Run("2つの Dispatcher を同時に動かしても、宛先ごとに Mailer が1回だけ呼ばれる", func(t *testing.T) {
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, makeUsers(t, 5)...))
		mailers := []*fakeMailer{{}, {}}
		ds := []*Dispatcher{
			newDispatcher(t, Deps{Mailer: mailers[0], Now: fixedNow(scheduledAt)}),
			newDispatcher(t, Deps{Mailer: mailers[1], Now: fixedNow(scheduledAt)}),
		}
		errs := make([]error, len(ds))
		gate := make(chan struct{})
		var wg sync.WaitGroup
		for i, d := range ds {
			wg.Go(func() {
				<-gate
				errs[i] = d.runOnce(context.Background())
			})
		}
		close(gate)
		wg.Wait()
		for i, d := range ds {
			d.release()
			if errs[i] != nil {
				t.Fatalf("%d 番目の送る処理: %v", i, errs[i])
			}
		}

		sent := append(mailers[0].Sent(), mailers[1].Sent()...)
		for i, rowID := range rowIDs {
			if n := len(sentTo(sent, rowID)); n != 1 {
				t.Errorf("%d 件目に送ったメール = %d 通, want 1通", i, n)
			}
			if status, _, _ := mailRow(t, rowID); status != string(MailPending) {
				t.Errorf("%d 件目の行 = %s, want pending", i, status)
			}
		}
	})
}

// 送っている途中の止め方と、送っているあいだの送り始めを確かめる。
func TestDispatcher_RunWhileSending(t *testing.T) {
	t.Run("止める合図を受けても、送っている1通の行を変えてからロックを返す", func(t *testing.T) {
		users := []testUser{makeUser(t, userSpec{Username: "止める利用者"}), makeUser(t, userSpec{Username: "止める利用者"})}
		_, rowIDs := prepareSend(t, selectedInput(ChannelMail, users...))
		ctx, cancel := context.WithCancel(context.Background())
		defer cancel()
		mailer := &fakeMailer{answer: func(m Message) (string, error) {
			// 1通目を送っているあいだに止める合図を出し、SES の答えが遅れて返る。
			cancel()
			time.Sleep(100 * time.Millisecond)
			return "message-" + tagOf(m, "kp_recipient_id"), nil
		}}
		d := newDispatcher(t, Deps{Mailer: mailer, Now: fixedNow(scheduledAt), Settings: config.Announcement{PollInterval: time.Hour}})
		done := make(chan struct{})
		go func() {
			defer close(done)
			d.Run(ctx)
		}()
		select {
		case <-done:
		case <-time.After(10 * time.Second):
			t.Fatal("止めてから10秒のあいだに Run が終わりません")
		}

		if n := len(mailer.Sent()); n != 1 {
			t.Fatalf("送ったメール = %d 通, want 止める合図の前の1通", n)
		}
		if status, _, messageID := mailRow(t, rowIDs[0]); status != string(MailPending) || messageID == "" {
			t.Errorf("送っていた行 = %s メッセージの ID %q, want pending と ID", status, messageID)
		}
		if status, _, _ := mailRow(t, rowIDs[1]); status != string(MailQueued) {
			t.Errorf("まだ送っていない行 = %s, want queued", status)
		}
		if n := lockHolders(t); n != 0 {
			t.Errorf("止めたあとのロック = %d, want 0", n)
		}
	})

	t.Run("メールを送っているあいだも、PollInterval ごとに予約の日時を過ぎた送信を送り始める", func(t *testing.T) {
		users := make([]testUser, 4)
		for i := range users {
			users[i] = makeUser(t, userSpec{Username: "送っている途中の利用者"})
		}
		sending, _ := prepareSend(t, selectedInput(ChannelMail, users...))
		mailer := &fakeMailer{}
		d := newDispatcher(t, Deps{
			Mailer: mailer, Now: fixedNow(scheduledAt),
			Settings: config.Announcement{PollInterval: 50 * time.Millisecond, SendRatePerSecond: 1},
		})
		ctx, cancel := context.WithCancel(context.Background())
		done := make(chan struct{})
		go func() {
			defer close(done)
			d.Run(ctx)
		}()
		defer func() {
			cancel()
			<-done
		}()
		deadline := time.Now().Add(10 * time.Second)
		for len(mailer.Sent()) == 0 && time.Now().Before(deadline) {
			time.Sleep(10 * time.Millisecond)
		}
		if len(mailer.Sent()) == 0 {
			t.Fatal("10秒のあいだに1通目を送りません")
		}

		later := createAnnouncement(t, scheduledInput())
		waitStarted(t, "送っているあいだに予約の日時を過ぎた送信", later)
		queued := 0
		for _, r := range recipientRows(t, sending) {
			if r.MailStatus == string(MailQueued) {
				queued++
			}
		}
		if queued == 0 {
			t.Error("あとの送信を送り始めたときに、前の送信の queued の行が残っていません, want 送っている途中に送り始める")
		}
	})
}
