package announcement

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

// testNow は、テストで決めた今の時刻である。
var testNow = time.Date(2026, 12, 1, 3, 0, 0, 0, time.UTC)

// fixedNow は、いつ呼んでも at を返す、今の時刻の関数を作る。
func fixedNow(at time.Time) func() time.Time {
	return func() time.Time { return at }
}

// fakeMailer は、送られたメールを記録し、答えを決められる偽の Mailer である。
// answer が nil のときは、送った順の番号を付けたメッセージの ID を返す。
type fakeMailer struct {
	mu     sync.Mutex
	sent   []Message
	answer func(Message) (string, error)
}

// Send は、m を記録し、answer の答えを返す。
func (f *fakeMailer) Send(_ context.Context, m Message) (string, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.sent = append(f.sent, m)
	if f.answer != nil {
		return f.answer(m)
	}
	return fmt.Sprintf("message-%d", len(f.sent)), nil
}

// Sent は、送られたメールを送られた順に返す。
func (f *fakeMailer) Sent() []Message {
	f.mu.Lock()
	defer f.mu.Unlock()
	return slices.Clone(f.sent)
}

// テストのための Catalog が足す、用途と差し込みの項目と3種類の条件の名前である。
const (
	testPurposeCode    = "test_purpose"
	testPlaceholderKey = "メールアドレス"
	testFilterAdmin    = "test_admin"
	testFilterSince    = "test_registered_since"
	testFilterOptIn    = "test_opt_in"
)

// testCatalog は、DefaultCatalog() に、テストのための用途と差し込みの項目と、値を持たない条件、日付の値を持つ条件、
// 選択肢の値を持つ条件を足した Catalog を返す。条件は、テストの Postgres をアプリの利用者で読んで利用者を絞る。
func testCatalog() Catalog {
	c := DefaultCatalog()
	c.Purposes = append(c.Purposes, Purpose{Code: testPurposeCode, Label: "テストの用途"})
	c.Placeholders = append(c.Placeholders, Placeholder{
		Key:         testPlaceholderKey,
		Label:       "メールアドレス",
		Description: "宛先の利用者のメールアドレスを入れます。",
		Value:       func(r Recipient) string { return r.Email },
		Fallback:    "メールアドレス無し",
	})
	c.Filters = append(c.Filters,
		Filter{
			Key: testFilterAdmin, Label: "管理者", ValueType: FilterValueNone,
			Match: func(ctx context.Context, _ *sqlcgen.Queries, _ string) ([]uuid.UUID, error) {
				return queryUserIDs(ctx, "SELECT ur.user_id FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.name = 'ADMIN'")
			},
		},
		Filter{
			Key: testFilterSince, Label: "登録した日", ValueType: FilterValueDate,
			Match: func(ctx context.Context, _ *sqlcgen.Queries, value string) ([]uuid.UUID, error) {
				return queryUserIDs(ctx, "SELECT id FROM users WHERE created_at >= $1::date", value)
			},
		},
		Filter{
			Key: testFilterOptIn, Label: "受信の設定", ValueType: FilterValueChoice,
			Choices: []Choice{{Value: "on", Label: "受け取る"}, {Value: "off", Label: "止めている"}},
			Match: func(ctx context.Context, _ *sqlcgen.Queries, value string) ([]uuid.UUID, error) {
				return queryUserIDs(ctx, "SELECT id FROM users WHERE admin_mail_opt_in = ($1 = 'on')", value)
			},
		},
	)
	return c
}

