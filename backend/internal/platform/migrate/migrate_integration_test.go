package migrate

import (
	"io/fs"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Flyway が開発環境のデータベースに書いた履歴と同じ行を、testcontainers-go の Postgres に作り、
// Go 版が ValidateOnly で同じ履歴を引き継げることを確かめる。
func TestValidateOnly_FlywayWrittenHistory(t *testing.T) {
	pool := newDatabase(t)
	writeFlywayHistory(t, pool, flywayHistory)

	result, err := Run(t.Context(), pool, migrationFS(t), ValidateOnly)
	if err != nil {
		t.Fatalf("Run: %v", err)
	}
	if !slices.Equal(result.Validated, allVersions) || len(result.Pending) != 0 || len(result.Applied) != 0 {
		t.Errorf("Run の結果 = %+v, want Validated %v だけ", result, allVersions)
	}
}

// 空のデータベースに、backend のモジュールに埋め込んだ V1〜V7 を Apply で適用し、ValidateOnly で同じ履歴を確かめられることを確かめる。
// 続けて、V8 を足したファイルで Apply を動かし、履歴の続きとして V8 だけを適用することを確かめる。
// Flyway が書いた履歴の続きとしても、V8 だけを適用することを確かめる。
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

	withV8 := withNextMigration(t)
	t.Run("Go 版が書いた履歴の続きとして V8 を適用する", func(t *testing.T) {
		assertAppliesOnlyV8(t, pool, withV8)
	})
	t.Run("Flyway が書いた履歴の続きとして V8 を適用する", func(t *testing.T) {
		pool := newDatabase(t)
		writeFlywayHistory(t, pool, flywayHistory)
		assertAppliesOnlyV8(t, pool, withV8)
	})
}

// withNextMigration は、埋め込んだ V1〜V7 に、表を1つ作る V8 を足したファイルを返す。
func withNextMigration(t *testing.T) fs.FS {
	t.Helper()
	files := fstest.MapFS{}
	entries, err := fs.ReadDir(migrationFS(t), ".")
	if err != nil {
		t.Fatalf("マイグレーションのファイルを読めません: %v", err)
	}
	for _, entry := range entries {
		data, err := fs.ReadFile(migrationFS(t), entry.Name())
		if err != nil {
			t.Fatalf("%s を読めません: %v", entry.Name(), err)
		}
		files[entry.Name()] = &fstest.MapFile{Data: data}
	}
	files["V8__create_next_table.sql"] = &fstest.MapFile{Data: []byte("CREATE TABLE next_table (id INT PRIMARY KEY);\n")}
	return files
}

// assertAppliesOnlyV8 は、V1〜V7 の履歴があるデータベースで Apply を動かし、V8 だけを8番目の行として適用したことを確かめる。
func assertAppliesOnlyV8(t *testing.T, pool *pgxpool.Pool, files fs.FS) {
	t.Helper()
	result, err := Run(t.Context(), pool, files, Apply)
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	if !slices.Equal(result.Applied, []string{"8"}) || !slices.Equal(result.Validated, allVersions) {
		t.Errorf("Apply の結果 = %+v, want Validated %v と Applied [8]", result, allVersions)
	}
	if !tableExists(t, pool, "next_table") {
		t.Error("V8 の表 next_table がありません")
	}
	rows := readHistoryRows(t, pool)
	if len(rows) != 8 {
		t.Fatalf("履歴の行 = %v, want 8行", rows)
	}
	if last := rows[7]; !strings.HasPrefix(last, "8|8|create next table|SQL|V8__create_next_table.sql|") || !strings.HasSuffix(last, "|t") {
		t.Errorf("8行目の履歴 = %q, want 8番目の成功した V8 の行", last)
	}
	again, err := Run(t.Context(), pool, files, ValidateOnly)
	if want := append(slices.Clone(allVersions), "8"); err != nil || !slices.Equal(again.Validated, want) || len(again.Pending) != 0 {
		t.Errorf("適用のあとの ValidateOnly = (%+v, %v), want Validated %v", again, err, want)
	}
}
