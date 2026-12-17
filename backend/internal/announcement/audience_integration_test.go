package announcement

import (
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// resolveSelected は、users を選んだ利用者にした送信の宛先を、テストのための一覧で決める。
func resolveSelected(t *testing.T, users []testUser, important bool, channel Channel, notifyUndeliverable bool) map[uuid.UUID]Classified {
	t.Helper()
	spec := AudienceSpec{Kind: AudienceSelected}
	for _, u := range users {
		spec.SelectedUserIDs = append(spec.SelectedUserIDs, u.ID)
	}
	got, err := Audience{Catalog: testCatalog()}.Resolve(t.Context(), sqlcgen.New(testPool), spec, important, channel, notifyUndeliverable)
	if err != nil {
		t.Fatalf("Resolve: %v", err)
	}
	byID := map[uuid.UUID]Classified{}
	for _, c := range got {
		byID[c.Recipient.UserID] = c
	}
	return byID
}

// resolveIDs は、spec の送信の宛先の利用者の ID を、テストのための一覧で決める。
func resolveIDs(t *testing.T, spec AudienceSpec) []uuid.UUID {
	t.Helper()
	got, err := Audience{Catalog: testCatalog()}.Resolve(t.Context(), sqlcgen.New(testPool), spec, true, ChannelBoth, false)
	if err != nil {
		t.Fatalf("Resolve(%+v): %v", spec, err)
	}
	ids := make([]uuid.UUID, 0, len(got))
	for _, c := range got {
		ids = append(ids, c.Recipient.UserID)
	}
	return ids
}

// assertIncludes は、ids が in の利用者をすべて含み、out の利用者を1人も含まないことを確かめる。
func assertIncludes(t *testing.T, label string, ids []uuid.UUID, in, out []testUser) {
	t.Helper()
	for _, u := range in {
		if !slices.Contains(ids, u.ID) {
			t.Errorf("%s: 宛先に %s がいない", label, u.Username)
		}
	}
	for _, u := range out {
		if slices.Contains(ids, u.ID) {
			t.Errorf("%s: 宛先に %s がいる", label, u.Username)
		}
	}
}

// Audience が、宛先ごとにメールを送るか、送らない理由を決め、お知らせを出す相手を決めることを確かめる。
func TestAudience_Classify(t *testing.T) {
	ok := makeUser(t, userSpec{Username: "送る"})
	unverified := makeUser(t, userSpec{Username: "未確認", Unverified: true})
	optedOut := makeUser(t, userSpec{Username: "受信停止", OptedOut: true})
	suppressed := makeUser(t, userSpec{Username: "届かない", Suppressed: true, OptedOut: true})
	all := []testUser{ok, unverified, optedOut, suppressed}

	t.Run("確認を済ませたメールアドレスの無い利用者は no_verified_email", func(t *testing.T) {
		got := resolveSelected(t, all, true, ChannelMail, false)
		if c := got[unverified.ID]; c.SendMail || c.Reason != ReasonNoVerifiedEmail {
			t.Errorf("未確認の利用者 = %+v, want 送らず no_verified_email", c)
		}
		if c := got[ok.ID]; !c.SendMail || c.Reason != "" || c.Recipient.Email != ok.Email || c.Recipient.Username != ok.Username {
			t.Errorf("確認済みの利用者 = %+v, want 送る", c)
		}
	})

	t.Run("受信を止めた利用者は重要でないメールで opted_out、重要なメールで送る", func(t *testing.T) {
		if c := resolveSelected(t, all, false, ChannelMail, false)[optedOut.ID]; c.SendMail || c.Reason != ReasonOptedOut {
			t.Errorf("重要でないメール = %+v, want 送らず opted_out", c)
		}
		if c := resolveSelected(t, all, true, ChannelMail, false)[optedOut.ID]; !c.SendMail || c.Reason != "" {
			t.Errorf("重要なメール = %+v, want 送る", c)
		}
	})

	t.Run("受信を止めた利用者もお知らせの宛先にする", func(t *testing.T) {
		for _, channel := range []Channel{ChannelBoth, ChannelNotice} {
			got := resolveSelected(t, all, false, channel, false)
			for _, u := range all {
				if !got[u.ID].NoticeTarget {
					t.Errorf("%s の %s = %+v, want お知らせの宛先", channel, u.Username, got[u.ID])
				}
			}
			if channel == ChannelNotice && got[optedOut.ID].SendMail {
				t.Errorf("お知らせだけの送信でメールを送る: %+v", got[optedOut.ID])
			}
		}
	})

	t.Run("届かないと分かったメールアドレスは重要なメールでも suppressed", func(t *testing.T) {
		for _, important := range []bool{true, false} {
			if c := resolveSelected(t, all, important, ChannelMail, false)[suppressed.ID]; c.SendMail || c.Reason != ReasonSuppressed {
				t.Errorf("重要 = %t: %+v, want 送らず suppressed", important, c)
			}
		}
	})

	t.Run("notifyUndeliverable では no_verified_email と suppressed の宛先だけがお知らせの宛先になり、opted_out は入らない", func(t *testing.T) {
		got := resolveSelected(t, all, false, ChannelMail, true)
		for _, tc := range []struct {
			user testUser
			want bool
		}{{ok, false}, {unverified, true}, {optedOut, false}, {suppressed, true}} {
			if got[tc.user.ID].NoticeTarget != tc.want {
				t.Errorf("%s のお知らせの宛先 = %t, want %t", tc.user.Username, got[tc.user.ID].NoticeTarget, tc.want)
			}
		}
		for _, c := range resolveSelected(t, all, false, ChannelMail, false) {
			if c.NoticeTarget {
				t.Errorf("notifyUndeliverable が偽でお知らせの宛先がいる: %+v", c)
			}
		}
	})
}

// 選んだ利用者が退会していたら、メールを送らず withdrawn にし、お知らせも出さないことを確かめる。
func TestAudience_SelectedWithdrawn(t *testing.T) {
	t.Run("選んだ利用者が退会していたら withdrawn にし、お知らせの宛先にしない", func(t *testing.T) {
		alive := makeUser(t, userSpec{Username: "残った利用者"})
		gone := uuid.New()
		spec := AudienceSpec{Kind: AudienceSelected, SelectedUserIDs: []uuid.UUID{gone, alive.ID, uuid.Nil, alive.ID}}
		got, err := Audience{Catalog: testCatalog()}.Resolve(t.Context(), sqlcgen.New(testPool), spec, true, ChannelBoth, false)
		if err != nil {
			t.Fatalf("Resolve: %v", err)
		}
		if len(got) != 3 || got[0].Recipient.UserID != alive.ID || !got[0].SendMail || !got[0].NoticeTarget {
			t.Fatalf("宛先 = %+v, want 残った利用者1人と退会した2人", got)
		}
		for i, want := range []uuid.UUID{gone, uuid.Nil} {
			c := got[i+1]
			if c.Recipient.UserID != want || c.SendMail || c.Reason != ReasonWithdrawn || c.NoticeTarget {
				t.Errorf("退会した宛先 = %+v, want %s を送らず withdrawn", c, want)
			}
		}
	})
}

// 送り先の決め方「条件で絞った利用者」で、条件が宛先を絞ることを確かめる。
func TestAudience_Filter(t *testing.T) {
	t.Run("resume_count の has と none で宛先が絞られる", func(t *testing.T) {
		with := makeUser(t, userSpec{Username: "経歴書あり", Resumes: 2})
		without := makeUser(t, userSpec{Username: "経歴書なし"})
		has := resolveIDs(t, AudienceSpec{Kind: AudienceFilter, FilterKey: "resume_count", FilterValue: "has"})
		assertIncludes(t, "has", has, []testUser{with}, []testUser{without})
		none := resolveIDs(t, AudienceSpec{Kind: AudienceFilter, FilterKey: "resume_count", FilterValue: "none"})
		assertIncludes(t, "none", none, []testUser{without}, []testUser{with})
		all := resolveIDs(t, AudienceSpec{Kind: AudienceAll})
		assertIncludes(t, "全員", all, []testUser{with, without}, nil)
	})

	t.Run("テストのための3種類の条件が宛先を絞る", func(t *testing.T) {
		admin := makeUser(t, userSpec{Username: "管理者", Admin: true, CreatedAt: time.Date(2020, 1, 2, 0, 0, 0, 0, time.UTC)})
		recent := makeUser(t, userSpec{Username: "最近の利用者", OptedOut: true, CreatedAt: time.Date(2026, 11, 2, 0, 0, 0, 0, time.UTC)})
		assertIncludes(t, testFilterAdmin, resolveIDs(t, AudienceSpec{Kind: AudienceFilter, FilterKey: testFilterAdmin}),
			[]testUser{admin}, []testUser{recent})
		assertIncludes(t, testFilterSince, resolveIDs(t, AudienceSpec{Kind: AudienceFilter, FilterKey: testFilterSince, FilterValue: "2026-11-01"}),
			[]testUser{recent}, []testUser{admin})
		assertIncludes(t, testFilterOptIn+" on", resolveIDs(t, AudienceSpec{Kind: AudienceFilter, FilterKey: testFilterOptIn, FilterValue: "on"}),
			[]testUser{admin}, []testUser{recent})
		assertIncludes(t, testFilterOptIn+" off", resolveIDs(t, AudienceSpec{Kind: AudienceFilter, FilterKey: testFilterOptIn, FilterValue: "off"}),
			[]testUser{recent}, []testUser{admin})
	})
}

// 管理者が送り先の利用者を名前かメールアドレスで探せることを確かめる。
func TestSearchUsers(t *testing.T) {
	svc := New(Deps{Pool: testPool, Catalog: testCatalog()})

	t.Run("名前かメールアドレスで探し、名前とメールアドレスと登録日を名前の順に最大50件返す", func(t *testing.T) {
		token := "探す" + uuid.NewString()[:8]
		var names []string
		for i := 51; i >= 1; i-- {
			names = append(names, fmt.Sprintf("%s-%02d", token, i))
		}
		created := time.Date(2026, 10, 3, 4, 5, 6, 0, time.UTC)
		users := map[string]testUser{}
		for _, n := range names {
			users[n] = makeUser(t, userSpec{Username: n, CreatedAt: created})
		}
		got, err := svc.SearchUsers(t.Context(), token)
		if err != nil {
			t.Fatalf("SearchUsers: %v", err)
		}
		slices.Sort(names)
		if len(got) != 50 {
			t.Fatalf("件数 = %d, want 50", len(got))
		}
		for i, s := range got {
			u := users[names[i]]
			if s.Username != names[i] || s.ID != u.ID || s.Email != u.Email || !s.CreatedAt.Equal(created) {
				t.Errorf("%d 件目 = %+v, want %s %s %v", i+1, s, names[i], u.Email, created)
			}
		}

		one := users[names[0]]
		byEmail, err := svc.SearchUsers(t.Context(), strings.ToUpper(one.Email[:13]))
		if err != nil {
			t.Fatalf("SearchUsers: %v", err)
		}
		if len(byEmail) != 1 || byEmail[0].ID != one.ID {
			t.Errorf("メールアドレスで探した結果 = %+v, want %s だけ", byEmail, one.Username)
		}
	})

	t.Run("% と _ と \\ を文字として探す", func(t *testing.T) {
		token := "記号" + uuid.NewString()[:8]
		for _, n := range []string{"%a", "xa", "_b", "yb", `\c`, "zc"} {
			makeUser(t, userSpec{Username: token + n})
		}
		for _, tc := range []struct{ query, want string }{{"%", "%a"}, {"_", "_b"}, {`\`, `\c`}} {
			got, err := svc.SearchUsers(t.Context(), token+tc.query)
			if err != nil {
				t.Fatalf("SearchUsers: %v", err)
			}
			if len(got) != 1 || got[0].Username != token+tc.want {
				t.Errorf("%q で探した結果 = %+v, want %s だけ", tc.query, got, token+tc.want)
			}
		}
	})

	t.Run("探す文字が空なら 400 を返す", func(t *testing.T) {
		_, err := svc.SearchUsers(t.Context(), "  ")
		var e *Error
		if !errors.As(err, &e) || e.Status != 400 || len(e.Errors["query"]) == 0 {
			t.Errorf("SearchUsers の誤り = %v, want 欄 query の 400", err)
		}
	})
}
