package announcement

import (
	"context"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// historyAt は、送った記録のテストで送信を作る時刻である。nextHistoryAt で1時間ずつ進める。
// ほかのテストの送信は testNow に作るので、このテストの送信は一覧の先頭に並ぶ。お知らせの表示を終える日は2028年の
// うちに収め、2031年より後を今日にするお知らせのテストに出ないようにする。
var historyAt = time.Date(2028, 1, 1, 10, 0, 0, 0, japanZone)

// nextHistoryAt は、historyAt を1時間進めて返す。
func nextHistoryAt() time.Time {
	historyAt = historyAt.Add(time.Hour)
	return historyAt
}

// historyService は、今の時刻を at に固定した Service を返す。
func historyService(at time.Time) *Service {
	return New(Deps{Pool: testPool, Catalog: testCatalog(), Now: fixedNow(at)})
}

// historyInput は、users を選び、送る手段が channel の、すぐに送る入力を返す。お知らせの表示を終える日は at の30日後である。
func historyInput(at time.Time, channel Channel, users ...testUser) Input {
	in := selectedInput(channel, users...)
	in.ScheduledAt = nil
	if in.Notice != nil {
		in.Notice.DisplayUntil = time.Date(at.Year(), at.Month(), at.Day()+30, 0, 0, 0, 0, time.UTC)
	}
	return in
}

// createAt は、今の時刻が at の Service で、管理者 admin が入力 in の送信を作る。
func createAt(t *testing.T, at time.Time, admin uuid.UUID, in Input) uuid.UUID {
	t.Helper()
	id, err := historyService(at).Create(t.Context(), admin, in)
	if err != nil {
		t.Fatalf("送信を作れません: %v", err)
	}
	return id
}

// scheduleAt は、管理者 admin が、入力 in を at の1日後に予約する。テストが終わると、ほかのテストの送り始めで
// 送らないように取り消す。
func scheduleAt(t *testing.T, at time.Time, admin uuid.UUID, in Input) uuid.UUID {
	t.Helper()
	sendAt := at.Add(24 * time.Hour)
	in.ScheduledAt = &sendAt
	id := createAt(t, at, admin, in)
	t.Cleanup(func() {
		if err := historyService(at).Cancel(context.Background(), admin, id); err != nil {
			t.Errorf("テストの予約を取り消せません: %v", err)
		}
	})
	return id
}

// startAt は、時刻 at で予約の日時を過ぎた送信を送り始め、keep のほかの送信の queued と sending の宛先の行を unknown にする。
func startAt(t *testing.T, at time.Time, keep ...uuid.UUID) {
	t.Helper()
	d, _ := dispatcherAt(t, at)
	startDispatcher(t, d)
	clearQueued(t, keep...)
}

// setMailStatus は、送信 id の利用者 user の宛先の行のメールの結果を status にする。
func setMailStatus(t *testing.T, id uuid.UUID, user testUser, status MailStatus) {
	t.Helper()
	tag, err := testPool.Exec(context.Background(),
		`UPDATE announcement_recipients SET mail_status = $3 WHERE announcement_id = $1 AND user_id = $2`, id, user.ID, string(status))
	if err != nil || tag.RowsAffected() != 1 {
		t.Fatalf("宛先の行のメールの結果を書き換えられません: %v(%d 行)", err, tag.RowsAffected())
	}
}

// deleteUser は、利用者 id を退会させる。
func deleteUser(t *testing.T, id uuid.UUID) {
	t.Helper()
	if _, err := testPool.Exec(context.Background(), "DELETE FROM users WHERE id = $1", id); err != nil {
		t.Fatalf("利用者を退会させられません: %v", err)
	}
}

// announcements は、送信の一覧の0から数えて page 番目の size 件を読む。
func announcements(t *testing.T, page, size int) AnnouncementPage {
	t.Helper()
	p, err := historyService(historyAt).ListAnnouncements(t.Context(), page, size)
	if err != nil {
		t.Fatalf("送信の一覧を読めません: %v", err)
	}
	return p
}

// detail は、送信 id の中身を読む。
func detail(t *testing.T, id uuid.UUID) AnnouncementDetail {
	t.Helper()
	d, err := historyService(historyAt).GetAnnouncement(t.Context(), id)
	if err != nil {
		t.Fatalf("送信の中身を読めません: %v", err)
	}
	return d
}

// recipients は、送信 id の宛先の一覧の0から数えて page 番目の size 件を読む。
func recipients(t *testing.T, id uuid.UUID, page, size int) RecipientPage {
	t.Helper()
	p, err := historyService(historyAt).ListRecipients(t.Context(), id, page, size)
	if err != nil {
		t.Fatalf("送信の宛先を読めません: %v", err)
	}
	return p
}

// historyIDs は、送信の一覧の行の ID を並べる。
func historyIDs(items []AnnouncementSummary) []uuid.UUID {
	out := make([]uuid.UUID, len(items))
	for i, item := range items {
		out[i] = item.ID
	}
	return out
}

// summaryOf は、items のうち送信 id の行を返す。
func summaryOf(t *testing.T, items []AnnouncementSummary, id uuid.UUID) AnnouncementSummary {
	t.Helper()
	i := slices.IndexFunc(items, func(s AnnouncementSummary) bool { return s.ID == id })
	if i < 0 {
		t.Fatalf("一覧に送信 %v がありません", id)
	}
	return items[i]
}

// 送った記録の一覧と中身と宛先の一覧を確かめる。
func TestHistory(t *testing.T) {
	ctx := context.Background()

	t.Run("予約中、送っている途中、送り終えた、取り消した送信を新しい順に返す", func(t *testing.T) {
		admin := makeUser(t, userSpec{Username: "一覧の管理者", Admin: true})
		u := makeUser(t, userSpec{})

		sentAt := nextHistoryAt()
		sent := createAt(t, sentAt, admin.ID, historyInput(sentAt, ChannelNotice, u))
		startAt(t, sentAt)
		sendingAt := nextHistoryAt()
		sending := createAt(t, sendingAt, admin.ID, historyInput(sendingAt, ChannelMail, u))
		startAt(t, sendingAt, sending)
		cancelledAt := nextHistoryAt()
		cancelled := createAt(t, cancelledAt, admin.ID, func() Input {
			in := historyInput(cancelledAt, ChannelMail, u)
			next := cancelledAt.Add(time.Hour)
			in.ScheduledAt = &next
			return in
		}())
		if err := historyService(cancelledAt).Cancel(ctx, admin.ID, cancelled); err != nil {
			t.Fatalf("予約を取り消せません: %v", err)
		}
		scheduledTime := nextHistoryAt()
		scheduled := scheduleAt(t, scheduledTime, admin.ID, historyInput(scheduledTime, ChannelBoth, u))

		got := announcements(t, 0, 4)
		if want := []uuid.UUID{scheduled, cancelled, sending, sent}; !slices.Equal(historyIDs(got.Items), want) {
			t.Fatalf("一覧 = %v, want %v", historyIDs(got.Items), want)
		}
		var total int
		if err := testPool.QueryRow(ctx, "SELECT count(*) FROM announcements").Scan(&total); err != nil {
			t.Fatalf("送信の数を読めません: %v", err)
		}
		if got.Total != total {
			t.Errorf("送信の数 = %d, want %d", got.Total, total)
		}
		wantStatus := []Status{StatusScheduled, StatusCancelled, StatusSending, StatusSent}
		wantStarted := []*time.Time{nil, nil, &sendingAt, &sentAt}
		wantScheduled := []time.Time{scheduledTime.Add(24 * time.Hour), cancelledAt.Add(time.Hour), sendingAt, sentAt}
		for i, item := range got.Items {
			if item.Status != wantStatus[i] || !item.ScheduledAt.Equal(wantScheduled[i]) {
				t.Errorf("%d 件目の状態と予約の日時 = (%s, %v), want (%s, %v)", i+1, item.Status, item.ScheduledAt, wantStatus[i], wantScheduled[i])
			}
			if (item.StartedAt == nil) != (wantStarted[i] == nil) || (item.StartedAt != nil && !item.StartedAt.Equal(*wantStarted[i])) {
				t.Errorf("%d 件目の送り始めた日時 = %v, want %v", i+1, item.StartedAt, wantStarted[i])
			}
			if item.CreatedBy != (AdminRef{Username: "一覧の管理者"}) || item.Purpose.Label != "サービス終了のお知らせ" {
				t.Errorf("%d 件目の作った管理者と用途 = (%+v, %+v), want 一覧の管理者とサービス終了のお知らせ", i+1, item.CreatedBy, item.Purpose)
			}
		}
		wantChannel := []Channel{ChannelBoth, ChannelMail, ChannelMail, ChannelNotice}
		wantTitle := []string{"メールの件名", "メールの件名", "メールの件名", "お知らせの題名"}
		for i, item := range got.Items {
			if item.Channel != wantChannel[i] || item.Title != wantTitle[i] {
				t.Errorf("%d 件目の送る手段と題名 = (%s, %q), want (%s, %q)", i+1, item.Channel, item.Title, wantChannel[i], wantTitle[i])
			}
		}
		for i, item := range got.Items {
			if want := (i == 2); (item.Progress != nil) != want {
				t.Errorf("%d 件目の進み具合 = %+v, want 送っている途中の送信だけに付ける", i+1, item.Progress)
			}
		}

		next := announcements(t, 1, 2)
		if want := []uuid.UUID{sending, sent}; !slices.Equal(historyIDs(next.Items), want) {
			t.Errorf("2ページ目 = %v, want %v", historyIDs(next.Items), want)
		}
	})

	t.Run("別の管理者が作った送信も一覧に出る", func(t *testing.T) {
		first := makeUser(t, userSpec{Username: "管理者A", Admin: true})
		second := makeUser(t, userSpec{Username: "管理者B", Admin: true})
		u := makeUser(t, userSpec{})
		atA := nextHistoryAt()
		byA := scheduleAt(t, atA, first.ID, historyInput(atA, ChannelMail, u))
		atB := nextHistoryAt()
		byB := scheduleAt(t, atB, second.ID, historyInput(atB, ChannelMail, u))

		got := announcements(t, 0, 2)
		if want := []uuid.UUID{byB, byA}; !slices.Equal(historyIDs(got.Items), want) {
			t.Fatalf("一覧 = %v, want %v", historyIDs(got.Items), want)
		}
		if got.Items[0].CreatedBy.Username != "管理者B" || got.Items[1].CreatedBy.Username != "管理者A" {
			t.Errorf("作った管理者 = (%+v, %+v), want 管理者B と管理者A", got.Items[0].CreatedBy, got.Items[1].CreatedBy)
		}
		if d := detail(t, byA); d.CreatedBy.Username != "管理者A" {
			t.Errorf("管理者A の送信の中身の作った管理者 = %+v", d.CreatedBy)
		}
	})

	t.Run("中身に作成者と日時と状態と送る手段と用途と送り先の決め方と文と取り下げた日時を返す", func(t *testing.T) {
		creator := makeUser(t, userSpec{Username: "作った管理者", Admin: true})
		withdrawer := makeUser(t, userSpec{Username: "取り下げた管理者", Admin: true})
		canceller := makeUser(t, userSpec{Username: "取り消した管理者", Admin: true})
		first, second := makeUser(t, userSpec{Username: "選んだ利用者1"}), makeUser(t, userSpec{Username: "選んだ利用者2"})

		at := nextHistoryAt()
		in := historyInput(at, ChannelBoth, second, first)
		in.Mail.Important = true
		id := createAt(t, at, creator.ID, in)
		startAt(t, at, id)
		withdrawnAt := at.Add(30 * time.Minute)
		if err := historyService(withdrawnAt).WithdrawNotice(ctx, withdrawer.ID, id); err != nil {
			t.Fatalf("お知らせを取り下げられません: %v", err)
		}

		d := detail(t, id)
		if d.ID != id || d.Status != StatusSending || d.Channel != ChannelBoth || d.Purpose != (Purpose{Code: "service_end", Label: "サービス終了のお知らせ"}) {
			t.Errorf("中身の ID と状態と送る手段と用途 = (%v, %s, %s, %+v)", d.ID, d.Status, d.Channel, d.Purpose)
		}
		if d.CreatedBy != (AdminRef{Username: "作った管理者"}) || !d.CreatedAt.Equal(at) || !d.ScheduledAt.Equal(at) {
			t.Errorf("作った管理者と日時 = (%+v, %v, %v), want 作った管理者と %v", d.CreatedBy, d.CreatedAt, d.ScheduledAt, at)
		}
		if d.StartedAt == nil || !d.StartedAt.Equal(at) || d.FinishedAt != nil || d.CancelledAt != nil || d.CancelledBy != nil {
			t.Errorf("送り始めた日時と送り終えた日時と取り消し = (%v, %v, %v, %v)", d.StartedAt, d.FinishedAt, d.CancelledAt, d.CancelledBy)
		}
		if d.NoticeWithdrawnAt == nil || !d.NoticeWithdrawnAt.Equal(withdrawnAt) ||
			d.NoticeWithdrawnBy == nil || *d.NoticeWithdrawnBy != (AdminRef{Username: "取り下げた管理者"}) {
			t.Errorf("取り下げた日時と管理者 = (%v, %+v), want %v と取り下げた管理者", d.NoticeWithdrawnAt, d.NoticeWithdrawnBy, withdrawnAt)
		}
		if d.Mail == nil || *d.Mail != (MailInput{Subject: "メールの件名", Body: "メールの本文", Important: true}) {
			t.Errorf("メール = %+v", d.Mail)
		}
		if d.Notice == nil || *d.Notice != *in.Notice || d.NoticeSkippedExpired || d.NotifyUndeliverable {
			t.Errorf("お知らせ = %+v(表示しなかった %v、送れない人へ %v), want %+v", d.Notice, d.NoticeSkippedExpired, d.NotifyUndeliverable, in.Notice)
		}
		wantUsers := []SelectedUser{
			{ID: second.ID, Username: "選んだ利用者2", Email: second.Email},
			{ID: first.ID, Username: "選んだ利用者1", Email: first.Email},
		}
		if d.Audience.Type != AudienceSelected || !slices.Equal(d.Audience.SelectedUsers, wantUsers) || d.Audience.WithdrawnSelectedCount != 0 {
			t.Errorf("送り先 = %+v, want 選んだ順の2人", d.Audience)
		}

		cancelAt := nextHistoryAt()
		mailOnly := historyInput(cancelAt, ChannelMail, first)
		next := cancelAt.Add(time.Hour)
		mailOnly.ScheduledAt = &next
		cancelled := createAt(t, cancelAt, creator.ID, mailOnly)
		if err := historyService(cancelAt.Add(time.Minute)).Cancel(ctx, canceller.ID, cancelled); err != nil {
			t.Fatalf("予約を取り消せません: %v", err)
		}
		c := detail(t, cancelled)
		if c.Status != StatusCancelled || c.CancelledAt == nil || !c.CancelledAt.Equal(cancelAt.Add(time.Minute)) ||
			c.CancelledBy == nil || *c.CancelledBy != (AdminRef{Username: "取り消した管理者"}) {
			t.Errorf("取り消した送信 = (%s, %v, %+v), want 取り消した日時と管理者", c.Status, c.CancelledAt, c.CancelledBy)
		}
		if c.Notice != nil || c.Mail == nil || c.StartedAt != nil || c.NoticeWithdrawnAt != nil || c.NoticeWithdrawnBy != nil || !c.ScheduledAt.Equal(next) {
			t.Errorf("メールだけの取り消した送信 = %+v", c)
		}

		_, err := historyService(historyAt).GetAnnouncement(ctx, uuid.New())
		assertStatusError(t, "無い送信の GetAnnouncement", err, 404)
		_, err = historyService(historyAt).ListRecipients(ctx, uuid.New(), 0, 20)
		assertStatusError(t, "無い送信の ListRecipients", err, 404)
	})

	t.Run("届いた数、届かなかった数、結果待ちの数、送らなかった数、送れたかどうか分からない数を分けて数える", func(t *testing.T) {
		admin := dispatchAdmin(t)
		users := make([]testUser, 7)
		for i := range users {
			users[i] = makeUser(t, userSpec{})
		}
		at := nextHistoryAt()
		id := createAt(t, at, admin, historyInput(at, ChannelMail, users...))
		startAt(t, at, id)
		for i, s := range []MailStatus{MailDelivered, MailFailed, MailQueued, MailSending, MailPending, MailUnknown, MailNotSent} {
			setMailStatus(t, id, users[i], s)
		}

		if got, want := detail(t, id).MailCounts, (MailCounts{Delivered: 1, Failed: 1, Pending: 3, Unknown: 1, NotSent: 1}); got != want {
			t.Errorf("メールの数 = %+v, want %+v", got, want)
		}
		setMailStatus(t, id, users[5], MailDelivered)
		if got, want := detail(t, id).MailCounts, (MailCounts{Delivered: 2, Failed: 1, Pending: 3, Unknown: 0, NotSent: 1}); got != want {
			t.Errorf("分からない宛先に結果が届いたあとのメールの数 = %+v, want %+v", got, want)
		}
	})

	t.Run("送り終えた数と残りの数を返す", func(t *testing.T) {
		admin := dispatchAdmin(t)
		users := []testUser{makeUser(t, userSpec{}), makeUser(t, userSpec{}), makeUser(t, userSpec{}), makeUser(t, userSpec{OptedOut: true})}
		at := nextHistoryAt()
		id := createAt(t, at, admin, historyInput(at, ChannelMail, users...))
		startAt(t, at, id)
		setMailStatus(t, id, users[0], MailPending)
		setMailStatus(t, id, users[1], MailSending)

		if got := detail(t, id).Progress; got != (Progress{Done: 2, Remaining: 2}) {
			t.Errorf("中身の進み具合 = %+v, want 送り終えた2と残り2", got)
		}
		item := summaryOf(t, announcements(t, 0, 1).Items, id)
		if item.Progress == nil || *item.Progress != (Progress{Done: 2, Remaining: 2}) {
			t.Errorf("一覧の進み具合 = %+v, want 送り終えた2と残り2", item.Progress)
		}
		for _, s := range []MailStatus{MailDelivered, MailFailed, MailUnknown} {
			setMailStatus(t, id, users[1], s)
			if got := detail(t, id).Progress; got != (Progress{Done: 3, Remaining: 1}) {
				t.Errorf("%s の宛先を足した進み具合 = %+v, want 送り終えた3と残り1", s, got)
			}
		}
	})

	t.Run("全員宛てでは送ったあとに登録して読んだ利用者も数える", func(t *testing.T) {
		admin := dispatchAdmin(t)
		early := makeUser(t, userSpec{})
		at := nextHistoryAt()
		in := historyInput(at, ChannelNotice)
		in.Audience = AudienceInput{Type: AudienceAll}
		id := createAt(t, at, admin, in)
		startAt(t, at)
		late := makeUser(t, userSpec{CreatedAt: at.Add(time.Hour)})
		readAt := historyService(at.Add(2 * time.Hour))
		for _, u := range []testUser{early, late, late} {
			if err := readAt.MarkNoticeRead(ctx, u.ID, id); err != nil {
				t.Fatalf("お知らせを読んだ記録を残せません: %v", err)
			}
		}
		if _, ok := rowOf(recipientRows(t, id), late.ID); ok {
			t.Fatal("送ったあとに登録した利用者の宛先の行がある, want 無い")
		}
		if got := detail(t, id).ReadCount; got != 2 {
			t.Errorf("お知らせを読んだ利用者の数 = %d, want 2", got)
		}
	})

	t.Run("宛先の一覧に名前とメールアドレスと結果と理由を返す", func(t *testing.T) {
		admin := dispatchAdmin(t)
		ok := makeUser(t, userSpec{Username: "届く利用者"})
		opted := makeUser(t, userSpec{Username: "止めた利用者", OptedOut: true})
		unverified := makeUser(t, userSpec{Username: "確認していない利用者", Unverified: true})
		at := nextHistoryAt()
		id := createAt(t, at, admin, historyInput(at, ChannelMail, ok, opted, unverified))
		startAt(t, at, id)
		setMailStatus(t, id, ok, MailDelivered)

		all := recipients(t, id, 0, 20)
		want := map[string]RecipientResult{
			ok.Email:         {Username: "届く利用者", Email: ok.Email, MailStatus: MailDelivered},
			opted.Email:      {Username: "止めた利用者", Email: opted.Email, MailStatus: MailNotSent, NotSentReason: ReasonOptedOut},
			unverified.Email: {Username: "確認していない利用者", Email: unverified.Email, MailStatus: MailNotSent, NotSentReason: ReasonNoVerifiedEmail},
		}
		if all.Total != 3 || len(all.Items) != 3 {
			t.Fatalf("宛先の一覧 = %+v, want 3件", all)
		}
		for _, r := range all.Items {
			if r != want[r.Email] {
				t.Errorf("宛先 = %+v, want %+v", r, want[r.Email])
			}
		}

		pages := append(recipients(t, id, 0, 2).Items, recipients(t, id, 1, 2).Items...)
		if !slices.Equal(pages, all.Items) {
			t.Errorf("2件ずつのページ = %+v, want %+v", pages, all.Items)
		}

		notice := createAt(t, at, admin, historyInput(at, ChannelNotice, ok))
		startAt(t, at)
		if got := recipients(t, notice, 0, 20).Items; len(got) != 1 || got[0] != (RecipientResult{Username: "届く利用者", Email: ok.Email}) {
			t.Errorf("お知らせだけの送信の宛先 = %+v, want 結果の無い1件", got)
		}
	})

	t.Run("宛先と作成者が退会しても数が変わらず、宛先の一覧に withdrawn を返す", func(t *testing.T) {
		creator := makeUser(t, userSpec{Username: "退会する管理者", Admin: true})
		withdrawer := makeUser(t, userSpec{Username: "退会する取り下げた管理者", Admin: true})
		gone, stay := makeUser(t, userSpec{Username: "退会する利用者"}), makeUser(t, userSpec{Username: "残る利用者"})
		at := nextHistoryAt()
		id := createAt(t, at, creator.ID, historyInput(at, ChannelBoth, gone, stay))
		startAt(t, at, id)
		setMailStatus(t, id, gone, MailDelivered)
		setMailStatus(t, id, stay, MailFailed)
		if err := historyService(at).MarkNoticeRead(ctx, gone.ID, id); err != nil {
			t.Fatalf("お知らせを読んだ記録を残せません: %v", err)
		}
		if err := historyService(at).WithdrawNotice(ctx, withdrawer.ID, id); err != nil {
			t.Fatalf("お知らせを取り下げられません: %v", err)
		}
		before := detail(t, id)

		deleteUser(t, gone.ID)
		deleteUser(t, creator.ID)
		deleteUser(t, withdrawer.ID)

		after := detail(t, id)
		if after.MailCounts != before.MailCounts || after.MailCounts != (MailCounts{Delivered: 1, Failed: 1}) || after.ReadCount != 1 {
			t.Errorf("退会したあとの数 = (%+v, %d), want (%+v, 1)", after.MailCounts, after.ReadCount, before.MailCounts)
		}
		if after.CreatedBy != (AdminRef{Withdrawn: true}) || after.NoticeWithdrawnBy == nil || *after.NoticeWithdrawnBy != (AdminRef{Withdrawn: true}) {
			t.Errorf("退会した管理者 = (%+v, %+v), want 退会した管理者", after.CreatedBy, after.NoticeWithdrawnBy)
		}
		if want := []SelectedUser{{ID: stay.ID, Username: "残る利用者", Email: stay.Email}}; !slices.Equal(after.Audience.SelectedUsers, want) ||
			after.Audience.WithdrawnSelectedCount != 1 {
			t.Errorf("選んだ利用者 = %+v, want 残る利用者と退会した1人", after.Audience)
		}
		if item := summaryOf(t, announcements(t, 0, 1).Items, id); item.CreatedBy != (AdminRef{Withdrawn: true}) {
			t.Errorf("一覧の作った管理者 = %+v, want 退会した管理者", item.CreatedBy)
		}

		got := recipients(t, id, 0, 20)
		want := []RecipientResult{
			{Withdrawn: true, MailStatus: MailDelivered},
			{Username: "残る利用者", Email: stay.Email, MailStatus: MailFailed},
		}
		slices.SortFunc(got.Items, func(a, b RecipientResult) int { return strings.Compare(string(a.MailStatus), string(b.MailStatus)) })
		if got.Total != 2 || !slices.Equal(got.Items, want) {
			t.Errorf("退会したあとの宛先の一覧 = %+v, want %+v", got, want)
		}
	})

	t.Run("テストのための用途と条件と値が中身に出る", func(t *testing.T) {
		admin := dispatchAdmin(t)
		cases := []struct {
			key, value, label, valueLabel string
		}{
			{testFilterOptIn, "on", "受信の設定", "受け取る"},
			{testFilterSince, "2026-01-01", "登録した日", "2026-01-01"},
			{testFilterAdmin, "", "管理者", ""},
		}
		for _, c := range cases {
			at := nextHistoryAt()
			in := historyInput(at, ChannelNotice)
			in.Purpose = testPurposeCode
			in.Audience = AudienceInput{Type: AudienceFilter, FilterKey: c.key, FilterValue: c.value}
			id := scheduleAt(t, at, admin, in)

			d := detail(t, id)
			want := AudienceDetail{Type: AudienceFilter, FilterKey: c.key, FilterLabel: c.label, FilterValue: c.value, FilterValueLabel: c.valueLabel}
			if !reflect.DeepEqual(d.Audience, want) {
				t.Errorf("条件 %s の送り先 = %+v, want %+v", c.key, d.Audience, want)
			}
			if d.Purpose != (Purpose{Code: testPurposeCode, Label: "テストの用途"}) {
				t.Errorf("中身の用途 = %+v, want テストの用途", d.Purpose)
			}
			if item := summaryOf(t, announcements(t, 0, 1).Items, id); item.Purpose.Label != "テストの用途" || item.Title != "お知らせの題名" {
				t.Errorf("一覧の用途と題名 = (%+v, %q), want テストの用途とお知らせの題名", item.Purpose, item.Title)
			}
		}

		at := nextHistoryAt()
		in := historyInput(at, ChannelNotice)
		in.Purpose = testPurposeCode
		in.Audience = AudienceInput{Type: AudienceFilter, FilterKey: testFilterOptIn, FilterValue: "off"}
		id := scheduleAt(t, at, admin, in)
		d, err := New(Deps{Pool: testPool, Catalog: DefaultCatalog(), Now: fixedNow(at)}).GetAnnouncement(ctx, id)
		if err != nil {
			t.Fatalf("送信の中身を読めません: %v", err)
		}
		if d.Purpose != (Purpose{Code: testPurposeCode, Label: testPurposeCode}) ||
			d.Audience.FilterLabel != testFilterOptIn || d.Audience.FilterValueLabel != "off" {
			t.Errorf("一覧から消した用途と条件 = (%+v, %+v), want コードとキーと値を名前にする", d.Purpose, d.Audience)
		}
	})

	t.Run("送った記録を消す操作が Service に無い", func(t *testing.T) {
		deleting := []string{"Delete", "Remove", "Purge", "Clear", "Erase", "Truncate", "Drop"}
		isDeleting := func(name string) bool {
			return slices.ContainsFunc(deleting, func(p string) bool { return strings.HasPrefix(name, p) })
		}
		svc := reflect.TypeFor[*Service]()
		for i := range svc.NumMethod() {
			if name := svc.Method(i).Name; isDeleting(name) && name != "DeleteTemplate" {
				t.Errorf("Service に消す操作 %s がある, want テンプレートの削除のほかに無い", name)
			}
		}
		// sqlcgen はほかの機能の問い合わせも持つので、送信と宛先の行と既読の記録の問い合わせだけを見る。
		records := []string{"Announcement", "Recipient", "Notice"}
		queries := reflect.TypeFor[*sqlcgen.Queries]()
		for i := range queries.NumMethod() {
			name := queries.Method(i).Name
			if isDeleting(name) && slices.ContainsFunc(records, func(r string) bool { return strings.Contains(name, r) }) &&
				name != "DeleteAnnouncementTemplate" {
				t.Errorf("問い合わせに消す操作 %s がある, want テンプレートの削除のほかに無い", name)
			}
		}
	})
}
