package announcement

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// composeService は、テストの Postgres とテストのカタログと、今の時刻を testNow に固定した Service を返す。
func composeService() *Service {
	return New(Deps{Pool: testPool, Catalog: testCatalog(), Now: fixedNow(testNow)})
}

// scheduledInput は、testNow の1日後の日本時間 13:00 に予約する、送る手段が両方で送り先が全員の入力を返す。
func scheduledInput() Input {
	at := time.Date(2026, 12, 2, 13, 0, 0, 0, japanZone)
	return Input{
		Channel:  ChannelBoth,
		Purpose:  "service_end",
		Audience: AudienceInput{Type: AudienceAll},
		Mail:     &MailInput{Subject: "メールの件名", Body: "メールの本文", Important: true},
		Notice: &NoticeInput{
			Title: "お知らせの題名", Body: "お知らせの本文",
			DisplayUntil: time.Date(2026, 12, 31, 0, 0, 0, 0, time.UTC),
		},
		ScheduledAt: &at,
	}
}

// getAnnouncement は、送信の行を読む。
func getAnnouncement(t *testing.T, id uuid.UUID) sqlcgen.Announcement {
	t.Helper()
	row, err := sqlcgen.New(testPool).GetAnnouncement(context.Background(), pgtype.UUID{Bytes: id, Valid: true})
	if err != nil {
		t.Fatalf("送信の行を読めません: %v", err)
	}
	return row
}

// selectedUserIDs は、送信の送り先に選んだ利用者の ID を、作った順に読む。
func selectedUserIDs(t *testing.T, id uuid.UUID) []uuid.UUID {
	t.Helper()
	ids, err := sqlcgen.New(testPool).ListAnnouncementSelectedUserIDs(context.Background(), pgtype.UUID{Bytes: id, Valid: true})
	if err != nil {
		t.Fatalf("選んだ利用者を読めません: %v", err)
	}
	return toUUIDs(ids)
}

// setAnnouncement は、送信の行の状態と notice_skipped_expired を書き換える。Dispatcher の代わりに、送り始めた送信を作るために使う。
func setAnnouncement(t *testing.T, id uuid.UUID, status string, skippedExpired bool) {
	t.Helper()
	if _, err := testPool.Exec(context.Background(),
		`UPDATE announcements SET status = $2, notice_skipped_expired = $3 WHERE id = $1`, id, status, skippedExpired); err != nil {
		t.Fatalf("送信の行を書き換えられません: %v", err)
	}
}

// jstTime は、表の時差の無い日時の列の値を、日本の時刻として読む。
func jstTime(ts pgtype.Timestamp) time.Time {
	v := ts.Time
	return time.Date(v.Year(), v.Month(), v.Day(), v.Hour(), v.Minute(), v.Second(), v.Nanosecond(), japanZone)
}

// assertStatusError は、err が状態の番号 status の *Error であることを確かめる。
func assertStatusError(t *testing.T, label string, err error, status int) {
	t.Helper()
	var e *Error
	if !errors.As(err, &e) || e.Status != status {
		t.Errorf("%s の誤り = %v, want 状態の番号 %d の *Error", label, err, status)
	}
}