// queryUserIDs は、利用者の ID の列を返す SQL を、テストの Postgres でアプリの利用者として流す。
func queryUserIDs(ctx context.Context, sql string, args ...any) ([]uuid.UUID, error) {
	rows, err := testPool.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

// userSpec は、makeUser で作る利用者の状態である。ゼロの値は、確認を済ませたメールアドレスを持ち、受信を止めておらず、
// メールアドレスが届かないと分かっておらず、職務経歴書を持たない、役割 USER だけの利用者である。
type userSpec struct {
	// Username は、利用者の名前である。空なら「テスト利用者」にする。
	Username string
	// Unverified が真なら、メールアドレスの確認を済ませていない利用者にする。
	Unverified bool
	// OptedOut が真なら、管理者からのメールの受信を止めた利用者にする。
	OptedOut bool
	// Suppressed が真なら、メールアドレスを届かないと分かったメールアドレスの表に入れる。
	Suppressed bool
	// Resumes は、利用者が持つ職務経歴書の数である。
	Resumes int
	// Admin が真なら、役割 ADMIN も付ける。
	Admin bool
	// CreatedAt は、登録した日時である。ゼロなら testNow にする。
	CreatedAt time.Time
}

// testUser は、makeUser で作った利用者である。
type testUser struct {
	ID       uuid.UUID
	Username string
	Email    string
}

// makeUser は、spec の状態の利用者を、アプリの利用者でテストの Postgres に作る。
// メールアドレスは、ほかのテストの行と重ならない値にする。
func makeUser(t *testing.T, spec userSpec) testUser {
	t.Helper()
	ctx := t.Context()
	u := testUser{ID: uuid.New(), Username: spec.Username}
	u.Email = u.ID.String() + "@example.com"
	if u.Username == "" {
		u.Username = "テスト利用者"
	}
	created := spec.CreatedAt
	if created.IsZero() {
		created = testNow
	}
	var verifiedAt *time.Time
	if !spec.Unverified {
		verifiedAt = &created
	}
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := testPool.Exec(ctx, sql, args...); err != nil {
			t.Fatalf("利用者の行を足せません: %v\n%s", err, sql)
		}
	}
	exec("INSERT INTO users (id, email, username, email_verified_at, admin_mail_opt_in, created_at, updated_at) "+
		"VALUES ($1, $2, $3, $4, $5, $6, $6)", u.ID, u.Email, u.Username, verifiedAt, !spec.OptedOut, created)
	roles := []string{"USER"}
	if spec.Admin {
		roles = append(roles, "ADMIN")
	}
	for _, role := range roles {
		exec("INSERT INTO user_roles (user_id, role_id, created_at) SELECT $1, id, $2 FROM roles WHERE name = $3", u.ID, created, role)
	}
	if spec.Suppressed {
		digest := sha256.Sum256([]byte(strings.ToLower(u.Email)))
		exec("INSERT INTO mail_suppressions (email_sha256, created_at) VALUES ($1, $2)", digest[:], created)
	}
	for i := range spec.Resumes {
		exec("INSERT INTO resumes (id, user_id, name, date, created_at, updated_at) VALUES ($1, $2, $3, DATE '2026-01-02', $4, $4)",
			uuid.New(), u.ID, fmt.Sprintf("職務経歴書%d", i+1), created)
	}
	return u
}

// 時刻を決めた関数が、何度呼んでも決めた時刻を返すことを確かめる。
func TestTestTools_FixedNow(t *testing.T) {
	now := fixedNow(testNow)
	for range 2 {
		if got := now(); !got.Equal(testNow) {
			t.Errorf("今の時刻 = %v, want %v", got, testNow)
		}
	}
}

// 偽の Mailer が呼ばれた宛先と件名と本文を記録し、決めた答えを返すことを確かめる。
func TestTestTools_FakeMailer(t *testing.T) {
	t.Run("偽の Mailer が呼ばれた宛先を記録する", func(t *testing.T) {
		mailer := &fakeMailer{}
		first := Message{To: "a@example.com", Subject: "件名1", Body: "本文1"}
		second := Message{To: "b@example.com", Subject: "件名2", Body: "本文2"}
		for i, m := range []Message{first, second} {
			id, err := mailer.Send(t.Context(), m)
			if err != nil {
				t.Fatalf("Send: %v", err)
			}
			if want := fmt.Sprintf("message-%d", i+1); id != want {
				t.Errorf("メッセージの ID = %q, want %q", id, want)
			}
		}
		got := mailer.Sent()
		if len(got) != 2 || got[0].To != first.To || got[0].Subject != first.Subject || got[0].Body != first.Body ||
			got[1].To != second.To || got[1].Subject != second.Subject || got[1].Body != second.Body {
			t.Errorf("記録した宛先 = %+v, want [%+v %+v]", got, first, second)
		}
	})

	t.Run("偽の Mailer が決めた答えを返す", func(t *testing.T) {
		mailer := &fakeMailer{answer: func(Message) (string, error) { return "", ErrRateExceeded }}
		if _, err := mailer.Send(t.Context(), Message{To: "a@example.com"}); !errors.Is(err, ErrRateExceeded) {
			t.Errorf("Send の誤り = %v, want %v", err, ErrRateExceeded)
		}
		if got := mailer.Sent(); len(got) != 1 {
			t.Errorf("記録した数 = %d, want 1", len(got))
		}
	})
}

