package announcement

import (
	"context"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
)

// scheduledAt は、scheduledInput の予約の日時である。
var scheduledAt = time.Date(2026, 12, 2, 13, 0, 0, 0, japanZone)

// dispatcherAt は、テストの Postgres とテストのカタログと偽の Mailer を使い、今の時刻を at に固定した Dispatcher を返す。
// テストが終わると、Dispatcher が持つ送る処理のロックを返す。
func dispatcherAt(t *testing.T, at time.Time) (*Dispatcher, *fakeMailer) {
	t.Helper()
	mailer := &fakeMailer{}
	d := NewDispatcher(New(Deps{Pool: testPool, Catalog: testCatalog(), Mailer: mailer, Now: fixedNow(at)}))
	t.Cleanup(d.release)
	return d, mailer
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
		runDispatcher(t, before)
		if row := getAnnouncement(t, id); row.Status != string(StatusScheduled) || row.StartedAt.Valid {
			t.Fatalf("1分前の状態 = %s 送り始めた日時 %v, want scheduled で送り始めていない", row.Status, row.StartedAt)
		}
		if rows := recipientRows(t, id); len(rows) != 0 {
			t.Fatalf("1分前の宛先の行 = %d 件, want 0 件", len(rows))
		}

		at, mailer := dispatcherAt(t, scheduledAt)
		runDispatcher(t, at)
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
		runDispatcher(t, d)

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
		runDispatcher(t, d)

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
		runDispatcher(t, d)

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
		runDispatcher(t, d)
		before := recipientRows(t, id)

		late := makeUser(t, userSpec{Username: "送り始めのあとの利用者", CreatedAt: scheduledAt.Add(time.Minute)})
		again, _ := dispatcherAt(t, scheduledAt.Add(2*time.Minute))
		runDispatcher(t, again)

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
		runDispatcher(t, d)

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
		runDispatcher(t, d)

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
		runDispatcher(t, d)
		if row := getAnnouncement(t, cancelled); row.Status != string(StatusCancelled) || row.StartedAt.Valid || len(recipientRows(t, cancelled)) != 0 {
			t.Errorf("取り消したあとの送信 = %s 送り始めた日時 %v, want cancelled で宛先の行が無い", row.Status, row.StartedAt)
		}
		started := createAnnouncement(t, scheduledInput())
		d2, _ := dispatcherAt(t, scheduledAt)
		runDispatcher(t, d2)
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
			dispatchErr = d3.runOnce(context.Background())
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
		_, rowID := sendingRow(t)
		d, mailer := dispatcherAt(t, testNow)
		runDispatcher(t, d)
		if s := mailStatus(t, rowID); s != string(MailUnknown) {
			t.Errorf("宛先の行 = %s, want unknown", s)
		}
		if n := len(mailer.Sent()); n != 0 {
			t.Errorf("送ったメール = %d 通, want 0 通", n)
		}
	})

	t.Run("ほかの接続がロックを持つあいだは何もせず、ロックが返ると続ける", func(t *testing.T) {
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
		if s := getAnnouncement(t, due).Status; s != string(StatusSending) {
			t.Errorf("ロックが返ったあとの送信 = %s, want sending", s)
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
			Settings: config.Announcement{PollInterval: time.Hour, SendRatePerSecond: 2},
		})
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
		if n := lockHolders(t); n != 0 {
			t.Errorf("止めたあとのロック = %d, want 0", n)
		}
	})

	t.Run("PollInterval ごとに予約の日時を過ぎた送信を送り始める", func(t *testing.T) {
		svc := New(Deps{
			Pool: testPool, Catalog: testCatalog(), Mailer: &fakeMailer{}, Now: fixedNow(scheduledAt),
			Settings: config.Announcement{PollInterval: 50 * time.Millisecond, SendRatePerSecond: 2},
		})
		first := createAnnouncement(t, scheduledInput())
		startRun(t, svc)
		waitStarted(t, "起動の直後の送信", first)

		// 別の Service で作るので、この Dispatcher を起こす合図は置かれない。
		later := createAnnouncement(t, scheduledInput())
		waitStarted(t, "1回目の処理のあとに作った送信", later)
	})
}