// 送信を作る処理を確かめる。
func TestCreate(t *testing.T) {
	ctx := context.Background()

	t.Run("scheduledAt を省くと今の時刻で作り、合図を置く", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		svc := composeService()
		in := scheduledInput()
		in.ScheduledAt = nil
		id, err := svc.Create(ctx, admin.ID, in)
		if err != nil {
			t.Fatalf("Create: %v", err)
		}
		row := getAnnouncement(t, id)
		if row.Status != string(StatusScheduled) || !jstTime(row.ScheduledAt).Equal(testNow) || !jstTime(row.CreatedAt).Equal(testNow) {
			t.Errorf("行の状態と予約の日時と作成日時 = %s %v %v, want scheduled と testNow", row.Status, jstTime(row.ScheduledAt), jstTime(row.CreatedAt))
		}
		if uuid.UUID(row.CreatedBy.Bytes) != admin.ID {
			t.Errorf("作った管理者 = %v, want %v", row.CreatedBy, admin.ID)
		}
		if len(svc.wake) != 1 {
			t.Fatalf("合図の数 = %d, want 1", len(svc.wake))
		}
		// Dispatcher がまだ受け取っていない合図があるときは、新しい合図を捨て、待たずに作る。
		if _, err := svc.Create(ctx, admin.ID, in); err != nil {
			t.Fatalf("2回目の Create: %v", err)
		}
		if len(svc.wake) != 1 {
			t.Errorf("2回目のあとの合図の数 = %d, want 1", len(svc.wake))
		}

		scheduled := composeService()
		sid, err := scheduled.Create(ctx, admin.ID, scheduledInput())
		if err != nil {
			t.Fatalf("予約の Create: %v", err)
		}
		if len(scheduled.wake) != 0 {
			t.Errorf("予約のときの合図の数 = %d, want 0", len(scheduled.wake))
		}
		if got := jstTime(getAnnouncement(t, sid).ScheduledAt); !got.Equal(*scheduledInput().ScheduledAt) {
			t.Errorf("予約の日時 = %v, want %v", got, *scheduledInput().ScheduledAt)
		}
	})

	t.Run("選んだ利用者に居ない利用者を含む入力を断る", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		user := makeUser(t, userSpec{})
		in := scheduledInput()
		in.Audience = AudienceInput{Type: AudienceSelected, UserIDs: []uuid.UUID{user.ID, uuid.New()}}
		_, err := composeService().Create(ctx, admin.ID, in)
		var e *Error
		if !errors.As(err, &e) || e.Status != 400 || len(e.Errors["audience.userIds"]) != 1 || len(e.Errors) != 1 {
			t.Fatalf("Create の誤り = %v, want audience.userIds の 400", err)
		}
		var count int
		if err := testPool.QueryRow(ctx, `SELECT count(*) FROM announcements WHERE created_by = $1`, admin.ID).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count != 0 {
			t.Errorf("断った入力の送信の行の数 = %d, want 0", count)
		}
	})

	t.Run("入力の確認に外れた入力を断り、行を作らない", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		in := scheduledInput()
		in.Purpose = "unknown"
		_, err := composeService().Create(ctx, admin.ID, in)
		assertStatusError(t, "Create", err, 400)
		var count int
		if err := testPool.QueryRow(ctx, `SELECT count(*) FROM announcements WHERE created_by = $1`, admin.ID).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count != 0 {
			t.Errorf("断った入力の送信の行の数 = %d, want 0", count)
		}
	})

	t.Run("作った送信の行にテンプレートの ID を残さない", func(t *testing.T) {
		var columns []string
		rows, err := testPool.Query(ctx,
			`SELECT column_name FROM information_schema.columns WHERE table_name = 'announcements' AND column_name LIKE '%template%'`)
		if err != nil {
			t.Fatal(err)
		}
		for rows.Next() {
			var c string
			if err := rows.Scan(&c); err != nil {
				t.Fatal(err)
			}
			columns = append(columns, c)
		}
		rows.Close()
		if len(columns) != 0 {
			t.Errorf("送信の表のテンプレートの列 = %v, want 無し", columns)
		}
		// 件名と本文は、テンプレートでなく入力から行に写す。
		admin := makeUser(t, userSpec{Admin: true})
		id, err := composeService().Create(ctx, admin.ID, scheduledInput())
		if err != nil {
			t.Fatalf("Create: %v", err)
		}
		row := getAnnouncement(t, id)
		if row.MailSubject.String != "メールの件名" || row.MailBody.String != "メールの本文" {
			t.Errorf("行の件名と本文 = %q %q", row.MailSubject.String, row.MailBody.String)
		}
	})

	t.Run("条件と値が送信の行に残る", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		for _, tc := range []struct {
			key, value string
			wantValue  pgtype.Text
		}{
			{testFilterSince, "2026-11-01", pgtype.Text{String: "2026-11-01", Valid: true}},
			{testFilterAdmin, "", pgtype.Text{}},
		} {
			in := scheduledInput()
			in.Audience = AudienceInput{Type: AudienceFilter, FilterKey: tc.key, FilterValue: tc.value}
			id, err := composeService().Create(ctx, admin.ID, in)
			if err != nil {
				t.Fatalf("Create: %v", err)
			}
			row := getAnnouncement(t, id)
			if row.Audience != string(AudienceFilter) || row.FilterKey != (pgtype.Text{String: tc.key, Valid: true}) || row.FilterValue != tc.wantValue {
				t.Errorf("行の決め方と条件と値 = %s %v %v, want filter %s %v", row.Audience, row.FilterKey, row.FilterValue, tc.key, tc.wantValue)
			}
		}
	})

	t.Run("手段で使わない欄を NULL にし、選んだ利用者を重ならずに選んだ順に残す", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		a, b := makeUser(t, userSpec{}), makeUser(t, userSpec{})

		mail := scheduledInput()
		mail.Channel = ChannelMail
		mail.Audience = AudienceInput{Type: AudienceSelected, UserIDs: []uuid.UUID{b.ID, a.ID, b.ID}}
		id, err := composeService().Create(ctx, admin.ID, mail)
		if err != nil {
			t.Fatalf("メールだけの Create: %v", err)
		}
		row := getAnnouncement(t, id)
		if row.Channel != "mail" || row.NoticeTitle.Valid || row.NoticeBody.Valid || row.NoticeDisplayUntil.Valid || row.FilterKey.Valid ||
			row.Important != (pgtype.Bool{Bool: true, Valid: true}) {
			t.Errorf("メールだけの行 = %+v, お知らせと条件の列は NULL、重要は真", row)
		}
		if got := selectedUserIDs(t, id); !slices.Equal(got, []uuid.UUID{b.ID, a.ID}) {
			t.Errorf("選んだ利用者 = %v, want %v", got, []uuid.UUID{b.ID, a.ID})
		}

		undeliverable := mail
		undeliverable.NotifyUndeliverable = true
		id, err = composeService().Create(ctx, admin.ID, undeliverable)
		if err != nil {
			t.Fatalf("notifyUndeliverable の Create: %v", err)
		}
		row = getAnnouncement(t, id)
		if !row.NotifyUndeliverable || row.NoticeTitle.String != "お知らせの題名" || row.NoticeBody.String != "お知らせの本文" ||
			row.NoticeDisplayUntil.Time.Format(time.DateOnly) != "2026-12-31" {
			t.Errorf("notifyUndeliverable の行 = %+v, お知らせの列が入る", row)
		}

		notice := scheduledInput()
		notice.Channel, notice.Mail = ChannelNotice, nil
		id, err = composeService().Create(ctx, admin.ID, notice)
		if err != nil {
			t.Fatalf("お知らせだけの Create: %v", err)
		}
		row = getAnnouncement(t, id)
		if row.MailSubject.Valid || row.MailBody.Valid || row.Important.Valid || row.NoticeTitle.String != "お知らせの題名" {
			t.Errorf("お知らせだけの行 = %+v, メールの列は NULL", row)
		}
	})
}