// テストのための Catalog が、既定の一覧に、テストのための用途と差し込みの項目と3種類の条件を足して持つことを確かめる。
func TestTestTools_Catalog(t *testing.T) {
	t.Run("テストのための Catalog が既定の一覧に足した項目を持つ", func(t *testing.T) {
		def, c := DefaultCatalog(), testCatalog()
		purposes := []string{}
		for _, p := range c.Purposes {
			purposes = append(purposes, p.Code)
		}
		if want := []string{def.Purposes[0].Code, testPurposeCode}; !slices.Equal(purposes, want) {
			t.Errorf("用途 = %v, want %v", purposes, want)
		}
		keys := []string{}
		for _, p := range c.Placeholders {
			keys = append(keys, p.Key)
		}
		if want := []string{def.Placeholders[0].Key, testPlaceholderKey}; !slices.Equal(keys, want) {
			t.Errorf("差し込みの項目 = %v, want %v", keys, want)
		}
		filters := map[string]FilterValueType{}
		for _, f := range c.Filters {
			filters[f.Key] = f.ValueType
		}
		want := map[string]FilterValueType{
			def.Filters[0].Key: FilterValueChoice,
			testFilterAdmin:    FilterValueNone,
			testFilterSince:    FilterValueDate,
			testFilterOptIn:    FilterValueChoice,
		}
		if len(filters) != len(want) {
			t.Errorf("条件 = %v, want %v", filters, want)
		}
		for key, vt := range want {
			if filters[key] != vt {
				t.Errorf("条件 %s の値の種類 = %q, want %q", key, filters[key], vt)
			}
		}
	})
}

// 利用者を作る関数が、指定の状態の行を作ることを確かめる。
func TestTestTools_MakeUser(t *testing.T) {
	t.Run("利用者を作る関数が指定の状態の行を作る", func(t *testing.T) {
		created := time.Date(2026, 11, 2, 4, 5, 6, 0, time.UTC)
		for _, tc := range []struct {
			name string
			spec userSpec
		}{
			{name: "ゼロの値", spec: userSpec{}},
			{name: "すべてを指定", spec: userSpec{Username: "山田", Unverified: true, OptedOut: true, Suppressed: true, Resumes: 2, Admin: true, CreatedAt: created}},
		} {
			t.Run(tc.name, func(t *testing.T) {
				u := makeUser(t, tc.spec)
				wantName, wantCreated := tc.spec.Username, tc.spec.CreatedAt
				if wantName == "" {
					wantName = "テスト利用者"
				}
				if wantCreated.IsZero() {
					wantCreated = testNow
				}
				var email, name string
				var verified *time.Time
				var optIn bool
				var createdAt time.Time
				if err := testPool.QueryRow(t.Context(),
					"SELECT email, username, email_verified_at, admin_mail_opt_in, created_at FROM users WHERE id = $1", u.ID,
				).Scan(&email, &name, &verified, &optIn, &createdAt); err != nil {
					t.Fatalf("利用者の行を読めません: %v", err)
				}
				if email != u.Email || name != wantName || u.Username != wantName {
					t.Errorf("メールアドレスと名前 = (%q, %q), want (%q, %q)", email, name, u.Email, wantName)
				}
				if (verified == nil) != tc.spec.Unverified {
					t.Errorf("email_verified_at = %v, 確認を済ませていない = %t", verified, tc.spec.Unverified)
				}
				if optIn == tc.spec.OptedOut {
					t.Errorf("admin_mail_opt_in = %t, 受信を止めた = %t", optIn, tc.spec.OptedOut)
				}
				if !createdAt.Equal(wantCreated) {
					t.Errorf("created_at = %v, want %v", createdAt, wantCreated)
				}

				var suppressed bool
				digest := sha256.Sum256([]byte(strings.ToLower(u.Email)))
				if err := testPool.QueryRow(t.Context(),
					"SELECT EXISTS (SELECT 1 FROM mail_suppressions WHERE email_sha256 = $1)", digest[:]).Scan(&suppressed); err != nil {
					t.Fatalf("届かないメールアドレスの表を読めません: %v", err)
				}
				if suppressed != tc.spec.Suppressed {
					t.Errorf("届かないと分かったメールアドレス = %t, want %t", suppressed, tc.spec.Suppressed)
				}

				var resumes int
				if err := testPool.QueryRow(t.Context(), "SELECT count(*) FROM resumes WHERE user_id = $1", u.ID).Scan(&resumes); err != nil {
					t.Fatalf("職務経歴書の行を数えられません: %v", err)
				}
				if resumes != tc.spec.Resumes {
					t.Errorf("職務経歴書の数 = %d, want %d", resumes, tc.spec.Resumes)
				}

				var roles []string
				if err := testPool.QueryRow(t.Context(),
					"SELECT array_agg(r.name ORDER BY r.name) FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = $1", u.ID,
				).Scan(&roles); err != nil {
					t.Fatalf("役割を読めません: %v", err)
				}
				wantRoles := []string{"USER"}
				if tc.spec.Admin {
					wantRoles = []string{"ADMIN", "USER"}
				}
				if !slices.Equal(roles, wantRoles) {
					t.Errorf("役割 = %v, want %v", roles, wantRoles)
				}
			})
		}
	})
}
