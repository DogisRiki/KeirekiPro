package migrate

import (
	"context"
	"crypto/hmac"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// ErrSameUser は、アプリの利用者の名前が、権限を付ける管理者の名前と同じことを表す。
var ErrSameUser = errors.New("アプリの利用者の名前が、管理者の名前と同じです")

const (
	// scramIterations は、パスワードの検証子を作るときに、ハッシュを繰り返す回数である。PostgreSQL の既定と同じにする。
	scramIterations = 4096
	// scramSaltSize は、パスワードの検証子を作るときに混ぜる、でたらめな値の長さ(バイト)である。PostgreSQL の既定と同じにする。
	scramSaltSize = 16
)

// GrantApp は、アプリが使うデータベースの利用者 name を、password でつなげるようにし、今あるすべての表の読み書きだけを許す。
// 利用者が無ければ作る。表の形を変える権限と、履歴の表の権限は渡さない。
// pool は、表の持ち主である管理者でつなぐ。何度呼んでも同じ結果になるので、Run のあとに毎回呼び、足した表の権限も付ける。
func GrantApp(ctx context.Context, pool *pgxpool.Pool, name, password string) error {
	verifier, err := scramVerifier(password)
	if err != nil {
		return err
	}
	user := pgx.Identifier{name}.Sanitize()
	return pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		// 同時に起動したほかの GrantApp と、1つずつ動く
		if _, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock($1)", lockKey); err != nil {
			return fmt.Errorf("migrate: 鍵を取れません: %w", err)
		}
		var same, exists bool
		if err := tx.QueryRow(ctx, "SELECT current_user = $1, EXISTS (SELECT FROM pg_roles WHERE rolname = $1)", name).
			Scan(&same, &exists); err != nil {
			return fmt.Errorf("migrate: 利用者 %s があるかを確かめられません: %w", name, err)
		}
		if same {
			return fmt.Errorf("migrate: 利用者 %s: %w", name, ErrSameUser)
		}
		if !exists {
			if _, err := tx.Exec(ctx, "CREATE ROLE "+user); err != nil {
				return fmt.Errorf("migrate: 利用者 %s を作れません: %w", name, err)
			}
		}
		for _, sql := range []string{
			// 平文のパスワードではなく検証子を送り、データベースのログに平文が残らないようにする
			"ALTER ROLE " + user + " LOGIN PASSWORD '" + verifier + "'",
			"GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO " + user,
			"GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO " + user,
			"REVOKE ALL ON " + historyTable + " FROM " + user,
		} {
			if _, err := tx.Exec(ctx, sql); err != nil {
				return fmt.Errorf("migrate: 利用者 %s の権限を付けられません: %w", name, err)
			}
		}
		return nil
	})
}

// scramVerifier は、PostgreSQL がパスワードの代わりに保存する、SCRAM-SHA-256 の検証子を作る。
func scramVerifier(password string) (string, error) {
	salt := make([]byte, scramSaltSize)
	_, _ = rand.Read(salt)
	salted, err := pbkdf2.Key(sha256.New, password, salt, scramIterations, sha256.Size)
	if err != nil {
		return "", fmt.Errorf("migrate: パスワードの検証子を作れません: %w", err)
	}
	stored := sha256.Sum256(sign(salted, "Client Key"))
	encode := base64.StdEncoding.EncodeToString
	return fmt.Sprintf("SCRAM-SHA-256$%d:%s$%s:%s", scramIterations, encode(salt), encode(stored[:]), encode(sign(salted, "Server Key"))), nil
}

// sign は、message の HMAC-SHA-256 を返す。
func sign(key []byte, message string) []byte {
	mac := hmac.New(sha256.New, key)
	mac.Write([]byte(message))
	return mac.Sum(nil)
}