// 予約を取り消す処理を確かめる。
func TestCancel(t *testing.T) {
	ctx := context.Background()

	t.Run("別の管理者が作った予約を取り消せる", func(t *testing.T) {
		creator, canceller := makeUser(t, userSpec{Admin: true}), makeUser(t, userSpec{Admin: true})
		svc := composeService()
		id, err := svc.Create(ctx, creator.ID, scheduledInput())
		if err != nil {
			t.Fatalf("Create: %v", err)
		}
		if err := svc.Cancel(ctx, canceller.ID, id); err != nil {
			t.Fatalf("Cancel: %v", err)
		}
		row := getAnnouncement(t, id)
		if row.Status != string(StatusCancelled) || uuid.UUID(row.CancelledBy.Bytes) != canceller.ID || !jstTime(row.CancelledAt).Equal(testNow) {
			t.Errorf("取り消した行 = %s %v %v, want cancelled と取り消した管理者と testNow", row.Status, row.CancelledBy, jstTime(row.CancelledAt))
		}
	})

	t.Run("sending の送信の取り消しは 409", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		svc := composeService()
		for _, status := range []string{"sending", "sent"} {
			id, err := svc.Create(ctx, admin.ID, scheduledInput())
			if err != nil {
				t.Fatalf("Create: %v", err)
			}
			setAnnouncement(t, id, status, false)
			assertStatusError(t, status+" の Cancel", svc.Cancel(ctx, admin.ID, id), 409)
			if got := getAnnouncement(t, id); got.Status != status || got.CancelledAt.Valid {
				t.Errorf("断った行 = %s %v, want %s のまま", got.Status, got.CancelledAt, status)
			}
		}
		id, err := svc.Create(ctx, admin.ID, scheduledInput())
		if err != nil {
			t.Fatalf("Create: %v", err)
		}
		if err := svc.Cancel(ctx, admin.ID, id); err != nil {
			t.Fatalf("Cancel: %v", err)
		}
		assertStatusError(t, "取り消した送信の Cancel", svc.Cancel(ctx, admin.ID, id), 409)
		assertStatusError(t, "無い送信の Cancel", svc.Cancel(ctx, admin.ID, uuid.New()), 404)
	})

	t.Run("取り消した予約を読み出すと件名と本文と送り先の決め方が残っている", func(t *testing.T) {
		admin := makeUser(t, userSpec{Admin: true})
		user := makeUser(t, userSpec{})
		svc := composeService()
		in := scheduledInput()
		in.Audience = AudienceInput{Type: AudienceSelected, UserIDs: []uuid.UUID{user.ID}}
		id, err := svc.Create(ctx, admin.ID, in)
		if err != nil {
			t.Fatalf("Create: %v", err)
		}
		if err := svc.Cancel(ctx, admin.ID, id); err != nil {
			t.Fatalf("Cancel: %v", err)
		}
		row := getAnnouncement(t, id)
		if row.PurposeCode != "service_end" || row.MailSubject.String != "メールの件名" || row.MailBody.String != "メールの本文" ||
			!row.Important.Bool || row.NoticeTitle.String != "お知らせの題名" || row.NoticeBody.String != "お知らせの本文" ||
			row.NoticeDisplayUntil.Time.Format(time.DateOnly) != "2026-12-31" || row.Audience != string(AudienceSelected) {
			t.Errorf("取り消した予約の行 = %+v", row)
		}
		if got := selectedUserIDs(t, id); !slices.Equal(got, []uuid.UUID{user.ID}) {
			t.Errorf("取り消した予約の選んだ利用者 = %v, want %v", got, []uuid.UUID{user.ID})
		}
	})
}

