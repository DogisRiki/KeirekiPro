package migrate

import (
	"fmt"
	"io/fs"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Flyway が開発環境のデータベースに書いた V1〜V7 の履歴と同じ行を、testcontainers-go の Postgres に作り、
// Go 版が ValidateOnly で同じ履歴を引き継ぎ、V8 から後を未適用の版として返すことを確かめる。
func TestValidateOnly_FlywayWrittenHistory(t *testing.T) {
	pool := newDatabase(t)
	writeFlywayHistory(t, pool, flywayHistory)

	result, err := Run(t.Context(), pool, migrationFS(t), ValidateOnly)
	if err != nil {
		t.Fatalf("Run: %v", err)
	}
	if !slices.Equal(result.Validated, allVersions[:7]) || !slices.Equal(result.Pending, allVersions[7:]) || len(result.Applied) != 0 {
		t.Errorf("Run の結果 = %+v, want Validated %v と Pending %v", result, allVersions[:7], allVersions[7:])
	}
}

func TestApply_EmptyDBThenValidate(t *testing.T) {
	pool := newDatabase(t)

	applied, err := Run(t.Context(), pool, migrationFS(t), Apply)
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	if !slices.Equal(applied.Applied, allVersions) {
		t.Errorf("Apply の結果 = %+v, want Applied %v", applied, allVersions)
	}
	validated, err := Run(t.Context(), pool, migrationFS(t), ValidateOnly)
	if err != nil {
		t.Fatalf("ValidateOnly: %v", err)
	}
	if !slices.Equal(validated.Validated, allVersions) || len(validated.Pending) != 0 {
		t.Errorf("ValidateOnly の結果 = %+v, want Validated %v だけ", validated, allVersions)
	}

	withV17 := withNextMigration(t)
	t.Run("Go 版が書いた履歴の続きとして V17 を適用する", func(t *testing.T) {
		assertAppliesNext(t, pool, withV17, allVersions, []string{"17"})
	})
	t.Run("Flyway が書いた履歴の続きとして V8 から V17 までを適用する", func(t *testing.T) {
		assertAppliesNext(t, flywayMigratedToV7(t), withV17, allVersions[:7], []string{"8", "9", "10", "11", "12", "13", "14", "15", "16", "17"})
	})
}

func withNextMigration(t *testing.T) fs.FS {
	t.Helper()
	files := copyMigrations(t, func(string) bool { return true })
	files["V17__create_next_table.sql"] = &fstest.MapFile{Data: []byte("CREATE TABLE next_table (id INT PRIMARY KEY);\n")}
	return files
}

// V8 は V1 の表を参照するので、履歴の行だけでなく、V1〜V7 の表も作っておく。
func flywayMigratedToV7(t *testing.T) *pgxpool.Pool {
	t.Helper()
	pool := newDatabase(t)
	if _, err := Run(t.Context(), pool, upToV7(t), Apply); err != nil {
		t.Fatalf("V1〜V7 の Apply: %v", err)
	}
	if _, err := pool.Exec(t.Context(), `DROP TABLE flyway_schema_history`); err != nil {
		t.Fatalf("履歴の表を消せません: %v", err)
	}
	writeFlywayHistory(t, pool, flywayHistory)
	return pool
}

func upToV7(t *testing.T) fs.FS {
	t.Helper()
	return copyMigrations(t, func(name string) bool {
		version, _, _ := strings.Cut(name, "__")
		return slices.Contains(allVersions[:7], strings.TrimPrefix(version, "V"))
	})
}

func copyMigrations(t *testing.T, keep func(name string) bool) fstest.MapFS {
	t.Helper()
	files := fstest.MapFS{}
	entries, err := fs.ReadDir(migrationFS(t), ".")
	if err != nil {
		t.Fatalf("マイグレーションのファイルを読めません: %v", err)
	}
	for _, entry := range entries {
		if !keep(entry.Name()) {
			continue
		}
		data, err := fs.ReadFile(migrationFS(t), entry.Name())
		if err != nil {
			t.Fatalf("%s を読めません: %v", entry.Name(), err)
		}
		files[entry.Name()] = &fstest.MapFile{Data: data}
	}
	return files
}

func assertAppliesNext(t *testing.T, pool *pgxpool.Pool, files fs.FS, validated, applied []string) {
	t.Helper()
	result, err := Run(t.Context(), pool, files, Apply)
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	if !slices.Equal(result.Applied, applied) || !slices.Equal(result.Validated, validated) {
		t.Errorf("Apply の結果 = %+v, want Validated %v と Applied %v", result, validated, applied)
	}
	if !tableExists(t, pool, "next_table") {
		t.Error("V17 の表 next_table がありません")
	}
	rows := readHistoryRows(t, pool)
	if want := len(validated) + len(applied); len(rows) != want {
		t.Fatalf("履歴の行 = %v, want %d行", rows, want)
	}
	for i, version := range applied {
		rank := len(validated) + i + 1
		if line := rows[rank-1]; !strings.HasPrefix(line, fmt.Sprintf("%d|%s|", rank, version)) || !strings.HasSuffix(line, "|t") {
			t.Errorf("%d行目の履歴 = %q, want %d番目の成功した V%s の行", rank, line, rank, version)
		}
	}
	if last := rows[len(rows)-1]; !strings.Contains(last, "|create next table|SQL|V17__create_next_table.sql|") {
		t.Errorf("最後の履歴 = %q, want V17 の行", last)
	}
	again, err := Run(t.Context(), pool, files, ValidateOnly)
	if want := append(slices.Clone(validated), applied...); err != nil || !slices.Equal(again.Validated, want) || len(again.Pending) != 0 {
		t.Errorf("適用のあとの ValidateOnly = (%+v, %v), want Validated %v", again, err, want)
	}
}

// V8 が、今いる利用者を管理者からの重要な連絡でないメールを受け取る設定にすることを確かめる。
func TestApply_V8OptsInExistingUsers(t *testing.T) {
	t.Run("V7 までで作った利用者の admin_mail_opt_in が V8 のあとに真になる", func(t *testing.T) {
		pool := newDatabase(t)
		if result, err := Run(t.Context(), pool, upToV7(t), Apply); err != nil || !slices.Equal(result.Applied, allVersions[:7]) {
			t.Fatalf("V1〜V7 の Apply = (%+v, %v), want Applied %v", result, err, allVersions[:7])
		}
		id := uuid.New()
		if _, err := pool.Exec(t.Context(), `INSERT INTO users (id, created_at, updated_at) VALUES ($1, now(), now())`, id); err != nil {
			t.Fatalf("利用者の行を足せません: %v", err)
		}

		if result, err := Run(t.Context(), pool, migrationFS(t), Apply); err != nil || !slices.Equal(result.Applied, allVersions[7:]) {
			t.Fatalf("V8 から後の Apply = (%+v, %v), want Applied %v", result, err, allVersions[7:])
		}
		var optIn bool
		if err := pool.QueryRow(t.Context(), `SELECT admin_mail_opt_in FROM users WHERE id = $1`, id).Scan(&optIn); err != nil {
			t.Fatalf("受信の設定を読めません: %v", err)
		}
		if !optIn {
			t.Error("admin_mail_opt_in = false, want true")
		}
	})
}

// V8 の表が、利用者を消しても送った記録の行を残し、利用者の欄だけを NULL にすることを確かめる。
func TestApply_V8KeepsRowsOfDeletedUsers(t *testing.T) {
	t.Run("利用者を消すと宛先の行と送信の行の利用者の欄が NULL になり、行が残る", func(t *testing.T) {
		pool := newDatabase(t)
		if _, err := Run(t.Context(), pool, migrationFS(t), Apply); err != nil {
			t.Fatalf("Apply: %v", err)
		}
		user, announcement := uuid.New(), uuid.New()
		for _, stmt := range []struct {
			sql  string
			args []any
		}{
			{`INSERT INTO users (id, created_at, updated_at) VALUES ($1, now(), now())`, []any{user}},
			{`INSERT INTO announcement_templates (id, name, subject, body, important, created_by, updated_by, created_at, updated_at)
				VALUES ($1, '終了の知らせ', '件名', '本文', TRUE, $2, $2, now(), now())`, []any{uuid.New(), user}},
			{`INSERT INTO announcements (id, status, channel, purpose_code, audience, scheduled_at,
				created_by, cancelled_by, withdrawn_by, created_at)
				VALUES ($1, 'sent', 'both', 'service_end', 'selected', now(), $2, $2, $2, now())`, []any{announcement, user}},
			{`INSERT INTO announcement_selected_users (id, announcement_id, user_id) VALUES ($1, $2, $3)`, []any{uuid.New(), announcement, user}},
			{`INSERT INTO announcement_recipients (id, announcement_id, user_id, mail_status, notice_target, updated_at)
				VALUES ($1, $2, $3, 'delivered', TRUE, now())`, []any{uuid.New(), announcement, user}},
			{`INSERT INTO notice_reads (id, announcement_id, user_id, read_at) VALUES ($1, $2, $3, now())`, []any{uuid.New(), announcement, user}},
		} {
			if _, err := pool.Exec(t.Context(), stmt.sql, stmt.args...); err != nil {
				t.Fatalf("行を足せません: %v\n%s", err, stmt.sql)
			}
		}

		if _, err := pool.Exec(t.Context(), `DELETE FROM users WHERE id = $1`, user); err != nil {
			t.Fatalf("利用者を消せません: %v", err)
		}

		for _, check := range []struct{ table, columns string }{
			{"announcement_templates", "created_by IS NULL AND updated_by IS NULL"},
			{"announcements", "created_by IS NULL AND cancelled_by IS NULL AND withdrawn_by IS NULL"},
			{"announcement_selected_users", "user_id IS NULL"},
			{"announcement_recipients", "user_id IS NULL AND mail_status = 'delivered'"},
			{"notice_reads", "user_id IS NULL"},
		} {
			var total, nulled int
			query := fmt.Sprintf(`SELECT count(*), count(*) FILTER (WHERE %s) FROM %s`, check.columns, check.table)
			if err := pool.QueryRow(t.Context(), query).Scan(&total, &nulled); err != nil {
				t.Fatalf("%s を読めません: %v", check.table, err)
			}
			if total != 1 || nulled != 1 {
				t.Errorf("%s の行の数 = %d、利用者の欄が NULL の行の数 = %d, want どちらも1", check.table, total, nulled)
			}
		}
	})
}

// V11 の前に作った送信と、notice_display_until_time を知らない版が V11 のあとに作る送信が、表示を終える日の 23:59 まで
// お知らせを出す時刻を持つことを確かめる。
func TestApply_V11KeepsNoticesUntilEndOfDay(t *testing.T) {
	pool := newDatabase(t)
	v11 := slices.Index(allVersions, "11")
	upToV10 := copyMigrations(t, func(name string) bool {
		version, _, _ := strings.Cut(name, "__")
		return slices.Contains(allVersions[:v11], strings.TrimPrefix(version, "V"))
	})
	if result, err := Run(t.Context(), pool, upToV10, Apply); err != nil || !slices.Equal(result.Applied, allVersions[:v11]) {
		t.Fatalf("V1〜V10 の Apply = (%+v, %v), want Applied %v", result, err, allVersions[:v11])
	}
	insert := func() uuid.UUID {
		t.Helper()
		id := uuid.New()
		if _, err := pool.Exec(t.Context(), `INSERT INTO announcements (id, status, channel, purpose_code, audience,
			notice_title, notice_body, notice_display_until, scheduled_at, created_at)
			VALUES ($1, 'sent', 'notice', 'service_end', 'all', '題名', '本文', '2026-12-28', now(), now())`, id); err != nil {
			t.Fatalf("送信の行を足せません: %v", err)
		}
		return id
	}

	before := insert()
	if _, err := Run(t.Context(), pool, migrationFS(t), Apply); err != nil {
		t.Fatalf("V11 から後の Apply: %v", err)
	}
	after := insert()

	for name, id := range map[string]uuid.UUID{"V11 の前に作った送信": before, "時刻を知らない版が作った送信": after} {
		var until string
		if err := pool.QueryRow(t.Context(), `SELECT to_char(notice_display_until + notice_display_until_time, 'YYYY-MM-DD HH24:MI:SS')
			FROM announcements WHERE id = $1`, id).Scan(&until); err != nil {
			t.Fatalf("%s の表示を終える日時を読めません: %v", name, err)
		}
		if until != "2026-12-28 23:59:00" {
			t.Errorf("%s の表示を終える日時 = %s, want 2026-12-28 23:59:00", name, until)
		}
	}
}
