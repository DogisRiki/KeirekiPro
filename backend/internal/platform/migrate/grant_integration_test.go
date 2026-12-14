package migrate

import (
	"errors"
	"slices"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// PostgreSQL が返す誤りの番号である。
const (
	codeInsufficientPrivilege = "42501"
	codeInvalidPassword       = "28P01"
)

// grantApp は、テストのデータベース pool に、アプリの利用者 name を GrantApp で用意する。
// 利用者はデータベースをまたいで共有されるので、テストごとに違う名前を使う。
func grantApp(t *testing.T, pool *pgxpool.Pool, name, password string) {
	t.Helper()
	if err := GrantApp(t.Context(), pool, name, password); err != nil {
		t.Fatalf("GrantApp: %v", err)
	}
}

// connectAs は、pool と同じデータベースに、利用者 name でつなぐ。
func connectAs(t *testing.T, pool *pgxpool.Pool, name, password string) (*pgx.Conn, error) {
	t.Helper()
	config := pool.Config().ConnConfig
	config.User, config.Password = name, password
	conn, err := pgx.ConnectConfig(t.Context(), config)
	if err == nil {
		t.Cleanup(func() { _ = conn.Close(t.Context()) })
	}
	return conn, err
}

// mustConnectAs は、connectAs でつなぎ、つなげなければテストを失敗させる。
func mustConnectAs(t *testing.T, pool *pgxpool.Pool, name, password string) *pgx.Conn {
	t.Helper()
	conn, err := connectAs(t, pool, name, password)
	if err != nil {
		t.Fatalf("利用者 %s でつなげません: %v", name, err)
	}
	return conn
}

// migrated は、V1〜V7 を適用したデータベースを作り、管理者の接続を返す。
func migrated(t *testing.T) *pgxpool.Pool {
	t.Helper()
	pool := newDatabase(t)
	if _, err := Run(t.Context(), pool, migrationFS(t), Apply); err != nil {
		t.Fatalf("Run: %v", err)
	}
	return pool
}

// code は、PostgreSQL が返した誤りの番号を返す。誤りが無いか、PostgreSQL の誤りでなければ、空の文字列を返す。
func code(err error) string {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return pgErr.Code
	}
	return ""
}

// 履歴の表を除くすべての表で、アプリの利用者が持つ権限が、読み書きの4つだけであることを確かめる。
func TestGrantApp_OnlyReadsAndWrites(t *testing.T) {
	pool := migrated(t)
	grantApp(t, pool, "app_only_rw", "first-password")

	rows, err := pool.Query(t.Context(), `SELECT c.relname::text, array(
			SELECT p FROM unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) AS p
			WHERE has_table_privilege('app_only_rw', c.oid, p))
		FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'`)
	if err != nil {
		t.Fatalf("権限を読めません: %v", err)
	}
	var table string
	var privileges []string
	count := 0
	if _, err := pgx.ForEachRow(rows, []any{&table, &privileges}, func() error {
		count++
		want := []string{"SELECT", "INSERT", "UPDATE", "DELETE"}
		if table == historyTable {
			want = []string{}
		}
		if !slices.Equal(privileges, want) {
			t.Errorf("表 %s の権限 = %v, want %v", table, privileges, want)
		}
		return nil
	}); err != nil {
		t.Fatalf("権限を読めません: %v", err)
	}
	if count < 2 {
		t.Fatalf("調べた表 = %d, want 2つ以上", count)
	}

	conn := mustConnectAs(t, pool, "app_only_rw", "first-password")
	for _, sql := range []string{
		"CREATE TABLE other (id INT)",
		"ALTER TABLE users ADD COLUMN other INT",
		"DROP TABLE users",
		"TRUNCATE users CASCADE",
		"SELECT * FROM flyway_schema_history",
		"CREATE ROLE other",
	} {
		// 表の持ち主でないことの誤りも、権限が足りないことの誤りと同じ番号である
		if _, err := conn.Exec(t.Context(), sql); code(err) != codeInsufficientPrivilege {
			t.Errorf("%s の誤り = %v, want 権限が足りない誤り(%s)", sql, err, codeInsufficientPrivilege)
		}
	}
}