// お知らせを取り下げる処理を確かめる。
func TestWithdrawNotice(t *testing.T) {
	ctx := context.Background()

	t.Run("送った送信のお知らせを取り下げ、取り下げ済みと notice_skipped_expired が真の送信は 409", func(t *testing.T) {
		creator, withdrawer := makeUser(t, userSpec{Admin: true}), makeUser(t, userSpec{Admin: true})
		svc := composeService()
		create := func(in Input, status string, skippedExpired bool) uuid.UUID {
			t.Helper()
			id, err := svc.Create(ctx, creator.ID, in)
			if err != nil {
				t.Fatalf("Create: %v", err)
			}
			if status != "scheduled" {
				setAnnouncement(t, id, status, skippedExpired)
			}
			return id
		}

		for _, status := range []string{"sent", "sending"} {
			id := create(scheduledInput(), status, false)
			if err := svc.WithdrawNotice(ctx, withdrawer.ID, id); err != nil {
				t.Fatalf("%s の WithdrawNotice: %v", status, err)
			}
			row := getAnnouncement(t, id)
			if uuid.UUID(row.WithdrawnBy.Bytes) != withdrawer.ID || !jstTime(row.WithdrawnAt).Equal(testNow) || row.Status != status {
				t.Errorf("取り下げた行 = %s %v %v, want 取り下げた管理者と testNow", row.Status, row.WithdrawnBy, jstTime(row.WithdrawnAt))
			}
			assertStatusError(t, "取り下げ済みの WithdrawNotice", svc.WithdrawNotice(ctx, withdrawer.ID, id), 409)
		}

		undeliverable := scheduledInput()
		undeliverable.Channel, undeliverable.NotifyUndeliverable = ChannelMail, true
		if err := svc.WithdrawNotice(ctx, withdrawer.ID, create(undeliverable, "sent", false)); err != nil {
			t.Errorf("メールを送れない人へのお知らせの WithdrawNotice: %v", err)
		}

		mailOnly := scheduledInput()
		mailOnly.Channel, mailOnly.Notice = ChannelMail, nil
		for label, id := range map[string]uuid.UUID{
			"notice_skipped_expired が真": create(scheduledInput(), "sent", true),
			"予約中":                       create(scheduledInput(), "scheduled", false),
			"取り消した":                     create(scheduledInput(), "cancelled", false),
			"お知らせの無いメールだけ":              create(mailOnly, "sent", false),
		} {
			assertStatusError(t, label+"の送信の WithdrawNotice", svc.WithdrawNotice(ctx, withdrawer.ID, id), 409)
			if getAnnouncement(t, id).WithdrawnAt.Valid {
				t.Errorf("%sの送信に取り下げた日時が入った", label)
			}
		}
		assertStatusError(t, "無い送信の WithdrawNotice", svc.WithdrawNotice(ctx, withdrawer.ID, uuid.New()), 404)
	})
}
