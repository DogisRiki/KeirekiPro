package auth

import (
	"errors"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

// sampleBcryptHash は、bcrypt のハッシュの形をまねた値である。本物のパスワードのハッシュではない。
const sampleBcryptHash = "$2a$10$hashhashhash"

// sampleRegistration は、記録の形を確かめるための見本の記録である。
func sampleRegistration() pendingRegistration {
	return pendingRegistration{
		ID:           uuid.MustParse("11111111-2222-3333-4444-555555555555"),
		Email:        "taro@example.com",
		PasswordHash: sampleBcryptHash,
		Username:     "山田太郎\U0001F600",
		CreatedAt:    time.Date(2026, 10, 29, 4, 45, 30, 123456000, time.UTC),
	}
}

// uniqueEmail は、テストごとに違うメールアドレスを返す。
func uniqueEmail() string {
	return "pending-" + uuid.NewString() + "@example.com"
}

// TestRegistration_RecordShape は、記録を JSON にして置き、集合の要素に記録の ID を文字列のまま置いて、
// どちらにも有効な時間が付くことと、置いた記録を読めることを確かめる(要件4.2)。
func TestRegistration_RecordShape(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	r := sampleRegistration()
	key := "pending-registration:" + r.ID.String()
	emailKey := "pending-registration:email:" + r.Email
	t.Cleanup(func() { _ = client.Del(ctx, key, emailKey).Err() })

	if err := s.savePendingRegistration(ctx, r, registrationLifetime); err != nil {
		t.Fatalf("savePendingRegistration: %v", err)
	}
	want := `{"id":"11111111-2222-3333-4444-555555555555","email":"taro@example.com","passwordHash":"$2a$10$hashhashhash",` +
		`"username":"山田太郎😀","createdAt":"2026-10-29T04:45:30.123456Z"}`
	if got := rawValue(t, client, key); got != want {
		t.Errorf("記録の値 = %s\nwant %s", got, want)
	}
	if got, want := setMembers(t, client, emailKey), []string{r.ID.String()}; !slices.Equal(got, want) {
		t.Errorf("集合の要素 = %v, want %v", got, want)
	}
	assertTTL(t, client, key, 24*time.Hour)
	assertTTL(t, client, emailKey, 24*time.Hour)

	got, ok, err := s.findPendingRegistration(ctx, r.ID)
	if err != nil || !ok {
		t.Fatalf("findPendingRegistration = %v, %v", ok, err)
	}
	if got != r {
		t.Errorf("記録 = %+v, want %+v", got, r)
	}

	// 同じ ID で置き直すと上書きする
	r.Username = "上書き"
	if err := s.savePendingRegistration(ctx, r, registrationLifetime); err != nil {
		t.Fatalf("savePendingRegistration: %v", err)
	}
	got, _, err = s.findPendingRegistration(ctx, r.ID)
	if err != nil || got.Username != "上書き" {
		t.Errorf("上書きした記録の利用者の名前 = %q, %v", got.Username, err)
	}
	if n := len(setMembers(t, client, emailKey)); n != 1 {
		t.Errorf("集合の要素の数 = %d, want 1", n)
	}
}

// TestRegistration_CreatedAt は、作った日時を、ナノ秒まで、世界標準時に直して読めることと、
// 作った日時の無い記録では createdAt を書かないことを確かめる。
func TestRegistration_CreatedAt(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	created := time.Date(2026, 11, 11, 16, 8, 40, 334660199, time.FixedZone("JST", 9*60*60))
	r := pendingRegistration{ID: uuid.New(), Email: uniqueEmail(), PasswordHash: "h", Username: "u", CreatedAt: created}
	if err := s.savePendingRegistration(ctx, r, time.Minute); err != nil {
		t.Fatal(err)
	}
	got, _, err := s.findPendingRegistration(ctx, r.ID)
	if err != nil || !got.CreatedAt.Equal(created) || got.CreatedAt.Location() != time.UTC {
		t.Errorf("読んだ作った日時 = %v, %v, want %v を世界標準時で", got.CreatedAt, err, created.UTC())
	}

	noTime := pendingRegistration{ID: uuid.New(), Email: uniqueEmail(), PasswordHash: "h", Username: "u"}
	if err := s.savePendingRegistration(ctx, noTime, time.Minute); err != nil {
		t.Fatal(err)
	}
	want := `{"id":"` + noTime.ID.String() + `","email":"` + noTime.Email + `","passwordHash":"h","username":"u"}`
	if got := rawValue(t, client, "pending-registration:"+noTime.ID.String()); got != want {
		t.Errorf("記録の値 = %s, want %s", got, want)
	}
}

// TestRegistration_FindByEmailMax5 は、メールアドレスの記録を、作った日時の新しい順に最大5件返し、
// 有効な時間で消えた記録の ID を集合から取り除くことを確かめる(要件4.2)。
func TestRegistration_FindByEmailMax5(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	email := uniqueEmail()
	emailKey := "pending-registration:email:" + email
	base := time.Date(2026, 11, 11, 0, 0, 0, 0, time.UTC)
	regs := make([]pendingRegistration, 7)
	for i := range regs {
		regs[i] = pendingRegistration{ID: uuid.New(), Email: email, PasswordHash: "h" + strconv.Itoa(i), Username: "u", CreatedAt: base.Add(time.Duration(i) * time.Minute)}
	}
	for _, i := range []int{3, 0, 6, 1, 5, 2, 4} {
		if err := s.savePendingRegistration(ctx, regs[i], time.Minute); err != nil {
			t.Fatal(err)
		}
	}
	other := pendingRegistration{ID: uuid.New(), Email: uniqueEmail(), PasswordHash: "h", Username: "u", CreatedAt: base.Add(time.Hour)}
	if err := s.savePendingRegistration(ctx, other, time.Minute); err != nil {
		t.Fatal(err)
	}
	// 有効な時間で消えた記録の ID
	expired := uuid.NewString()
	if err := client.SAdd(ctx, emailKey, expired).Err(); err != nil {
		t.Fatal(err)
	}

	got, err := s.findPendingRegistrationsByEmail(ctx, email, maxPendingRegistrations)
	if err != nil {
		t.Fatalf("findPendingRegistrationsByEmail: %v", err)
	}
	want := []pendingRegistration{regs[6], regs[5], regs[4], regs[3], regs[2]}
	if !slices.Equal(got, want) {
		t.Errorf("記録 = %+v\nwant %+v", got, want)
	}
	members := setMembers(t, client, emailKey)
	if len(members) != 7 || slices.Contains(members, expired) {
		t.Errorf("集合の要素 = %v, want 消えた記録の ID を除いた7件", members)
	}

	all, err := s.findPendingRegistrationsByEmail(ctx, email, 10)
	if err != nil || len(all) != 7 || all[6] != regs[0] {
		t.Errorf("上限10の結果 = %d 件, %v", len(all), err)
	}
	none, err := s.findPendingRegistrationsByEmail(ctx, uniqueEmail(), maxPendingRegistrations)
	if err != nil || none == nil || len(none) != 0 {
		t.Errorf("記録の無いメールアドレスの結果 = %v, %v, want 空の並び", none, err)
	}
}

// TestRegistration_FindByEmailCreatedAtMissing は、作った日時の無い記録を、最も古い記録として並べることを確かめる。
// 作った日時の無い記録は書かないが、そうした記録を読んだときも並べられるようにする。
func TestRegistration_FindByEmailCreatedAtMissing(t *testing.T) {
	ctx := t.Context()
	s, _ := newRedisService(t)
	email := uniqueEmail()
	noDate := pendingRegistration{ID: uuid.New(), Email: email, PasswordHash: "h", Username: "u"}
	dated := pendingRegistration{ID: uuid.New(), Email: email, PasswordHash: "h", Username: "u", CreatedAt: time.Date(2026, 11, 11, 7, 8, 40, 0, time.UTC)}
	for _, r := range []pendingRegistration{noDate, dated} {
		if err := s.savePendingRegistration(ctx, r, time.Minute); err != nil {
			t.Fatal(err)
		}
	}
	got, err := s.findPendingRegistrationsByEmail(ctx, email, maxPendingRegistrations)
	if err != nil || !slices.Equal(got, []pendingRegistration{dated, noDate}) {
		t.Errorf("結果 = %+v, %v, want 作った日時のある記録、無い記録の順", got, err)
	}
}

// TestRegistration_FindByEmailMembers は、集合の要素を UUID として読み、
// UUID として読めない要素を誤りにすることを確かめる。
func TestRegistration_FindByEmailMembers(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	for _, member := range []string{`zz`, `123`, uuid.NewString() + `0`, `"` + uuid.NewString()} {
		email := uniqueEmail()
		if err := client.SAdd(ctx, "pending-registration:email:"+email, member).Err(); err != nil {
			t.Fatal(err)
		}
		if _, err := s.findPendingRegistrationsByEmail(ctx, email, maxPendingRegistrations); err == nil {
			t.Errorf("要素 %s で誤りにならない", member)
		}
	}
	// uuid.Parse が読む形の要素は読み、記録は小文字のキーで探す。大文字、ハイフンの無い形、波括弧で囲んだ形は、
	// backend が書かない形である
	for _, form := range []func(string) string{
		func(id string) string { return id },
		strings.ToUpper,
		func(id string) string { return strings.ReplaceAll(id, "-", "") },
		func(id string) string { return "{" + id + "}" },
	} {
		r := pendingRegistration{ID: uuid.New(), Email: uniqueEmail(), PasswordHash: "h", Username: "u", CreatedAt: time.Now().UTC()}
		if err := s.savePendingRegistration(ctx, r, time.Minute); err != nil {
			t.Fatal(err)
		}
		emailKey := "pending-registration:email:" + r.Email
		if err := client.Del(ctx, emailKey).Err(); err != nil {
			t.Fatal(err)
		}
		member := form(r.ID.String())
		if err := client.SAdd(ctx, emailKey, member).Err(); err != nil {
			t.Fatal(err)
		}
		got, err := s.findPendingRegistrationsByEmail(ctx, r.Email, maxPendingRegistrations)
		if err != nil || len(got) != 1 || got[0].ID != r.ID {
			t.Errorf("要素 %s の結果 = %+v, %v", member, got, err)
		}
	}
	// 記録の無い要素は、置かれた形のまま集合から除く
	email := uniqueEmail()
	if err := client.SAdd(ctx, "pending-registration:email:"+email, uuid.NewString()).Err(); err != nil {
		t.Fatal(err)
	}
	if got, err := s.findPendingRegistrationsByEmail(ctx, email, maxPendingRegistrations); err != nil || len(got) != 0 {
		t.Errorf("記録の無い要素の結果 = %+v, %v, want 空", got, err)
	}
	if n := len(setMembers(t, client, "pending-registration:email:"+email)); n != 0 {
		t.Errorf("集合の要素の数 = %d, want 0", n)
	}
}

// TestRegistration_Extend24h は、記録とメールアドレスの集合の有効な時間を置き直し、
// 無い記録では何もしないことを確かめる(要件4.2)。
func TestRegistration_Extend24h(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	r := pendingRegistration{ID: uuid.New(), Email: uniqueEmail(), PasswordHash: "h", Username: "u", CreatedAt: time.Now()}
	key := "pending-registration:" + r.ID.String()
	emailKey := "pending-registration:email:" + r.Email
	if err := s.savePendingRegistration(ctx, r, time.Hour); err != nil {
		t.Fatal(err)
	}
	if err := s.extendPendingRegistration(ctx, r.ID, registrationLifetime); err != nil {
		t.Fatalf("extendPendingRegistration: %v", err)
	}
	assertTTL(t, client, key, 24*time.Hour)
	assertTTL(t, client, emailKey, 24*time.Hour)

	// 記録が無ければ、集合の有効な時間を変えない
	if err := client.Del(ctx, key).Err(); err != nil {
		t.Fatal(err)
	}
	if err := client.Expire(ctx, emailKey, time.Hour).Err(); err != nil {
		t.Fatal(err)
	}
	if err := s.extendPendingRegistration(ctx, r.ID, registrationLifetime); err != nil {
		t.Fatalf("extendPendingRegistration: %v", err)
	}
	assertTTL(t, client, emailKey, time.Hour)
	if keyExists(t, client, key) {
		t.Error("無い記録が置かれた")
	}
	if err := s.extendPendingRegistration(ctx, r.ID, 0); err == nil {
		t.Error("有効な時間が0で誤りにならない")
	}
}

// TestRegistration_Delete は、記録を消し、メールアドレスの集合から記録の ID だけを除くことを確かめる。
func TestRegistration_Delete(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	email := uniqueEmail()
	a := pendingRegistration{ID: uuid.New(), Email: email, PasswordHash: "h", Username: "u", CreatedAt: time.Now()}
	b := pendingRegistration{ID: uuid.New(), Email: email, PasswordHash: "h", Username: "u", CreatedAt: time.Now()}
	for _, r := range []pendingRegistration{a, b} {
		if err := s.savePendingRegistration(ctx, r, time.Minute); err != nil {
			t.Fatal(err)
		}
	}
	if err := s.deletePendingRegistration(ctx, a); err != nil {
		t.Fatalf("deletePendingRegistration: %v", err)
	}
	if keyExists(t, client, "pending-registration:"+a.ID.String()) {
		t.Error("消した記録が残った")
	}
	if got := setMembers(t, client, "pending-registration:email:"+email); !slices.Equal(got, []string{b.ID.String()}) {
		t.Errorf("集合の要素 = %v, want もう1つの記録の ID だけ", got)
	}
}

// registrationCases は、記録の値 inner を置いたときに、backend が読む記録である。
// __ID__ は記録のキーの ID に置き換える。want が nil のときは、encoding/json で記録として読めないか、ID が無いので、
// 無い記録として扱う。backend が書くのは最初の2つの形だけで、ほかは backend が書かない形である。
var registrationCases = []struct {
	name, inner string
	want        *pendingRegistration
}{
	{"9桁の作った日時", `{"id":"__ID__","email":"e","passwordHash":"h","username":"u","createdAt":"2026-11-11T07:08:40.334660199Z"}`, &pendingRegistration{Email: "e", PasswordHash: "h", Username: "u", CreatedAt: time.Date(2026, 11, 11, 7, 8, 40, 334660199, time.UTC)}},
	{"秒より細かい部分が無い", `{"id":"__ID__","createdAt":"2026-11-11T07:08:40Z"}`, &pendingRegistration{CreatedAt: time.Date(2026, 11, 11, 7, 8, 40, 0, time.UTC)}},
	{"秒より細かい部分が1桁", `{"id":"__ID__","createdAt":"2026-11-11T07:08:40.1Z"}`, &pendingRegistration{CreatedAt: time.Date(2026, 11, 11, 7, 8, 40, 100000000, time.UTC)}},
	{"時差の付いた日時", `{"id":"__ID__","createdAt":"2026-11-11T16:08:40+09:00"}`, &pendingRegistration{CreatedAt: time.Date(2026, 11, 11, 7, 8, 40, 0, time.UTC)}},
	{"作った日時が null", `{"id":"__ID__","createdAt":null}`, &pendingRegistration{}},
	{"作った日時が無い", `{"id":"__ID__"}`, &pendingRegistration{}},
	{"パスワードのハッシュが null", `{"id":"__ID__","passwordHash":null}`, &pendingRegistration{}},
	{"知らない項目", `{"id":"__ID__","x":1}`, &pendingRegistration{}},
	{"小文字の t と z", `{"id":"__ID__","createdAt":"2026-11-11t07:08:40z"}`, nil},
	{"秒の数", `{"id":"__ID__","createdAt":1762844920}`, nil},
	{"秒の数の文字列", `{"id":"__ID__","createdAt":"1762844920"}`, nil},
	{"作った日時が空の文字列", `{"id":"__ID__","createdAt":""}`, nil},
	{"作った日時の前に空白", `{"id":"__ID__","createdAt":" 2026-11-11T07:08:40Z"}`, nil},
	{"時差の無い日時", `{"id":"__ID__","createdAt":"2026-11-11T07:08:40"}`, nil},
	{"日時でない文字列", `{"id":"__ID__","createdAt":"x"}`, nil},
	{"作った日時が真偽", `{"id":"__ID__","createdAt":true}`, nil},
	{"パスワードのハッシュが数", `{"id":"__ID__","passwordHash":5}`, nil},
	{"パスワードのハッシュがオブジェクト", `{"id":"__ID__","passwordHash":{}}`, nil},
	{"利用者の名前が真偽", `{"id":"__ID__","username":true}`, nil},
	{"ID が無い", `{"email":"e"}`, nil},
	{"ID が全部 0", `{"id":"00000000-0000-0000-0000-000000000000","email":"e"}`, nil},
	{"ID が UUID でない", `{"id":"zz"}`, nil},
	{"あとの文字", `{"id":"__ID__"}}`, nil},
	{"値が null", `null`, nil},
	{"並び", `[1]`, nil},
	{"空", ``, nil},
}

// TestRegistration_ReadsRecord は、記録の JSON を encoding/json で読み、読めない記録と ID の無い記録を、
// 無い記録として扱うことを確かめる。
func TestRegistration_ReadsRecord(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	for _, tt := range registrationCases {
		t.Run(tt.name, func(t *testing.T) {
			id := uuid.New()
			inner := strings.ReplaceAll(tt.inner, "__ID__", id.String())
			if err := client.Set(ctx, "pending-registration:"+id.String(), inner, time.Minute).Err(); err != nil {
				t.Fatal(err)
			}
			got, ok, err := s.findPendingRegistration(ctx, id)
			if err != nil {
				t.Fatalf("findPendingRegistration: %v", err)
			}
			if tt.want == nil {
				if ok {
					t.Errorf("記録 = %+v, want 読めない", got)
				}
				return
			}
			want := *tt.want
			want.ID = id
			if !ok || got != want {
				t.Errorf("記録 = %+v, %v, want %+v", got, ok, want)
			}
		})
	}
	t.Run("読めない記録は集合から除く", func(t *testing.T) {
		id := uuid.New()
		email := uniqueEmail()
		if err := client.Set(ctx, "pending-registration:"+id.String(), `{"id":"`+id.String()+`","createdAt":"x"}`, time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
		if err := client.SAdd(ctx, "pending-registration:email:"+email, id.String()).Err(); err != nil {
			t.Fatal(err)
		}
		got, err := s.findPendingRegistrationsByEmail(ctx, email, maxPendingRegistrations)
		if err != nil || len(got) != 0 {
			t.Errorf("結果 = %+v, %v, want 空", got, err)
		}
		if n := len(setMembers(t, client, "pending-registration:email:"+email)); n != 0 {
			t.Errorf("集合の要素の数 = %d, want 0", n)
		}
	})
}

// TestRegistration_ValueForms は、JSON のオブジェクトでない記録の値を無い記録とし、誤りにしないことを確かめる。
// 無い記録として扱うので、メールアドレスで読むと集合から除き、有効な時間は置き直さない。
func TestRegistration_ValueForms(t *testing.T) {
	ctx := t.Context()
	s, client := newRedisService(t)
	cases := []struct {
		name, value string
		wantOK      bool
	}{
		{"JSON のオブジェクトの記録", `{"id":"__ID__","email":"__EMAIL__"}`, true},
		{"記録を JSON の文字列にしたもの", `"{\"id\":\"__ID__\",\"email\":\"__EMAIL__\"}"`, false},
		{"値が null", `null`, false},
		{"値が数", `5`, false},
		{"値が JSON でない", `abc`, false},
		{"値が閉じていない JSON", `{`, false},
	}
	for _, tt := range cases {
		t.Run(tt.name, func(t *testing.T) {
			id := uuid.New()
			email := uniqueEmail()
			key := "pending-registration:" + id.String()
			value := strings.NewReplacer("__ID__", id.String(), "__EMAIL__", email).Replace(tt.value)
			if err := client.Set(ctx, key, value, time.Minute).Err(); err != nil {
				t.Fatal(err)
			}
			got, ok, err := s.findPendingRegistration(ctx, id)
			if ok != tt.wantOK || err != nil {
				t.Errorf("findPendingRegistration = %+v, %v, %v, want 読める %v, 誤り無し", got, ok, err, tt.wantOK)
			}
			if tt.wantOK && (got.ID != id || got.Email != email) {
				t.Errorf("記録 = %+v, want ID %s とメールアドレス %s", got, id, email)
			}
			if err := client.SAdd(ctx, "pending-registration:email:"+email, id.String()).Err(); err != nil {
				t.Fatal(err)
			}
			found, err := s.findPendingRegistrationsByEmail(ctx, email, maxPendingRegistrations)
			if err != nil || (len(found) == 1) != tt.wantOK {
				t.Errorf("findPendingRegistrationsByEmail = %+v, %v, want 読める %v, 誤り無し", found, err, tt.wantOK)
			}
			if err := s.extendPendingRegistration(ctx, id, time.Hour); err != nil {
				t.Errorf("extendPendingRegistration = %v, want nil", err)
			}
			if ttl := client.TTL(ctx, key).Val(); (ttl > time.Minute) != tt.wantOK {
				t.Errorf("有効な時間 = %v, want 置き直した %v", ttl, tt.wantOK)
			}
		})
	}
}

// TestRegistration_RedisErrors は、Redis の誤りを包んで返すことを確かめる。
func TestRegistration_RedisErrors(t *testing.T) {
	ctx := t.Context()
	closed := redisstore.New(redisstore.Options{Addr: testRedisAddr})
	if err := closed.Close(); err != nil {
		t.Fatal(err)
	}
	s := New(Deps{Redis: closed})
	r := sampleRegistration()
	checks := map[string]error{
		"save":   s.savePendingRegistration(ctx, r, time.Minute),
		"delete": s.deletePendingRegistration(ctx, r),
		"extend": s.extendPendingRegistration(ctx, r.ID, time.Minute),
	}
	_, _, checks["find"] = s.findPendingRegistration(ctx, r.ID)
	_, checks["findByEmail"] = s.findPendingRegistrationsByEmail(ctx, r.Email, maxPendingRegistrations)
	for name, err := range checks {
		if !errors.Is(err, redis.ErrClosed) {
			t.Errorf("%s の誤り = %v, want redis.ErrClosed を包む", name, err)
		}
	}
}