// マイグレーションで表を足したあとに GrantApp をもう一度呼ぶと、足した表の読み書きと、番号を振る列の行の追加ができることを確かめる。
// 前からある表の行が残ることと、前のパスワードではつなげなくなることも確かめる。
func TestGrantApp_AgainCoversNewTablesAndPassword(t *testing.T) {
	pool := migrated(t)
	grantApp(t, pool, "app_again", "first-password")
	before := mustConnectAs(t, pool, "app_again", "first-password")
	if _, err := before.Exec(t.Context(), "INSERT INTO roles VALUES (gen_random_uuid(), 'KEPT', now(), now())"); err != nil {
		t.Fatalf("行を足せません: %v", err)
	}
	if _, err := pool.Exec(t.Context(), "CREATE TABLE added (id SERIAL PRIMARY KEY, name TEXT)"); err != nil {
		t.Fatalf("表を足せません: %v", err)
	}

	grantApp(t, pool, "app_again", "second-password")

	conn := mustConnectAs(t, pool, "app_again", "second-password")
	for _, sql := range []string{
		"INSERT INTO added (name) VALUES ('a')",
		"UPDATE added SET name = 'b'",
		"DELETE FROM added WHERE name = 'b'",
	} {
		if tag, err := conn.Exec(t.Context(), sql); err != nil || tag.RowsAffected() != 1 {
			t.Errorf("%s = %v, %v, want 1行", sql, tag, err)
		}
	}
	var kept int
	if err := conn.QueryRow(t.Context(), "SELECT count(*) FROM roles WHERE name = 'KEPT'").Scan(&kept); err != nil || kept != 1 {
		t.Errorf("前に足した行 = %d, %v, want 1", kept, err)
	}
	if _, err := connectAs(t, pool, "app_again", "first-password"); code(err) != codeInvalidPassword {
		t.Errorf("前のパスワードの誤り = %v, want パスワードが違う誤り(%s)", err, codeInvalidPassword)
	}
}

// アプリの利用者の名前が管理者と同じときは、管理者のパスワードを変えずに断ることを確かめる。
func TestGrantApp_RejectsAdminName(t *testing.T) {
	pool := newDatabase(t)
	admin := pool.Config().ConnConfig
	if err := GrantApp(t.Context(), pool, admin.User, "other-password"); !errors.Is(err, ErrSameUser) {
		t.Errorf("GrantApp の誤り = %v, want %v", err, ErrSameUser)
	}
	mustConnectAs(t, pool, admin.User, admin.Password)
}

// 権限を付けられないときは誤りを返し、作りかけの利用者を残さないことを確かめる。履歴の表が無いデータベースで失敗させる。
func TestGrantApp_FailureLeavesNoUser(t *testing.T) {
	pool := newDatabase(t)
	if err := GrantApp(t.Context(), pool, "app_failed", "first-password"); err == nil {
		t.Error("GrantApp の誤り = nil, want 権限を付けられない誤り")
	}
	var exists bool
	if err := pool.QueryRow(t.Context(), "SELECT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_failed')").Scan(&exists); err != nil || exists {
		t.Errorf("利用者が残っている = %t, %v, want false", exists, err)
	}
}

// データベースが保存するパスワードの検証子が、平文を含まず、PostgreSQL の既定と同じ SCRAM-SHA-256 の形であることを確かめる。
func TestScramVerifier_IsStoredAsIs(t *testing.T) {
	pool := migrated(t)
	grantApp(t, pool, "app_verifier", "first-password")
	if _, err := pool.Exec(t.Context(), "CREATE ROLE app_native LOGIN PASSWORD 'first-password'"); err != nil {
		t.Fatalf("比べる利用者を作れません: %v", err)
	}
	const shape = `SELECT regexp_replace(rolpassword, '[A-Za-z0-9+/]{20,}', 'X', 'g') FROM pg_authid WHERE rolname = $1`
	var got, want string
	if err := pool.QueryRow(t.Context(), shape, "app_verifier").Scan(&got); err != nil {
		t.Fatalf("検証子を読めません: %v", err)
	}
	if err := pool.QueryRow(t.Context(), shape, "app_native").Scan(&want); err != nil {
		t.Fatalf("比べる検証子を読めません: %v", err)
	}
	if got != want {
		t.Errorf("検証子の形 = %q, want %q", got, want)
	}
}
