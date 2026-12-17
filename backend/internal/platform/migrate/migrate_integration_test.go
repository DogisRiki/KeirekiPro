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
// Go 版が ValidateOnly で同じ履歴を引き継ぎ、V8 を未適用の版として返すことを確かめる。
func TestValidateOnly_FlywayWrittenHistory(t *testing.T) {
	pool := newDatabase(t)
	writeFlywayHistory(t, pool, flywayHistory)

	result, err := Run(t.Context(), pool, migrationFS(t), ValidateOnly)
	if err != nil {
		t.Fatalf("Run: %v", err)
	}
	if !slices.Equal(result.Validated, allVersions[:7]) || !slices.Equal(result.Pending, []string{"8"}) || len(result.Applied) != 0 {
		t.Errorf("Run の結果 = %+v, want Validated %v と Pending [8]", result, allVersions[:7])
	}
}

// 空のデータベースに、backend のモジュールに埋め込んだ V1〜V8 を Apply で適用し、ValidateOnly で同じ履歴を確かめられることを確かめる。
// 続けて、V9 を足したファイルで Apply を動かし、履歴の続きとして V9 だけを適用することを確かめる。
// Flyway が書いた V1〜V7 の履歴の続きとしては、V8 と V9 の2つを適用することを確かめる。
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

	withV9 := withNextMigration(t)
	t.Run("Go 版が書いた履歴の続きとして V9 を適用する", func(t *testing.T) {
		assertAppliesNext(t, pool, withV9, allVersions, []string{"9"})
	})
	t.Run("Flyway が書いた履歴の続きとして V8 と V9 を適用する", func(t *testing.T) {
		assertAppliesNext(t, flywayMigratedToV7(t), withV9, allVersions[:7], []string{"8", "9"})
	})
}

// withNextMigration は、埋め込んだ V1〜V8 に、表を1つ作る V9 を足したファイルを返す。
func withNextMigration(t *testing.T) fs.FS {
	t.Helper()
	files := copyMigrations(t, func(string) bool { return true })
	files["V9__create_next_table.sql"] = &fstest.MapFile{Data: []byte("CREATE TABLE next_table (id INT PRIMARY KEY);\n")}
	return files
}

// flywayMigratedToV7 は、V1〜V7 の表があり、履歴の表に Flyway が書いた V1〜V7 の行だけがあるデータベースを作る。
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

// upToV7 は、埋め込んだマイグレーションのファイルのうち、V1〜V7 を返す。
func upToV7(t *testing.T) fs.FS {
	t.Helper()
	return copyMigrations(t, func(name string) bool { return !strings.HasPrefix(name, "V8__") })
}

// copyMigrations は、埋め込んだマイグレーションのファイルのうち、keep が真を返す名前のファイルを写して返す。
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

// assertAppliesNext は、validated の版の履歴があるデータベースで Apply を動かし、applied の版だけを履歴の続きの行として
// 適用したことを確かめる。applied の最後は、withNextMigration が足した V9 である。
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
		t.Error("V9 の表 next_table がありません")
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
	if last := rows[len(rows)-1]; !strings.Contains(last, "|create next table|SQL|V9__create_next_table.sql|") {
		t.Errorf("最後の履歴 = %q, want V9 の行", last)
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

		if result, err := Run(t.Context(), pool, migrationFS(t), Apply); err != nil || !slices.Equal(result.Applied, []string{"8"}) {
			t.Fatalf("V8 の Apply = (%+v, %v), want Applied [8]", result, err)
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
