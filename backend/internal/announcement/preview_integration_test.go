package announcement

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
)

// previewBaseURL は、テストの Service に渡す、ユーザー設定の画面の URL の元である。
const previewBaseURL = "https://keirekipro.example"

// previewService は、テストの Postgres とテストのカタログと、今の時刻を testNow に固定した Service を返す。
func previewService() *Service {
	return New(Deps{Pool: testPool, Catalog: testCatalog(), Now: fixedNow(testNow), FrontendBaseURL: previewBaseURL})
}

// selectedInput は、users を選んだ、送る手段が channel の予約の入力を返す。重要な連絡ではない。
func selectedInput(channel Channel, users ...testUser) Input {
	in := scheduledInput()
	in.Channel = channel
	in.Mail.Important = false
	if channel == ChannelNotice {
		in.Mail = nil
	}
	if channel == ChannelMail {
		in.Notice = nil
	}
	ids := make([]uuid.UUID, len(users))
	for i, u := range users {
		ids[i] = u.ID
	}
	in.Audience = AudienceInput{Type: AudienceSelected, UserIDs: ids}
	return in
}

// previewCounts は、Preview の4つの数を並べる。
func previewCounts(p PreviewResult) [4]int {
	return [4]int{p.Total, p.MailSend, p.MailUndeliverable, p.MailOptedOut}
}

// countUsers は、条件 where に合う利用者の数をテストの Postgres で数える。
func countUsers(t *testing.T, where string) int {
	t.Helper()
	var n int
	if err := testPool.QueryRow(context.Background(), "SELECT count(*) FROM users WHERE "+where).Scan(&n); err != nil {
		t.Fatal(err)
	}
	return n
}

