// Package backend は、backend のモジュールの最上位のパッケージである。
// このパッケージは、モジュールの中のファイルを埋め込み、ほかのパッケージに渡すことだけを受け持つ。
package backend

import (
	"embed"
	"io/fs"
)

const migrationDir = "db/migrations"

//go:embed db/migrations/*.sql
var migrationFiles embed.FS

// Migrations は、埋め込んだマイグレーションのファイルを、フォルダの最上位に置いた形で返す。
func Migrations() (fs.FS, error) {
	return fs.Sub(migrationFiles, migrationDir)
}