// 送る前の人数と宛先の見本を確かめる。
func TestPreview(t *testing.T) {
	ctx := context.Background()

	t.Run("total と mailSend と mailUndeliverable と mailOptedOut を数える", func(t *testing.T) {
		ok := makeUser(t, userSpec{})
		unverified := makeUser(t, userSpec{Unverified: true})
		suppressed := makeUser(t, userSpec{Suppressed: true})
		optedOut := makeUser(t, userSpec{OptedOut: true})
		in := selectedInput(ChannelBoth, ok, unverified, suppressed, optedOut)
		svc := previewService()
		got, err := svc.Preview(ctx, in, "")
		if err != nil {
			t.Fatalf("Preview: %v", err)
		}
		if want := [4]int{4, 1, 2, 1}; previewCounts(got) != want {
			t.Errorf("重要でないときの数 = %v, want %v", previewCounts(got), want)
		}
		in.Mail.Important = true
		if got, err = svc.Preview(ctx, in, ""); err != nil {
			t.Fatalf("重要なときの Preview: %v", err)
		}
		if want := [4]int{4, 2, 2, 0}; previewCounts(got) != want {
			t.Errorf("重要なときの数 = %v, want %v", previewCounts(got), want)
		}
		if got, err = svc.Preview(ctx, selectedInput(ChannelNotice, ok, unverified, suppressed, optedOut), ""); err != nil {
			t.Fatalf("お知らせだけの Preview: %v", err)
		}
		if want := [4]int{4, 0, 0, 0}; previewCounts(got) != want {
			t.Errorf("お知らせだけの数 = %v, want %v", previewCounts(got), want)
		}
	})

	t.Run("メールだけで mailUndeliverable を数える", func(t *testing.T) {
		ok := makeUser(t, userSpec{})
		unverified := makeUser(t, userSpec{Unverified: true})
		suppressed := makeUser(t, userSpec{Suppressed: true})
		optedOut := makeUser(t, userSpec{OptedOut: true})
		for _, notify := range []bool{false, true} {
			in := selectedInput(ChannelMail, ok, unverified, suppressed, optedOut)
			in.NotifyUndeliverable = notify
			if notify {
				in.Notice = scheduledInput().Notice
			}
			got, err := previewService().Preview(ctx, in, "")
			if err != nil {
				t.Fatalf("notifyUndeliverable=%v の Preview: %v", notify, err)
			}
			if want := [4]int{4, 1, 2, 1}; previewCounts(got) != want {
				t.Errorf("notifyUndeliverable=%v の数 = %v, want %v", notify, previewCounts(got), want)
			}
		}
	})

	t.Run("全員と条件の予約で mayChange が真", func(t *testing.T) {
		user := makeUser(t, userSpec{})
		svc := previewService()
		for _, tc := range []struct {
			label     string
			audience  AudienceInput
			scheduled bool
			want      bool
		}{
			{"全員の予約", AudienceInput{Type: AudienceAll}, true, true},
			{"条件の予約", AudienceInput{Type: AudienceFilter, FilterKey: testFilterAdmin}, true, true},
			{"選んだ利用者の予約", AudienceInput{Type: AudienceSelected, UserIDs: []uuid.UUID{user.ID}}, true, false},
			{"全員にすぐ送る", AudienceInput{Type: AudienceAll}, false, false},
			{"条件ですぐ送る", AudienceInput{Type: AudienceFilter, FilterKey: testFilterAdmin}, false, false},
		} {
			in := scheduledInput()
			in.Audience = tc.audience
			if !tc.scheduled {
				in.ScheduledAt = nil
			}
			got, err := svc.Preview(ctx, in, "")
			if err != nil {
				t.Fatalf("%s の Preview: %v", tc.label, err)
			}
			if got.MayChange != tc.want {
				t.Errorf("%s の mayChange = %v, want %v", tc.label, got.MayChange, tc.want)
			}
		}
	})

	t.Run("テストのための条件で人数が絞られる", func(t *testing.T) {
		optedOut := makeUser(t, userSpec{OptedOut: true})
		optedIn := makeUser(t, userSpec{})
		admin := makeUser(t, userSpec{Admin: true})
		since := time.Date(2026, 6, 1, 0, 0, 0, 0, time.UTC)
		newer := makeUser(t, userSpec{CreatedAt: since.AddDate(0, 1, 0)})
		older := makeUser(t, userSpec{CreatedAt: since.AddDate(0, -1, 0)})
		svc := previewService()
		for _, tc := range []struct {
			label, key, value, where string
			in, out                  testUser
		}{
			{"値を持たない条件", testFilterAdmin, "", "id IN (SELECT ur.user_id FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.name = 'ADMIN')", admin, optedIn},
			{"日付の値を持つ条件", testFilterSince, "2026-06-01", "created_at >= DATE '2026-06-01'", newer, older},
			{"選択肢の値 on", testFilterOptIn, "on", "admin_mail_opt_in", optedIn, optedOut},
			{"選択肢の値 off", testFilterOptIn, "off", "NOT admin_mail_opt_in", optedOut, optedIn},
		} {
			in := scheduledInput()
			in.Audience = AudienceInput{Type: AudienceFilter, FilterKey: tc.key, FilterValue: tc.value}
			got, err := svc.Preview(ctx, in, "")
			if err != nil {
				t.Fatalf("%s の Preview: %v", tc.label, err)
			}
			if want := countUsers(t, tc.where); got.Total != want {
				t.Errorf("%s の人数 = %d, want %d", tc.label, got.Total, want)
			}
			// 宛先の見本を利用者のメールアドレスで探し、条件に合う利用者だけが宛先に入ることを確かめる。
			if got, err = svc.Preview(ctx, in, tc.in.Email); err != nil || len(got.Recipients) != 1 || got.Recipients[0].UserID != tc.in.ID {
				t.Errorf("%s の宛先に条件に合う利用者が入っていない: %+v %v", tc.label, got.Recipients, err)
			}
			if got, err = svc.Preview(ctx, in, tc.out.Email); err != nil || len(got.Recipients) != 0 {
				t.Errorf("%s の宛先に条件に合わない利用者が入っている: %+v %v", tc.label, got.Recipients, err)
			}
		}
		all, err := svc.Preview(ctx, scheduledInput(), "")
		if err != nil {
			t.Fatalf("全員の Preview: %v", err)
		}
		if all.Total != countUsers(t, "true") {
			t.Errorf("全員の人数 = %d, want %d", all.Total, countUsers(t, "true"))
		}
	})

	t.Run("宛先の見本を名前かメールアドレスで絞り、名前の順に最大20人返す", func(t *testing.T) {
		prefix := "あ見本" + uuid.NewString()[:8]
		users := make([]testUser, 0, 22)
		for i := range 21 {
			users = append(users, makeUser(t, userSpec{Username: fmt.Sprintf("%s-%02d", prefix, 20-i)}))
		}
		other := makeUser(t, userSpec{Username: "別の名前"})
		users = append(users, other)
		svc := previewService()
		in := selectedInput(ChannelBoth, users...)

		got, err := svc.Preview(ctx, in, "")
		if err != nil {
			t.Fatalf("Preview: %v", err)
		}
		if got.Total != 22 || len(got.Recipients) != 20 {
			t.Fatalf("人数と見本の数 = %d %d, want 22 と 20", got.Total, len(got.Recipients))
		}
		if got.Recipients[0].Username != prefix+"-00" || got.Recipients[19].Username != prefix+"-19" {
			t.Errorf("見本の最初と最後 = %s %s, want 名前の順", got.Recipients[0].Username, got.Recipients[19].Username)
		}
		first := got.Recipients[0]
		if want := users[20]; first.UserID != want.ID || first.Email != want.Email {
			t.Errorf("見本の1人目 = %+v, want %+v", first, want)
		}

		if got, err = svc.Preview(ctx, in, prefix+"-1"); err != nil {
			t.Fatalf("名前で絞る Preview: %v", err)
		}
		names := make([]string, len(got.Recipients))
		for i, r := range got.Recipients {
			names[i] = r.Username
		}
		want := make([]string, 0, 10)
		for i := 10; i < 20; i++ {
			want = append(want, fmt.Sprintf("%s-%d", prefix, i))
		}
		if !slices.Equal(names, want) || got.Total != 22 {
			t.Errorf("名前で絞った見本 = %v (人数 %d), want %v (人数 22)", names, got.Total, want)
		}

		if got, err = svc.Preview(ctx, in, other.ID.String()[:13]); err != nil {
			t.Fatalf("メールアドレスで絞る Preview: %v", err)
		}
		if len(got.Recipients) != 1 || got.Recipients[0].UserID != other.ID {
			t.Errorf("メールアドレスで絞った見本 = %+v, want %s だけ", got.Recipients, other.Username)
		}
	})

	t.Run("入力の確認に外れた入力と、居ない利用者を選んだ入力を断る", func(t *testing.T) {
		in := scheduledInput()
		in.Purpose = "unknown"
		_, err := previewService().Preview(ctx, in, "")
		assertStatusError(t, "用途の無い Preview", err, 400)

		in = selectedInput(ChannelBoth, makeUser(t, userSpec{}))
		in.Audience.UserIDs = append(in.Audience.UserIDs, uuid.New())
		_, err = previewService().Preview(ctx, in, "")
		var e *Error
		if !errors.As(err, &e) || e.Status != 400 || len(e.Errors["audience.userIds"]) != 1 {
			t.Errorf("居ない利用者の Preview の誤り = %v, want audience.userIds の 400", err)
		}
	})
}

// 宛先1人に届く形を確かめる。
func TestPreviewRender(t *testing.T) {
	ctx := context.Background()

	t.Run("選んだ宛先の名前を入れたメールとお知らせを返し、メールの本文に末尾の文を足す", func(t *testing.T) {
		yamada := makeUser(t, userSpec{Username: "山田"})
		suzuki := makeUser(t, userSpec{Username: "鈴木"})
		in := selectedInput(ChannelBoth, suzuki, yamada)
		in.Mail.Subject = "{{ユーザー名}} 様へ"
		in.Mail.Body = "{{ユーザー名}} 様\n本文"
		in.Notice.Title = "{{ ユーザー名 }} 様へのお知らせ"
		in.Notice.Body = "お知らせの本文 {{ユーザー名}}"
		svc := previewService()

		got, err := svc.PreviewRender(ctx, in, yamada.ID)
		if err != nil {
			t.Fatalf("PreviewRender: %v", err)
		}
		wantMail := &RenderedMail{Subject: "山田 様へ", Body: "山田 様\n本文" + MailFooter(false, previewBaseURL)}
		wantNotice := &RenderedNotice{Title: "山田 様へのお知らせ", Body: "お知らせの本文 山田"}
		if got.Mail == nil || *got.Mail != *wantMail || got.Notice == nil || *got.Notice != *wantNotice {
			t.Errorf("PreviewRender = %+v %+v, want %+v %+v", got.Mail, got.Notice, wantMail, wantNotice)
		}

		in.Mail.Important = true
		if got, err = svc.PreviewRender(ctx, in, yamada.ID); err != nil {
			t.Fatalf("重要なときの PreviewRender: %v", err)
		}
		if got.Mail == nil || got.Mail.Body != "山田 様\n本文"+MailFooter(true, previewBaseURL) {
			t.Errorf("重要なときのメールの本文 = %+v", got.Mail)
		}

		mailOnly := selectedInput(ChannelMail, yamada)
		if got, err = svc.PreviewRender(ctx, mailOnly, yamada.ID); err != nil {
			t.Fatalf("メールだけの PreviewRender: %v", err)
		}
		if got.Mail == nil || got.Notice != nil {
			t.Errorf("メールだけの PreviewRender = %+v %+v, want メールだけ", got.Mail, got.Notice)
		}
		noticeOnly := selectedInput(ChannelNotice, yamada)
		if got, err = svc.PreviewRender(ctx, noticeOnly, yamada.ID); err != nil {
			t.Fatalf("お知らせだけの PreviewRender: %v", err)
		}
		if got.Mail != nil || got.Notice == nil || got.Notice.Title != "お知らせの題名" {
			t.Errorf("お知らせだけの PreviewRender = %+v %+v, want お知らせだけ", got.Mail, got.Notice)
		}
	})

	t.Run("送り先にいない userId を断る", func(t *testing.T) {
		selected := makeUser(t, userSpec{})
		outside := makeUser(t, userSpec{})
		svc := previewService()
		for label, id := range map[string]uuid.UUID{"選んでいない利用者": outside.ID, "居ない利用者": uuid.New()} {
			_, err := svc.PreviewRender(ctx, selectedInput(ChannelBoth, selected), id)
			var e *Error
			if !errors.As(err, &e) || e.Status != 400 || len(e.Errors["userId"]) != 1 {
				t.Errorf("%s の PreviewRender の誤り = %v, want userId の 400", label, err)
			}
		}
		in := scheduledInput()
		in.Purpose = "unknown"
		_, err := svc.PreviewRender(ctx, in, selected.ID)
		assertStatusError(t, "用途の無い PreviewRender", err, 400)
	})
}
