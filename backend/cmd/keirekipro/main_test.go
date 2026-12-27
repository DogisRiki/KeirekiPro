package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"github.com/testcontainers/testcontainers-go"
	"github.com/testcontainers/testcontainers-go/modules/postgres"
	"github.com/testcontainers/testcontainers-go/wait"

	"github.com/DogisRiki/KeirekiPro/backend"
	"github.com/DogisRiki/KeirekiPro/backend/internal/announcement"
	"github.com/DogisRiki/KeirekiPro/backend/internal/auth"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/awsclient"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/config"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/migrate"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/pdf"
	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/redisstore"
)

const (
	// postgresImage と valkeyImage は、開発環境の db と redis のサービスと同じ版である。
	postgresImage = "postgres:17.11-alpine"
	valkeyImage   = "valkey/valkey:8.0.12-alpine"
	// valueDB は、テストの Postgres の管理者のパスワードである。ログに書かれないことを確かめる。
	valueDB = "main-test-db-value"
	// valueApp は、テストの Postgres のアプリの利用者のパスワードである。ログに書かれないことを確かめる。
	valueApp = "main-test-app-value"
	// valueGoogle は、外部のログインの秘密の値である。ログに書かれないことを確かめる。
	valueGoogle = "main-test-google-value"
)

var (
	adminPool            *pgxpool.Pool
	dbHost, dbPort       string
	redisHost, redisPort string
	// httpClient は、テストが受け口に要求を送るクライアントである。テストは受け口を開いてから入口に渡すので、
	// 入口が要求を受け始める前でも接続はできる。期限を付けて、応答を待ち続けないようにする。
	httpClient  = &http.Client{Timeout: 5 * time.Second}
	databaseSeq atomic.Int64
)

// Docker が無いときは、テストを飛ばさずに失敗させる。
func TestMain(m *testing.M) {
	os.Exit(runTests(m))
}

func runTests(m *testing.M) int {
	ctx := context.Background()
	pg, err := postgres.Run(ctx, postgresImage,
		postgres.WithDatabase("keireki_pro"),
		postgres.WithUsername("postgres"),
		postgres.WithPassword(valueDB),
		postgres.BasicWaitStrategies(),
	)
	defer terminate(pg, "Postgres")
	if err != nil {
		fmt.Fprintf(os.Stderr, "Postgres のコンテナを動かせません: %v\n", err)
		return 1
	}
	valkey, err := testcontainers.Run(ctx, valkeyImage,
		testcontainers.WithExposedPorts("6379/tcp"),
		testcontainers.WithWaitStrategy(wait.ForListeningPort("6379/tcp")),
	)
	defer terminate(valkey, "Valkey")
	if err != nil {
		fmt.Fprintf(os.Stderr, "Valkey のコンテナを動かせません: %v\n", err)
		return 1
	}

	if dbHost, dbPort, err = endpoint(ctx, pg, "5432/tcp"); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}
	if redisHost, redisPort, err = endpoint(ctx, valkey, "6379/tcp"); err != nil {
		fmt.Fprintln(os.Stderr, err)
		return 1
	}
	connString, err := pg.ConnectionString(ctx, "sslmode=disable")
	if err != nil {
		fmt.Fprintf(os.Stderr, "Postgres への接続の文字列を作れません: %v\n", err)
		return 1
	}
	adminPool, err = pgxpool.New(ctx, connString)
	if err != nil {
		fmt.Fprintf(os.Stderr, "Postgres につなげません: %v\n", err)
		return 1
	}
	defer adminPool.Close()
	return m.Run()
}

func terminate(container testcontainers.Container, name string) {
	if err := testcontainers.TerminateContainer(container); err != nil {
		fmt.Fprintf(os.Stderr, "%s のコンテナを止められません: %v\n", name, err)
	}
}

func endpoint(ctx context.Context, container testcontainers.Container, port string) (string, string, error) {
	hostPort, err := container.PortEndpoint(ctx, port, "")
	if err != nil {
		return "", "", fmt.Errorf("%s のつなぎ先を読めません: %w", port, err)
	}
	host, p, err := net.SplitHostPort(hostPort)
	if err != nil {
		return "", "", fmt.Errorf("つなぎ先 %s を読めません: %w", hostPort, err)
	}
	return host, p, nil
}

func newEmptyDatabase(t *testing.T) string {
	t.Helper()
	name := fmt.Sprintf("main_%d", databaseSeq.Add(1))
	if _, err := adminPool.Exec(t.Context(), "CREATE DATABASE "+pgx.Identifier{name}.Sanitize()); err != nil {
		t.Fatalf("データベース %s を作れません: %v", name, err)
	}
	return name
}

func newDatabase(t *testing.T) string {
	t.Helper()
	name := newEmptyDatabase(t)
	h := newHarness(t, testEnv(t, name))
	if code := h.runOnce(t, "migrate"); code != 0 {
		t.Fatalf("データベース %s の表を用意できません(終了コード %d): %s", name, code, h.logs.String())
	}
	return name
}

func connect(t *testing.T, name string) *pgxpool.Pool {
	t.Helper()
	pool, err := pgxpool.New(t.Context(), fmt.Sprintf("postgres://postgres:%s@%s/%s?sslmode=disable",
		valueDB, net.JoinHostPort(dbHost, dbPort), name))
	if err != nil {
		t.Fatalf("データベースにつなげません: %v", err)
	}
	t.Cleanup(pool.Close)
	return pool
}

func fakeSecretsManager(t *testing.T, secrets map[string]string) string {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var input struct{ SecretId string }
		if err := json.NewDecoder(r.Body).Decode(&input); err != nil {
			t.Errorf("要求の本文を読めません: %v", err)
		}
		w.Header().Set("Content-Type", "application/x-amz-json-1.1")
		value, ok := secrets[input.SecretId]
		if !ok {
			w.Header().Set("X-Amzn-ErrorType", "ResourceNotFoundException")
			w.WriteHeader(http.StatusBadRequest)
			_, _ = w.Write([]byte(`{"__type":"ResourceNotFoundException","message":"not found"}`))
			return
		}
		body, err := json.Marshal(map[string]string{"Name": input.SecretId, "SecretString": value})
		if err != nil {
			t.Errorf("応答を作れません: %v", err)
		}
		_, _ = w.Write(body)
	}))
	t.Cleanup(server.Close)
	return server.URL
}

// oidcSecrets は、test の環境でも Secrets Manager から読む、外部のログインの秘密の値である。
func oidcSecrets() map[string]string {
	return map[string]string{
		"keirekipro/oidc": `{"google_client_id":"google-id","google_client_secret":"` + valueGoogle + `",` +
			`"github_client_id":"github-id","github_client_secret":"github-value"}`,
	}
}

func testEnv(t *testing.T, database string) map[string]string {
	t.Helper()
	return map[string]string{
		"KEIREKIPRO_ENV":          "test",
		"KEIREKIPRO_AWS_ENDPOINT": fakeSecretsManager(t, oidcSecrets()),
		"DB_HOST":                 dbHost,
		"DB_PORT":                 dbPort,
		"DB_NAME":                 database,
		"DB_PASSWORD":             valueApp,
		"DB_ADMIN_PASSWORD":       valueDB,
		"REDIS_HOST":              redisHost,
		"REDIS_PORT":              redisPort,
	}
}

// logBuffer は、入口とテストが同時に使えるログの書き先である。
type logBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *logBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *logBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

func (b *logBuffer) records(t *testing.T) []map[string]any {
	t.Helper()
	var lines []map[string]any
	for line := range strings.SplitSeq(strings.TrimSpace(b.String()), "\n") {
		if line == "" {
			continue
		}
		var record map[string]any
		if err := json.Unmarshal([]byte(line), &record); err != nil {
			t.Fatalf("ログの行 %q を読めません: %v", line, err)
		}
		lines = append(lines, record)
	}
	return lines
}

func (b *logBuffer) find(t *testing.T, event string) map[string]any {
	t.Helper()
	for _, record := range b.records(t) {
		if record["message"] == event {
			return record
		}
	}
	return nil
}

// field は、入れ子の項目を、点で区切った名前で取り出す。
func field(record map[string]any, path string) any {
	var current any = record
	for name := range strings.SplitSeq(path, ".") {
		next, ok := current.(map[string]any)
		if !ok {
			return nil
		}
		current = next[name]
	}
	return current
}

// CI の機械が混んでいると、Chromium の起動が本番の上限の30秒を超えることがあるため、本番より長くする。
const chromiumStartTimeout = 2 * time.Minute

type harness struct {
	deps             deps
	logs             *logBuffer
	addr             string
	listen           atomic.Bool
	startingChromium atomic.Bool
	// store は、入口が作った Redis のクライアントである。入口が終わったあと、閉じられたかを確かめる。
	store redis.UniversalClient
	// redisOptions は、入口が Redis のクライアントを作るときに渡した値である。
	redisOptions redisstore.Options
}

// newHarness は、Chromium を起動しない入口を用意する。Chromium の起動は、CI の機械が混んでいると30秒を超えることがあり、
// Chromium が要らないテストまで落ちるためである。PDF を作るテストと Chromium の処理を数えるテストは、useChromium も呼ぶ。
func newHarness(t *testing.T, env map[string]string) *harness {
	t.Helper()
	h := &harness{logs: &logBuffer{}}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("受け口を開けません: %v", err)
	}
	t.Cleanup(func() { _ = listener.Close() })
	h.addr = listener.Addr().String()
	h.deps = deps{
		lookup: func(key string) (string, bool) {
			value, ok := env[key]
			return value, ok
		},
		stdout: h.logs,
		listen: func() (net.Listener, error) {
			h.listen.Store(true)
			return listener, nil
		},
		migrations:    backend.Migrations,
		mailTemplates: backend.MailTemplates,
		newRedis: func(opts redisstore.Options) redis.UniversalClient {
			h.redisOptions = opts
			h.store = redisstore.New(opts)
			return h.store
		},
		newAWS:          awsclient.New,
		newPDF:          func(pdf.Options) (*pdf.Engine, error) { return &pdf.Engine{}, nil },
		workers:         announcementWorkers,
		shutdownTimeout: 30 * time.Second,
	}
	return h
}

func (h *harness) useChromium() {
	h.deps.newPDF = func(opts pdf.Options) (*pdf.Engine, error) {
		h.startingChromium.Store(true)
		defer h.startingChromium.Store(false)
		opts.StartTimeout = chromiumStartTimeout
		return pdf.New(opts)
	}
}

// runOnce は、起動が失敗する入口か、args で選んだ、すぐに終わる動きを動かし、終了コードを返す。1分で終わらなければ失敗にする。
func (h *harness) runOnce(t *testing.T, args ...string) int {
	t.Helper()
	done := make(chan int, 1)
	go func() { done <- dispatch(t.Context(), args, h.deps) }()
	select {
	case code := <-done:
		return code
	case <-time.After(time.Minute):
		t.Fatal("入口が1分で終わりません")
		return -1
	}
}

// start は、入口を動かし、受け口が要求に答え、入口が起動のログを書くまで待つ。返す関数は、SIGTERM の代わりに context を終わらせる。
// 入口は、受け口が要求に答え始めたあとに起動のログを書くので、要求に答えたことだけでは、起動のログが書かれたことにならない。
func (h *harness) start(t *testing.T) (stop context.CancelFunc, done <-chan int) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	t.Cleanup(cancel)
	exited := make(chan int, 1)
	go func() { exited <- dispatch(ctx, nil, h.deps) }()
	deadline := time.Now().Add(time.Minute)
	var chromiumWait time.Duration
	for {
		began := time.Now()
		select {
		case code := <-exited:
			t.Fatalf("入口が、起動の途中で %d で終わりました: %s", code, h.logs.String())
		default:
		}
		if res, err := httpClient.Get("http://" + h.addr + "/healthz"); err == nil {
			_ = res.Body.Close()
			if res.StatusCode == http.StatusOK && h.logs.find(t, "started") != nil {
				return cancel, exited
			}
		}
		// Chromium の起動は、混んだ機械で遅れるので、この1分に数えない。
		// chromedp は Chromium の最初の答えまでしか打ち切らず、そのあとで固まると待ち続けるので、数えない時間にも上限を置く。
		if time.Now().After(deadline.Add(min(chromiumWait, chromiumStartTimeout))) {
			t.Fatalf("受け口が1分で答えません: %s", h.logs.String())
		}
		time.Sleep(100 * time.Millisecond)
		if h.startingChromium.Load() {
			chromiumWait += time.Since(began)
		}
	}
}

func assertFailed(t *testing.T, h *harness, code int, event, reason string) {
	t.Helper()
	if code != 1 {
		t.Errorf("終了コード = %d, want 1", code)
	}
	record := h.logs.find(t, event)
	if record == nil {
		t.Fatalf("%s のログがありません: %s", event, h.logs.String())
	}
	message, _ := field(record, "error.message").(string)
	if !strings.Contains(message, reason) || field(record, "log.level") != "ERROR" || field(record, "service.name") != "keirekipro" {
		t.Errorf("%s のログ = %v, want ERROR で、誤りの文に %q を含む", event, record, reason)
	}
	for _, secret := range []string{valueDB, valueApp, valueGoogle} {
		if strings.Contains(h.logs.String(), secret) {
			t.Errorf("ログに秘密の値を書いています: %s", h.logs.String())
		}
	}
}

func closedPort(t *testing.T) string {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("ポートを選べません: %v", err)
	}
	_, port, _ := net.SplitHostPort(listener.Addr().String())
	if err := listener.Close(); err != nil {
		t.Fatalf("ポートを閉じられません: %v", err)
	}
	return port
}

// 入口の migrate の動きが、履歴が合わないときに、理由をログに書き、終了コード1で終わることを確かめる。
func TestMigrate_ExitsWithCode1OnMigrateError(t *testing.T) {
	name := newDatabase(t)
	env := testEnv(t, name)
	pool := connect(t, name)
	if _, err := pool.Exec(t.Context(), `UPDATE flyway_schema_history SET checksum = checksum + 1 WHERE version = '1'`); err != nil {
		t.Fatalf("履歴を書き換えられません: %v", err)
	}

	h := newHarness(t, env)
	assertFailed(t, h, h.runOnce(t, "migrate"), "migration_failed", "表の形の履歴を確かめられません")
	if message, _ := field(h.logs.find(t, "migration_failed"), "error.message").(string); !strings.Contains(message, migrate.ErrChecksumMismatch.Error()) {
		t.Errorf("誤りの文 = %q, want 検査の値が合わないこと", message)
	}

	t.Run("履歴が合えば、表を変えずに0で終わる", func(t *testing.T) {
		if _, err := pool.Exec(t.Context(), `UPDATE flyway_schema_history SET checksum = checksum - 1 WHERE version = '1'`); err != nil {
			t.Fatalf("履歴を戻せません: %v", err)
		}
		h := newHarness(t, env)
		if code := h.runOnce(t, "migrate"); code != 0 {
			t.Errorf("終了コード = %d, want 0", code)
		}
		assertMigrationLog(t, h, 16, 0)
	})
}

func connectedUsers(t *testing.T, pool *pgxpool.Pool) []string {
	t.Helper()
	rows, err := pool.Query(t.Context(), `SELECT DISTINCT usename::text FROM pg_stat_activity
		WHERE datname = current_database() AND pid <> pg_backend_pid()`)
	if err != nil {
		t.Fatalf("つないでいる利用者を読めません: %v", err)
	}
	users, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatalf("つないでいる利用者を読めません: %v", err)
	}
	return users
}

// 入口の migrate の動きが、空のデータベースにすべての版を適用し、受け口を開かずに終わることを確かめる。
// そのあとの起動が、アプリの利用者でデータベースにつなぐことも確かめる。
func TestMigrate_PreparesDatabaseForApp(t *testing.T) {
	name := newEmptyDatabase(t)
	env := testEnv(t, name)

	h := newHarness(t, env)
	if code := h.runOnce(t, "migrate"); code != 0 {
		t.Fatalf("終了コード = %d, want 0: %s", code, h.logs.String())
	}
	assertMigrationLog(t, h, 0, 16)
	if h.listen.Load() {
		t.Error("migrate の動きが、受け口を開きました")
	}
	pool := connect(t, name)
	rows, err := pool.Query(t.Context(), `SELECT version FROM flyway_schema_history WHERE success ORDER BY installed_rank`)
	if err != nil {
		t.Fatalf("履歴を読めません: %v", err)
	}
	versions, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatalf("履歴を読めません: %v", err)
	}
	if want := []string{"1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16"}; !slices.Equal(versions, want) {
		t.Errorf("履歴の版 = %v, want %v", versions, want)
	}

	h = newHarness(t, env)
	stop, done := h.start(t)
	// 起動に時間がかかると、時間切れになった確認の要求が接続を閉じ、起動の直後の接続が0本になることがある。
	users := connectedUsers(t, pool)
	for deadline := time.Now().Add(10 * time.Second); len(users) == 0 && time.Now().Before(deadline); users = connectedUsers(t, pool) {
		time.Sleep(10 * time.Millisecond)
	}
	if want := []string{"keirekipro_app"}; !slices.Equal(users, want) {
		t.Errorf("起動したアプリの利用者 = %v, want %v", users, want)
	}
	stop()
	if code := <-done; code != 0 {
		t.Errorf("終了コード = %d, want 0", code)
	}
	if h.logs.find(t, "migration_applied") != nil {
		t.Error("引数の無い起動が、マイグレーションを適用しました")
	}
}

// 入口の migrate の動きの各段階の失敗で、理由を ERROR のログに書き、秘密の値を書かずに、終了コード1で終わることを確かめる。
func TestMigrate_LogsFailureReason(t *testing.T) {
	tests := []struct {
		name   string
		change func(t *testing.T, env map[string]string, d *deps)
		reason string
	}{
		{"環境の名前が誤り", func(_ *testing.T, env map[string]string, _ *deps) { env["KEIREKIPRO_ENV"] = "staging" }, "設定を読めません"},
		{"データベースにつなげない", func(t *testing.T, env map[string]string, _ *deps) {
			env["DB_HOST"], env["DB_PORT"] = "127.0.0.1", closedPort(t)
		}, "データベースにつなげません"},
		{"マイグレーションのファイルを読めない", func(_ *testing.T, _ map[string]string, d *deps) {
			d.migrations = func() (fs.FS, error) { return nil, errors.New("壊れた部品") }
		}, "マイグレーションのファイルを読めません: 壊れた部品"},
		{"アプリの利用者が管理者と同じ", func(_ *testing.T, env map[string]string, _ *deps) {
			env["DB_USERNAME"] = "postgres"
		}, "アプリの利用者の権限を付けられません"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			env := testEnv(t, newEmptyDatabase(t))
			h := newHarness(t, env)
			tt.change(t, env, &h.deps)
			assertFailed(t, h, h.runOnce(t, "migrate"), "migration_failed", tt.reason)
			if h.logs.find(t, "migration_applied") != nil {
				t.Error("失敗したのに、適用したことのログを書きました")
			}
		})
	}
}

// 知らない引数のときは、何も動かさずに、引数の値をログに書かずに、終了コード1で終わることを確かめる。
func TestDispatch_RejectsUnknownArgs(t *testing.T) {
	const email = "unknown-args@example.com"
	for _, args := range [][]string{
		{"migrat"},
		{"migrate", "now"},
		{"grant-admin"},
		{"grant-admin", email, "extra"},
		{"revoke-admin"},
		{"revoke-admin", email, "extra"},
		{email},
	} {
		h := newHarness(t, map[string]string{})
		assertFailed(t, h, h.runOnce(t, args...), "startup_failed", "引数を読めません")
		if h.listen.Load() {
			t.Errorf("引数 %q で、受け口を開きました", args)
		}
		if strings.Contains(h.logs.String(), email) {
			t.Errorf("引数 %q で、メールアドレスをログに書きました: %s", args, h.logs.String())
		}
	}
}

func insertUser(t *testing.T, pool *pgxpool.Pool, email string, passkey bool) string {
	t.Helper()
	var id string
	if err := pool.QueryRow(t.Context(),
		`INSERT INTO users (id, email, two_factor_auth_enabled, created_at, updated_at)
		 VALUES (gen_random_uuid(), $1, false, now(), now()) RETURNING id::text`, email).Scan(&id); err != nil {
		t.Fatalf("利用者を足せません: %v", err)
	}
	if passkey {
		credential := uuid.New()
		if _, err := pool.Exec(t.Context(), `INSERT INTO user_passkeys (id, user_id, credential_id, public_key, algorithm, sign_count,
			aaguid, backup_eligible, backup_state, name, created_at)
			VALUES (gen_random_uuid(), $1::uuid, $2, '\x00', -7, 0, $2, false, false, 'Windows の Chrome', now())`, id, credential[:]); err != nil {
			t.Fatalf("パスキーを足せません: %v", err)
		}
	}
	if _, err := pool.Exec(t.Context(),
		`INSERT INTO user_roles (user_id, role_id, created_at) SELECT $1::uuid, id, now() FROM roles WHERE name = 'USER'`, id); err != nil {
		t.Fatalf("役割を足せません: %v", err)
	}
	return id
}

func verifyEmail(t *testing.T, pool *pgxpool.Pool, id string) {
	t.Helper()
	if _, err := pool.Exec(t.Context(), `UPDATE users SET email_verified_at = now() WHERE id = $1::uuid`, id); err != nil {
		t.Fatalf("メールアドレスを確認済みにできません: %v", err)
	}
}

func userRoles(t *testing.T, pool *pgxpool.Pool, id string) []string {
	t.Helper()
	rows, err := pool.Query(t.Context(),
		`SELECT r.name FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE ur.user_id = $1::uuid ORDER BY r.name`, id)
	if err != nil {
		t.Fatalf("役割を読めません: %v", err)
	}
	names, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		t.Fatalf("役割を読めません: %v", err)
	}
	return names
}

// 入口の grant-admin の動きが、アプリの利用者でつなぎ、利用者に ADMIN を付け、本人にメールで知らせ、受け口を開かずに0で終わることを
// 確かめる。もう一度動かしても、二重に付けず、メールを送らずに0で終わり、どちらのログにもメールアドレスを書かないことも確かめる。
func TestGrantAdmin_GrantsAdminRole(t *testing.T) {
	const email = "first-admin@example.com"
	name := newDatabase(t)
	env := testEnv(t, name)
	// 管理者のパスワードが無くても動くことを確かめるため、管理者のパスワードを外す
	delete(env, "DB_ADMIN_PASSWORD")
	pool := connect(t, name)
	id := insertUser(t, pool, email, true)
	verifyEmail(t, pool, id)
	endpoint, sent := fakeSES(t)

	for i, wantGranted := range []bool{true, false} {
		h := newHarness(t, env)
		h.useSES(endpoint)
		if code := h.runOnce(t, "grant-admin", email); code != 0 {
			t.Fatalf("%d回目の終了コード = %d, want 0: %s", i+1, code, h.logs.String())
		}
		record := h.logs.find(t, "admin_granted")
		if field(record, "user.id") != id || field(record, "granted") != wantGranted || field(record, "mail_sent") != wantGranted ||
			field(record, "service.environment") != "test" {
			t.Errorf("%d回目のログ = %v, want 利用者 %s と granted と mail_sent が %v", i+1, record, id, wantGranted)
		}
		if strings.Contains(h.logs.String(), email) {
			t.Errorf("%d回目に、メールアドレスをログに書きました: %s", i+1, h.logs.String())
		}
		if h.listen.Load() {
			t.Errorf("%d回目に、受け口を開きました", i+1)
		}
		if roles, want := userRoles(t, pool, id), []string{"ADMIN", "USER"}; !slices.Equal(roles, want) {
			t.Errorf("%d回目のあとの役割 = %v, want %v", i+1, roles, want)
		}
		if got, want := mailSubjects(sent(), email), []string{"【KeirekiPro】管理者権限付与のお知らせ"}; !slices.Equal(got, want) {
			t.Errorf("%d回目のあとのメールの件名 = %q, want 1回目に送った %q", i+1, got, want)
		}
	}
}

// 入口の grant-admin の動きの各段階の失敗で、役割を付けずに、理由を ERROR のログに書き、メールアドレスと秘密の値を書かずに、
// 終了コード1で終わることを確かめる。
func TestGrantAdmin_LogsFailureReason(t *testing.T) {
	const registered, noPasskey = "registered@example.com", "no-passkey@example.com"
	name := newDatabase(t)
	pool := connect(t, name)
	registeredID := insertUser(t, pool, registered, true)
	noPasskeyID := insertUser(t, pool, noPasskey, false)
	broken := errors.New("壊れた部品")

	tests := []struct {
		name   string
		email  string
		change func(t *testing.T, env map[string]string, d *deps)
		reason string
	}{
		{"環境の名前が誤り", registered, func(_ *testing.T, env map[string]string, _ *deps) { env["KEIREKIPRO_ENV"] = "staging" }, "設定を読めません"},
		{"データベースにつなげない", registered, func(t *testing.T, env map[string]string, _ *deps) {
			env["DB_HOST"], env["DB_PORT"] = "127.0.0.1", closedPort(t)
		}, "データベースにつなげません"},
		{"AWS のクライアントを作れない", registered, func(_ *testing.T, _ map[string]string, d *deps) {
			d.newAWS = func(context.Context, awsclient.Options) (awsclient.Clients, error) {
				return awsclient.Clients{}, broken
			}
		}, "AWS のクライアントを作れません: 壊れた部品"},
		{"メールのひな形のファイルを読めない", registered, func(_ *testing.T, _ map[string]string, d *deps) {
			d.mailTemplates = func() (fs.FS, error) { return nil, broken }
		}, "メールのひな形のファイルを読めません: 壊れた部品"},
		{"登録されていない", "missing@example.com", func(*testing.T, map[string]string, *deps) {}, "管理者の役割を付けられません: " + auth.ErrGrantAdminUserNotFound.Error()},
		{"パスキーが無い", noPasskey, func(*testing.T, map[string]string, *deps) {}, "管理者の役割を付けられません: " + auth.ErrGrantAdminNeedsPasskey.Error()},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			env := testEnv(t, name)
			h := newHarness(t, env)
			tt.change(t, env, &h.deps)
			assertFailed(t, h, h.runOnce(t, "grant-admin", tt.email), "grant_admin_failed", tt.reason)
			if strings.Contains(h.logs.String(), tt.email) {
				t.Errorf("メールアドレスをログに書きました: %s", h.logs.String())
			}
			if h.logs.find(t, "admin_granted") != nil {
				t.Error("失敗したのに、付けたことのログを書きました")
			}
		})
	}
	for id, want := range map[string][]string{registeredID: {"USER"}, noPasskeyID: {"USER"}} {
		if roles := userRoles(t, pool, id); !slices.Equal(roles, want) {
			t.Errorf("失敗したあとの役割 = %v, want %v", roles, want)
		}
	}
}

func (h *harness) useSES(endpoint string) {
	h.deps.newAWS = func(ctx context.Context, opts awsclient.Options) (awsclient.Clients, error) {
		opts.Endpoint = endpoint
		return awsclient.New(ctx, opts)
	}
}

func fakeSES(t *testing.T) (string, func() []url.Values) {
	t.Helper()
	var mu sync.Mutex
	var got []url.Values
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := r.ParseForm(); err != nil {
			t.Errorf("SES への要求を読めません: %v", err)
		}
		mu.Lock()
		got = append(got, r.PostForm)
		mu.Unlock()
		w.Header().Set("Content-Type", "text/xml")
		_, _ = w.Write([]byte(`<SendEmailResponse><SendEmailResult><MessageId>id</MessageId></SendEmailResult></SendEmailResponse>`))
	}))
	t.Cleanup(server.Close)
	return server.URL, func() []url.Values {
		mu.Lock()
		defer mu.Unlock()
		return slices.Clone(got)
	}
}

func mailSubjects(mails []url.Values, email string) []string {
	subjects := []string{}
	for _, m := range mails {
		if m.Get("Destination.ToAddresses.member.1") == email {
			subjects = append(subjects, m.Get("Message.Subject.Data"))
		}
	}
	return subjects
}

// メールを送れなくても、付与と解除が0で終わり、送れなかったことをログに書くことを確かめる。
func TestAdminCommands_MailFailure(t *testing.T) {
	const email = "no-mail@example.com"
	name := newDatabase(t)
	env := testEnv(t, name)
	pool := connect(t, name)
	id := insertUser(t, pool, email, true)
	verifyEmail(t, pool, id)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusBadRequest) }))
	t.Cleanup(server.Close)
	for _, tt := range []struct {
		command, event string
		roles          []string
	}{
		{"grant-admin", "admin_granted", []string{"ADMIN", "USER"}},
		{"revoke-admin", "admin_revoked", []string{"USER"}},
	} {
		h := newHarness(t, env)
		h.useSES(server.URL)
		if code := h.runOnce(t, tt.command, email); code != 0 {
			t.Fatalf("%s の終了コード = %d, want 0: %s", tt.command, code, h.logs.String())
		}
		if record := h.logs.find(t, tt.event); field(record, "mail_sent") != false {
			t.Errorf("%s のログ = %v, want mail_sent が false", tt.command, record)
		}
		if record := h.logs.find(t, "admin_mail_failed"); field(record, "user.id") != id || strings.Contains(h.logs.String(), email) {
			t.Errorf("%s のログ = %s, want 送れなかった利用者の ID を書き、メールアドレスを書かない", tt.command, h.logs.String())
		}
		if roles := userRoles(t, pool, id); !slices.Equal(roles, tt.roles) {
			t.Errorf("%s のあとの役割 = %v, want %v", tt.command, roles, tt.roles)
		}
	}
}

// 入口の revoke-admin の動きが、管理者の役割とパスキーを外し、解除と、消したパスキーを、本人にメールで知らせ、受け口を開かずに
// 0で終わることを確かめる。もう一度動かしても、メールを送らずに0で終わり、どちらのログにもメールアドレスを書かないことも確かめる。
func TestRevokeAdmin_RemovesAdminRoleAndPasskeys(t *testing.T) {
	const email = "lost-admin@example.com"
	name := newDatabase(t)
	env := testEnv(t, name)
	// 管理者のパスワードが無くても動くことを確かめるため、管理者のパスワードを外す
	delete(env, "DB_ADMIN_PASSWORD")
	pool := connect(t, name)
	id := insertUser(t, pool, email, true)
	if code := newHarness(t, env).runOnce(t, "grant-admin", email); code != 0 {
		t.Fatalf("管理者の役割を付ける終了コード = %d, want 0", code)
	}
	verifyEmail(t, pool, id)
	endpoint, sent := fakeSES(t)

	for i, wantRevoked := range []bool{true, false} {
		h := newHarness(t, env)
		h.useSES(endpoint)
		if code := h.runOnce(t, "revoke-admin", email); code != 0 {
			t.Fatalf("%d回目の終了コード = %d, want 0: %s", i+1, code, h.logs.String())
		}
		record := h.logs.find(t, "admin_revoked")
		if field(record, "user.id") != id || field(record, "revoked") != wantRevoked || field(record, "mail_sent") != wantRevoked {
			t.Errorf("%d回目のログ = %v, want 利用者 %s と revoked と mail_sent が %v", i+1, record, id, wantRevoked)
		}
		if strings.Contains(h.logs.String(), email) {
			t.Errorf("%d回目に、メールアドレスをログに書きました: %s", i+1, h.logs.String())
		}
		if h.listen.Load() {
			t.Errorf("%d回目に、受け口を開きました", i+1)
		}
		if roles, want := userRoles(t, pool, id), []string{"USER"}; !slices.Equal(roles, want) {
			t.Errorf("%d回目のあとの役割 = %v, want %v", i+1, roles, want)
		}
		var passkeys int
		if err := pool.QueryRow(t.Context(), `SELECT count(*) FROM user_passkeys WHERE user_id = $1::uuid`, id).Scan(&passkeys); err != nil {
			t.Fatalf("パスキーを数えられません: %v", err)
		}
		if passkeys != 0 {
			t.Errorf("%d回目のあとのパスキーの数 = %d, want 0", i+1, passkeys)
		}
		mails := sent()
		want := []string{"【KeirekiPro】管理者権限解除のお知らせ", "【KeirekiPro】パスキー削除のお知らせ"}
		if got := mailSubjects(mails, email); !slices.Equal(got, want) {
			t.Fatalf("%d回目のあとのメールの件名 = %q, want 1回目に送った %q", i+1, got, want)
		}
		if from := mails[0].Get("Source"); from != "no-reply@keirekipro.click" {
			t.Errorf("メールの送り主 = %q, want no-reply@keirekipro.click", from)
		}
	}
}

// 入口の revoke-admin の動きの各段階の失敗で、理由を ERROR のログに書き、メールアドレスを書かずに、終了コード1で終わる
// ことを確かめる。
func TestRevokeAdmin_LogsFailureReason(t *testing.T) {
	const missing = "missing@example.com"
	name := newDatabase(t)
	broken := errors.New("壊れた部品")
	for _, tt := range []struct {
		name   string
		change func(t *testing.T, env map[string]string, d *deps)
		reason string
	}{
		{"環境の名前が誤り", func(_ *testing.T, env map[string]string, _ *deps) { env["KEIREKIPRO_ENV"] = "staging" }, "設定を読めません"},
		{"データベースにつなげない", func(t *testing.T, env map[string]string, _ *deps) {
			env["DB_HOST"], env["DB_PORT"] = "127.0.0.1", closedPort(t)
		}, "データベースにつなげません"},
		{"AWS のクライアントを作れない", func(_ *testing.T, _ map[string]string, d *deps) {
			d.newAWS = func(context.Context, awsclient.Options) (awsclient.Clients, error) {
				return awsclient.Clients{}, broken
			}
		}, "AWS のクライアントを作れません: 壊れた部品"},
		{"メールのひな形のファイルを読めない", func(_ *testing.T, _ map[string]string, d *deps) {
			d.mailTemplates = func() (fs.FS, error) { return nil, broken }
		}, "メールのひな形のファイルを読めません: 壊れた部品"},
		{"登録されていない", func(*testing.T, map[string]string, *deps) {}, "管理者の役割を外せません: " + auth.ErrGrantAdminUserNotFound.Error()},
	} {
		t.Run(tt.name, func(t *testing.T) {
			env := testEnv(t, name)
			h := newHarness(t, env)
			tt.change(t, env, &h.deps)
			assertFailed(t, h, h.runOnce(t, "revoke-admin", missing), "revoke_admin_failed", tt.reason)
			if strings.Contains(h.logs.String(), missing) {
				t.Errorf("メールアドレスをログに書きました: %s", h.logs.String())
			}
		})
	}
}

func assertMigrationLog(t *testing.T, h *harness, validated, applied int) {
	t.Helper()
	record := h.logs.find(t, "migration_applied")
	if field(record, "validated") != float64(validated) || field(record, "applied") != float64(applied) {
		t.Errorf("表の形の履歴のログ = %v, want 確かめた版が%dで、適用した版が%d", record, validated, applied)
	}
}

// データベースか Redis につなげないときは、受け口を開かずに、終了コード1で終わることを確かめる。
func TestRun_ExitsWithCode1OnDBUnreachable(t *testing.T) {
	env := testEnv(t, newDatabase(t))
	env["DB_HOST"], env["DB_PORT"] = "127.0.0.1", closedPort(t)
	h := newHarness(t, env)
	assertFailed(t, h, h.runOnce(t), "startup_failed", "データベースにつなげません")
	if h.listen.Load() {
		t.Error("データベースにつなげないのに、受け口を開きました")
	}

	t.Run("Redis につなげない", func(t *testing.T) {
		env := testEnv(t, newDatabase(t))
		env["REDIS_HOST"], env["REDIS_PORT"] = "127.0.0.1", closedPort(t)
		h := newHarness(t, env)
		assertFailed(t, h, h.runOnce(t), "startup_failed", "Redis につなげません")
		if h.listen.Load() {
			t.Error("Redis につなげないのに、受け口を開きました")
		}
	})
}

// 起動の各段階の失敗で、理由を ERROR のログに書き、秘密の値を書かずに、終了コード1で終わることを確かめる。
func TestRun_LogsStartupFailureReason(t *testing.T) {
	broken := errors.New("壊れた部品")
	tests := []struct {
		name   string
		change func(t *testing.T, env map[string]string, d *deps)
		reason string
	}{
		{"環境の名前が誤り", func(_ *testing.T, env map[string]string, _ *deps) { env["KEIREKIPRO_ENV"] = "staging" }, "設定を読めません"},
		{"秘密の値が無い", func(t *testing.T, env map[string]string, _ *deps) {
			env["KEIREKIPRO_AWS_ENDPOINT"] = fakeSecretsManager(t, map[string]string{})
		}, "秘密の値 keirekipro/oidc を読めません"},
		{"AWS のクライアントを作れない", func(_ *testing.T, _ map[string]string, d *deps) {
			d.newAWS = func(context.Context, awsclient.Options) (awsclient.Clients, error) {
				return awsclient.Clients{}, broken
			}
		}, "AWS のクライアントを作れません: 壊れた部品"},
		{"メールのひな形のファイルを読めない", func(_ *testing.T, _ map[string]string, d *deps) {
			d.mailTemplates = func() (fs.FS, error) { return nil, broken }
		}, "メールのひな形のファイルを読めません: 壊れた部品"},
		{"PDF を作る部品を起動できない", func(_ *testing.T, _ map[string]string, d *deps) {
			d.newPDF = func(pdf.Options) (*pdf.Engine, error) { return nil, broken }
		}, "PDF を作る部品を起動できません: 壊れた部品"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			env := testEnv(t, newDatabase(t))
			h := newHarness(t, env)
			tt.change(t, env, &h.deps)
			assertFailed(t, h, h.runOnce(t), "startup_failed", tt.reason)
			if h.listen.Load() {
				t.Error("起動が失敗したのに、受け口を開きました")
			}
		})
	}

	t.Run("受け口を開けない", func(t *testing.T) {
		h := newHarness(t, testEnv(t, newDatabase(t)))
		h.deps.listen = func() (net.Listener, error) { return nil, broken }
		assertFailed(t, h, h.runOnce(t), "startup_failed", "HTTP の受け口を開けません: 壊れた部品")
	})

	t.Run("受け口が要求を受けられない", func(t *testing.T) {
		h := newHarness(t, testEnv(t, newDatabase(t)))
		listener, err := net.Listen("tcp", "127.0.0.1:0")
		if err != nil {
			t.Fatalf("受け口を開けません: %v", err)
		}
		if err := listener.Close(); err != nil {
			t.Fatalf("受け口を閉じられません: %v", err)
		}
		h.deps.listen = func() (net.Listener, error) { return listener, nil }
		assertFailed(t, h, h.runOnce(t), "serve_failed", "HTTP の受け口が止まりました")
	})
}

// 入口が、AWS の部品が持つトークンを作る部品を、Redis のクライアントに渡すことを確かめる。本番は、このトークンで Redis につなぐ。
func TestRun_PassesCacheTokensToRedis(t *testing.T) {
	h := newHarness(t, testEnv(t, newDatabase(t)))
	// Redis につないだあとで起動を止める
	h.deps.mailTemplates = func() (fs.FS, error) { return nil, errors.New("起動を止める") }
	h.runOnce(t)
	if signer, ok := h.redisOptions.Tokens.(*awsclient.CacheTokenSigner); !ok || signer == nil {
		t.Errorf("Redis に渡したトークンを作る部品 = %v, want AWS の部品が持つ部品", h.redisOptions.Tokens)
	}
}

// resources は、動いている Chromium の処理の数と、データベース name への接続の数と、Redis への接続の数を返す。
// Redis への接続の数には、数えるために開いた接続を含めない。テストは Linux のコンテナで動くので、Chromium の処理は /proc で数える。
// 入口のほかに処理を起動するものはこのテストに無いので、このテストの処理の子孫を、入口が起動した Chromium の処理として数える。
// 名前では数えないので、同時に動くほかのパッケージのテストの Chromium を数えず、ブラウザの名前が違っても数えられる。
func resources(t *testing.T, name string) (chromium, db, redis int) {
	t.Helper()
	proc := os.DirFS("/proc")
	entries, err := fs.ReadDir(proc, ".")
	if err != nil {
		t.Fatalf("処理の一覧を読めません: %v", err)
	}
	parents := make(map[int]int)
	for _, entry := range entries {
		pid, err := strconv.Atoi(entry.Name())
		if err != nil {
			continue
		}
		// 読むあいだに終わった処理は、読めないので数えない
		status, err := fs.ReadFile(proc, entry.Name()+"/status")
		if err != nil {
			continue
		}
		if ppid, alive := parseStatus(status); alive {
			parents[pid] = ppid
		}
	}
	self := os.Getpid()
	for pid := range parents {
		if descends(parents, pid, self) {
			chromium++
		}
	}
	if err := adminPool.QueryRow(t.Context(), `SELECT count(*) FROM pg_stat_activity WHERE datname = $1`, name).Scan(&db); err != nil {
		t.Fatalf("データベースへの接続の数を読めません: %v", err)
	}
	client := redisstore.New(redisstore.Options{Addr: net.JoinHostPort(redisHost, redisPort)})
	defer func() { _ = client.Close() }()
	info, err := client.Info(t.Context(), "clients").Result()
	if err != nil {
		t.Fatalf("Redis への接続の数を読めません: %v", err)
	}
	for line := range strings.SplitSeq(info, "\r\n") {
		if value, ok := strings.CutPrefix(line, "connected_clients:"); ok {
			if redis, err = strconv.Atoi(value); err != nil {
				t.Fatalf("Redis への接続の数 %q を読めません: %v", value, err)
			}
		}
	}
	return chromium, db, redis - 1
}

// parseStatus は、/proc/<pid>/status の中身から、親の処理の番号と、処理が終わっていないか(State が Z でないか)を読む。
func parseStatus(status []byte) (ppid int, alive bool) {
	alive = true
	for line := range strings.SplitSeq(string(status), "\n") {
		if value, ok := strings.CutPrefix(line, "PPid:"); ok {
			ppid, _ = strconv.Atoi(strings.TrimSpace(value))
		}
		if value, ok := strings.CutPrefix(line, "State:"); ok && strings.HasPrefix(strings.TrimSpace(value), "Z") {
			alive = false
		}
	}
	return ppid, alive
}

// descends は、処理 pid の親をたどって ancestor に着くかを返す。parents は、処理の番号から親の処理の番号への表である。
func descends(parents map[int]int, pid, ancestor int) bool {
	// 表の数より多くたどることはないので、親の番号が輪になっていても終わる
	for range len(parents) {
		ppid, ok := parents[pid]
		if !ok {
			return false
		}
		if ppid == ancestor {
			return true
		}
		pid = ppid
	}
	return false
}

// assertReleased は、入口が終わったあと、PDF の部品とデータベースと Redis の接続が10秒のうちに閉じられることを確かめる。
// Redis は、入口が閉じなくても、使われなくなったクライアントの接続を Go のメモリの片付けが閉じることがある。
// そのため、入口が作ったクライアント自身が閉じられたことも確かめる。
func assertReleased(t *testing.T, h *harness, name string) {
	t.Helper()
	if err := h.store.Ping(t.Context()).Err(); !errors.Is(err, redis.ErrClosed) {
		t.Errorf("入口が終わったあとの Redis のクライアントへの命令 = %v, want 閉じられている", err)
	}
	deadline := time.Now().Add(10 * time.Second)
	for {
		chromium, db, redis := resources(t, name)
		if chromium == 0 && db == 0 && redis == 0 {
			return
		}
		if time.Now().After(deadline) {
			t.Errorf("入口が終わったあとの Chromium の処理 = %d, データベースへの接続 = %d, Redis への接続 = %d, want どれも0", chromium, db, redis)
			return
		}
		time.Sleep(200 * time.Millisecond)
	}
}

// slowRequest は、ログインの要求のヘッダと本文の一部だけを送り、受け口が本文の残りを待つ状態にする。
// 返す関数は、本文の残りを送り、応答のステータスを返す。
func slowRequest(t *testing.T, addr string) (net.Conn, func() (int, error)) {
	t.Helper()
	body := `{"email":"","password":""}`
	conn, err := net.Dial("tcp", addr)
	if err != nil {
		t.Fatalf("受け口につなげません: %v", err)
	}
	t.Cleanup(func() { _ = conn.Close() })
	head := "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n" +
		"Content-Length: " + strconv.Itoa(len(body)) + "\r\n\r\n" + body[:5]
	if _, err := io.WriteString(conn, head); err != nil {
		t.Fatalf("要求を送れません: %v", err)
	}
	return conn, func() (int, error) {
		if _, err := io.WriteString(conn, body[5:]); err != nil {
			return 0, err
		}
		res, err := http.ReadResponse(bufio.NewReader(conn), nil)
		if err != nil {
			return 0, err
		}
		defer func() { _ = res.Body.Close() }()
		return res.StatusCode, nil
	}
}

func serveWith(t *testing.T, read time.Duration, handler http.HandlerFunc) string {
	t.Helper()
	var lc net.ListenConfig
	listener, err := lc.Listen(t.Context(), "tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("受け口を開けません: %v", err)
	}
	server := newServer(handler, read, newLogger(io.Discard, ""))
	go func() { _ = server.Serve(listener) }()
	t.Cleanup(func() { _ = server.Close() })
	return listener.Addr().String()
}

// 本文を決めた時間の内に送り終えない要求の受け取りを打ち切り、接続を閉じることを確かめる。
func TestNewServer_StopsSlowBody(t *testing.T) {
	readErr := make(chan error, 1)
	addr := serveWith(t, time.Second, func(w http.ResponseWriter, r *http.Request) {
		_, err := io.ReadAll(r.Body)
		readErr <- err
		w.WriteHeader(http.StatusBadRequest)
	})
	conn, _ := slowRequest(t, addr)
	select {
	case err := <-readErr:
		if !errors.Is(err, os.ErrDeadlineExceeded) {
			t.Errorf("本文の読み取りの誤り = %v, want 期限切れ", err)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("本文の受け取りを打ち切りません")
	}
	if err := conn.SetReadDeadline(time.Now().Add(10 * time.Second)); err != nil {
		t.Fatalf("読む期限を置けません: %v", err)
	}
	// 答えのあとに接続が閉じられれば、io.ReadAll は誤り無しで終わる
	if _, err := io.ReadAll(conn); err != nil {
		t.Errorf("答えのあとの接続の読み込み = %v, want 閉じられている", err)
	}
}

// 本文を読み終えたあとと、本文の無い要求では、受け取りの時間の上限を過ぎても処理を続け、答えを返すことを確かめる。
func TestNewServer_KeepsLongProcessing(t *testing.T) {
	addr := serveWith(t, 500*time.Millisecond, func(w http.ResponseWriter, r *http.Request) {
		if _, err := io.Copy(io.Discard, r.Body); err != nil {
			t.Errorf("本文を読めません: %v", err)
		}
		select {
		case <-r.Context().Done():
			t.Errorf("処理の途中で要求が終わりました: %v", r.Context().Err())
		case <-time.After(1500 * time.Millisecond):
		}
		w.WriteHeader(http.StatusNoContent)
	})
	for _, body := range []string{"", "本文"} {
		req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, "http://"+addr, strings.NewReader(body))
		if err != nil {
			t.Fatalf("要求を作れません: %v", err)
		}
		res, err := httpClient.Do(req)
		if err != nil {
			t.Errorf("本文 %q: 答えを受け取れません: %v", body, err)
			continue
		}
		_ = res.Body.Close()
		if res.StatusCode != http.StatusNoContent {
			t.Errorf("本文 %q: ステータス = %d, want 204", body, res.StatusCode)
		}
	}
}

// 受け口が、次の要求を待つ接続を、受け取りの時間の上限を過ぎても閉じないことを確かめる。
func TestNewServer_KeepsIdleConnection(t *testing.T) {
	addr := serveWith(t, 500*time.Millisecond, func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	})
	conn, err := net.Dial("tcp", addr)
	if err != nil {
		t.Fatalf("受け口につなげません: %v", err)
	}
	defer func() { _ = conn.Close() }()
	reader := bufio.NewReader(conn)
	for i := range 2 {
		if i > 0 {
			time.Sleep(1500 * time.Millisecond)
		}
		if _, err := io.WriteString(conn, "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"); err != nil {
			t.Fatalf("%d 回目の要求を送れません: %v", i+1, err)
		}
		res, err := http.ReadResponse(reader, nil)
		if err != nil {
			t.Fatalf("%d 回目の答えを読めません: %v", i+1, err)
		}
		_ = res.Body.Close()
	}
}

// SIGTERM の代わりに context を終わらせると、新しい接続を断り、受けている要求が終わるのを待ってから0で終わることを確かめる。
func TestRun_GracefulShutdownWaits(t *testing.T) {
	name := newDatabase(t)
	h := newHarness(t, testEnv(t, name))
	h.useChromium()
	stop, done := h.start(t)
	if chromium, db, redis := resources(t, name); chromium == 0 || db == 0 || redis == 0 {
		t.Fatalf("動いているあいだの Chromium の処理 = %d, データベースへの接続 = %d, Redis への接続 = %d, want どれも1つ以上", chromium, db, redis)
	}
	_, finish := slowRequest(t, h.addr)
	// 受け口が要求のヘッダを読み、本文の残りを待ち始めるまで待つ
	time.Sleep(500 * time.Millisecond)
	stop()

	select {
	case code := <-done:
		t.Fatalf("入口が、受けている要求の終わりを待たずに %d で終わりました", code)
	case <-time.After(time.Second):
	}
	if conn, err := net.DialTimeout("tcp", h.addr, time.Second); err == nil {
		_ = conn.Close()
		t.Error("止め始めたあとも、新しい接続を受けました")
	}
	status, err := finish()
	if err != nil || status != http.StatusBadRequest {
		t.Errorf("受けていた要求の応答 = %d, %v, want 入力の検査の 400", status, err)
	}
	select {
	case code := <-done:
		if code != 0 {
			t.Errorf("終了コード = %d, want 0", code)
		}
	case <-time.After(30 * time.Second):
		t.Fatal("受けていた要求が終わったあと、入口が30秒で終わりません")
	}
	if h.logs.find(t, "shutdown_started") == nil || h.logs.find(t, "stopped") == nil {
		t.Errorf("止めるときのログがありません: %s", h.logs.String())
	}
	assertReleased(t, h, name)

	t.Run("待つ時間を過ぎたら、接続を閉じて1で終わる", func(t *testing.T) {
		h := newHarness(t, testEnv(t, newDatabase(t)))
		h.deps.shutdownTimeout = 2 * time.Second
		stop, done := h.start(t)
		conn, _ := slowRequest(t, h.addr)
		time.Sleep(500 * time.Millisecond)
		began := time.Now()
		stop()
		select {
		case code := <-done:
			assertFailed(t, h, code, "shutdown_timeout", "受けている要求が 2s のあいだに終わりません")
			if elapsed := time.Since(began); elapsed < 2*time.Second || elapsed > 15*time.Second {
				t.Errorf("止めるまでの時間 = %s, want 2秒ほど", elapsed)
			}
		case <-time.After(30 * time.Second):
			t.Fatal("待つ時間を過ぎても、入口が終わりません")
		}
		if err := conn.SetReadDeadline(time.Now().Add(5 * time.Second)); err != nil {
			t.Fatalf("読む期限を置けません: %v", err)
		}
		if _, err := conn.Read(make([]byte, 1)); !errors.Is(err, io.EOF) {
			t.Errorf("待つ時間を過ぎた接続の読み込み = %v, want 閉じられている", err)
		}
	})
}

// 入口が、HTTP の受け口の共通の中間処理と、認証のまとまりと、データベースをつないだ受け口を開くことを確かめる。
func TestRun_MiddlewareOrder(t *testing.T) {
	h := newHarness(t, testEnv(t, newDatabase(t)))
	stop, done := h.start(t)
	defer func() {
		stop()
		<-done
	}()
	base := "http://" + h.addr

	res, err := httpClient.Get(base + "/healthz")
	if err != nil {
		t.Fatalf("生きているかの確認を送れません: %v", err)
	}
	body, _ := io.ReadAll(res.Body)
	_ = res.Body.Close()
	if res.StatusCode != http.StatusOK || string(body) != `{"status":"UP"}` || res.Header.Get("X-Frame-Options") != "DENY" {
		t.Errorf("生きているかの確認 = %d %s X-Frame-Options %q, want 200 UP と安全のヘッダ",
			res.StatusCode, body, res.Header.Get("X-Frame-Options"))
	}

	// 入口が、認証の受け口を渡すことを、空のメールアドレスとパスワードのログインが、認証の受け口の
	// 入力の検査の 400 で断られることで確かめる。このテストのデータベースには表が無いので、表を読む前に断られる要求を送る
	login, err := http.NewRequestWithContext(t.Context(), http.MethodPost, base+"/api/auth/login",
		strings.NewReader(`{"email":"","password":""}`))
	if err != nil {
		t.Fatalf("要求を作れません: %v", err)
	}
	login.Header.Set("Content-Type", "application/json")
	res, err = httpClient.Do(login)
	if err != nil {
		t.Fatalf("ログインの要求を送れません: %v", err)
	}
	body, _ = io.ReadAll(res.Body)
	_ = res.Body.Close()
	if res.StatusCode != http.StatusBadRequest || !strings.Contains(string(body), `"message":"入力エラーがあります。"`) ||
		!strings.Contains(string(body), `"email":[`) {
		t.Errorf("空のメールアドレスとパスワードのログイン = %d %s, want 認証の受け口の入力の検査の 400", res.StatusCode, body)
	}

	res, err = httpClient.Get(base + "/api/resumes")
	if err != nil {
		t.Fatalf("経歴書の一覧の要求を送れません: %v", err)
	}
	_ = res.Body.Close()
	var token string
	for _, cookie := range res.Cookies() {
		if cookie.Name == "XSRF-TOKEN" {
			token = cookie.Value
		}
	}
	if res.StatusCode != http.StatusUnauthorized || token == "" {
		t.Fatalf("ログインしていない経歴書の一覧 = %d, XSRF-TOKEN = %q, want 401 と新しいトークン", res.StatusCode, token)
	}

	// 入口が、ログインの状態の値を読む段を渡すことを、受け付けないログインの状態の値の Cookie が消されることで確かめる
	post := func(withToken bool) int {
		req, err := http.NewRequestWithContext(t.Context(), http.MethodPost, base+"/api/resumes", strings.NewReader(`{}`))
		if err != nil {
			t.Fatalf("要求を作れません: %v", err)
		}
		req.Header.Set("Content-Type", "application/json")
		req.Header.Add("Cookie", "accessToken=not-a-jwt")
		if withToken {
			req.Header.Add("Cookie", "XSRF-TOKEN="+token)
			req.Header.Set("X-XSRF-TOKEN", token)
		}
		res, err := httpClient.Do(req)
		if err != nil {
			t.Fatalf("要求を送れません: %v", err)
		}
		_ = res.Body.Close()
		if !slices.Contains(res.Header.Values("Set-Cookie"), auth.ExpiredAccessTokenCookie()) {
			t.Errorf("Set-Cookie = %q, want Cookie accessToken を消す", res.Header.Values("Set-Cookie"))
		}
		return res.StatusCode
	}
	if status := post(false); status != http.StatusForbidden {
		t.Errorf("トークンの無い POST = %d, want 403", status)
	}
	if status := post(true); status != http.StatusUnauthorized {
		t.Errorf("トークンがあり、ログインの状態の値を受け付けない POST = %d, want 401", status)
	}

	// 入口が、config の CORS の許す送り元を CORS の処理に渡すことを、API の説明画面の送り元からのプリフライトで確かめる
	req, err := http.NewRequestWithContext(t.Context(), http.MethodOptions, base+"/api/resumes", nil)
	if err != nil {
		t.Fatalf("要求を作れません: %v", err)
	}
	req.Header.Set("Origin", "http://localhost:8082")
	req.Header.Set("Access-Control-Request-Method", http.MethodPost)
	res, err = httpClient.Do(req)
	if err != nil {
		t.Fatalf("プリフライトを送れません: %v", err)
	}
	_ = res.Body.Close()
	if res.StatusCode != http.StatusOK || res.Header.Get("Access-Control-Allow-Origin") != "http://localhost:8082" {
		t.Errorf("説明画面の送り元からのプリフライト = %d, Access-Control-Allow-Origin = %q, want 200 と http://localhost:8082",
			res.StatusCode, res.Header.Get("Access-Control-Allow-Origin"))
	}

	var forbidden map[string]any
	for _, record := range h.logs.records(t) {
		if record["message"] == "request" && field(record, "http.response.status_code") == float64(403) {
			forbidden = record
		}
	}
	if forbidden == nil || field(forbidden, "http.request.method") != http.MethodPost {
		t.Errorf("偽の送信の検査で断った要求のログがありません: %s", h.logs.String())
	}
	if record := h.logs.find(t, "started"); field(record, "version") != "dev" || field(record, "service.environment") != "test" {
		t.Errorf("起動のログ = %v, want 版 dev と環境 test", record)
	}
}

// signalContext が、SIGTERM を受けたら終わる context を返すことを確かめる。
func TestSignalContext_SIGTERM(t *testing.T) {
	ctx, stop := signalContext()
	defer stop()
	if err := syscall.Kill(os.Getpid(), syscall.SIGTERM); err != nil {
		t.Fatalf("SIGTERM を送れません: %v", err)
	}
	select {
	case <-ctx.Done():
	case <-time.After(5 * time.Second):
		t.Fatal("SIGTERM を受けても context が終わりません")
	}
}

// 入口が、組み立てた利用者の処理を受け口に渡すことを、ログインした利用者の情報の要求が、
// データベースの行から作った利用者の情報の 200 で答えられることで確かめる。画像の署名付きの URL で、設定の画像の
// 置き場所の名前と AWS の接続先が渡ることと、接続先のホストの名前を localhost に置き換えるのが dev だけであることも確かめる。
func TestRun_PassesUserHandlers(t *testing.T) {
	name := newDatabase(t)
	pool := connect(t, name)
	userID := uuid.New()
	image := "/" + uuid.NewString() + ".png"
	stamp := pgtype.Timestamp{Time: time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC), Valid: true}
	if err := sqlcgen.New(pool).UpsertUser(t.Context(), sqlcgen.UpsertUserParams{
		ID:             pgtype.UUID{Bytes: userID, Valid: true},
		Email:          pgtype.Text{String: "taro@example.com", Valid: true},
		Username:       pgtype.Text{String: "山田太郎", Valid: true},
		ProfileImage:   pgtype.Text{String: image, Valid: true},
		CreatedAt:      stamp,
		UpdatedAt:      stamp,
		AdminMailOptIn: true,
	}); err != nil {
		t.Fatalf("利用者の行を足せません: %v", err)
	}
	secret := strings.Repeat("s", 64)
	token, err := auth.New(auth.Deps{Pool: pool, JWT: config.JWT{Secret: secret, AccessTokenValidity: time.Hour}}).
		IssueAccessToken(userID, []string{"USER"}, 0)
	if err != nil {
		t.Fatalf("ログインの状態の値を作れません: %v", err)
	}

	for _, env := range []string{"test", "dev"} {
		t.Run(env, func(t *testing.T) {
			vars := testEnv(t, name)
			vars["KEIREKIPRO_ENV"] = env
			vars["JWT_SECRET"] = secret
			endpoint, err := url.Parse(vars["KEIREKIPRO_AWS_ENDPOINT"])
			if err != nil {
				t.Fatalf("AWS の接続先を読めません: %v", err)
			}
			if env == "dev" {
				endpoint.Host = net.JoinHostPort("localhost", endpoint.Port())
			}
			wantImage := endpoint.String() + "/keirekipro-storage/" + image + "?X-Amz-"

			h := newHarness(t, vars)
			stop, done := h.start(t)
			defer func() {
				stop()
				<-done
			}()
			req, err := http.NewRequestWithContext(t.Context(), http.MethodGet, "http://"+h.addr+"/api/users/me", nil)
			if err != nil {
				t.Fatalf("要求を作れません: %v", err)
			}
			req.Header.Set("Cookie", "accessToken="+token)
			res, err := httpClient.Do(req)
			if err != nil {
				t.Fatalf("利用者の情報の要求を送れません: %v", err)
			}
			body, _ := io.ReadAll(res.Body)
			_ = res.Body.Close()
			var got struct {
				ProfileImage string `json:"profileImage"`
			}
			if err := json.Unmarshal(body, &got); err != nil {
				t.Fatalf("利用者の情報 %d %s を読めません: %v", res.StatusCode, body, err)
			}
			if !strings.HasPrefix(got.ProfileImage, wantImage) {
				t.Errorf("画像の URL = %s, want %s で始まる", got.ProfileImage, wantImage)
			}
			image, err := json.Marshal(got.ProfileImage)
			if err != nil {
				t.Fatalf("画像の URL を JSON にできません: %v", err)
			}
			rest := strings.Replace(string(body), `"profileImage":`+string(image), `"profileImage":"URL"`, 1)
			want := `{"id":"` + userID.String() + `","email":"taro@example.com","username":"山田太郎","hasPassword":false,` +
				`"profileImage":"URL","twoFactorAuthEnabled":false,"authProviders":[],"roles":[],"emailVerified":false,` +
				`"pendingEmail":null,"adminMailOptIn":true,"passkeys":[]}`
			if res.StatusCode != http.StatusOK || rest != want {
				t.Errorf("利用者の情報 = %d %s, want 200 %s", res.StatusCode, rest, want)
			}
		})
	}
}

// 入口が、組み立てた経歴書の処理を受け口に渡すことを、ログインした利用者の経歴書の一覧の要求が、
// 200 と空の並びで答えられることで確かめる。internal/httpapi のテストは httpapi.New に自分で ResumeHandlers を
// 渡すので、main.go が渡し忘れても通ってしまうためである。
func TestRun_PassesResumeHandlers(t *testing.T) {
	name := newDatabase(t)
	pool := connect(t, name)
	userID := uuid.New()
	stamp := pgtype.Timestamp{Time: time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC), Valid: true}
	if err := sqlcgen.New(pool).UpsertUser(t.Context(), sqlcgen.UpsertUserParams{
		ID:             pgtype.UUID{Bytes: userID, Valid: true},
		Email:          pgtype.Text{String: "hanako@example.com", Valid: true},
		CreatedAt:      stamp,
		UpdatedAt:      stamp,
		AdminMailOptIn: true,
	}); err != nil {
		t.Fatalf("利用者の行を足せません: %v", err)
	}
	secret := strings.Repeat("s", 64)
	token, err := auth.New(auth.Deps{Pool: pool, JWT: config.JWT{Secret: secret, AccessTokenValidity: time.Hour}}).
		IssueAccessToken(userID, []string{"USER"}, 0)
	if err != nil {
		t.Fatalf("ログインの状態の値を作れません: %v", err)
	}

	vars := testEnv(t, name)
	vars["JWT_SECRET"] = secret
	h := newHarness(t, vars)
	stop, done := h.start(t)
	defer func() {
		stop()
		<-done
	}()
	req, err := http.NewRequestWithContext(t.Context(), http.MethodGet, "http://"+h.addr+"/api/resumes", nil)
	if err != nil {
		t.Fatalf("要求を作れません: %v", err)
	}
	req.Header.Set("Cookie", "accessToken="+token)
	res, err := httpClient.Do(req)
	if err != nil {
		t.Fatalf("経歴書の一覧の要求を送れません: %v", err)
	}
	body, _ := io.ReadAll(res.Body)
	_ = res.Body.Close()
	if res.StatusCode != http.StatusOK || string(body) != `{"resumes":[]}` {
		t.Errorf("経歴書の一覧 = %d %s, want 200 {\"resumes\":[]}", res.StatusCode, body)
	}
}

// 入口が、起動した PDF を作る部品と、PDF の数を数える Redis を経歴書の処理に渡すことを、ログインした利用者が、出力の
// 前提を満たす経歴書を設定を付けた出力で PDF にする要求が、200 と application/pdf と %PDF- で始まる本文で答えられることで
// 確かめる。internal/resume と internal/httpapi のテストは PDF の部品と Redis を自分で渡すので、
// main.go が渡し忘れても通ってしまうためである。
func TestRun_PassesPDFEngineToResume(t *testing.T) {
	name := newDatabase(t)
	pool := connect(t, name)
	// 利用者1と、利用者1の6つの欄がそろった経歴書「フォントを比べる経歴書」を入れる
	fixtures := os.DirFS(filepath.Join("..", "..", "testdata", "fixtures"))
	if err := pgx.BeginFunc(t.Context(), pool, func(tx pgx.Tx) error {
		for _, f := range []string{"users/basic.sql", "resumes/fonts.sql"} {
			script, err := fs.ReadFile(fixtures, f)
			if err != nil {
				return err
			}
			if _, err := tx.Exec(t.Context(), string(script)); err != nil {
				return fmt.Errorf("%s: %w", f, err)
			}
		}
		return nil
	}); err != nil {
		t.Fatalf("初期のデータを入れられません: %v", err)
	}
	userID := uuid.MustParse("00000000-0000-4000-8000-000000000001")
	secret := strings.Repeat("s", 64)
	token, err := auth.New(auth.Deps{Pool: pool, JWT: config.JWT{Secret: secret, AccessTokenValidity: time.Hour}}).
		IssueAccessToken(userID, []string{"USER"}, 0)
	if err != nil {
		t.Fatalf("ログインの状態の値を作れません: %v", err)
	}

	vars := testEnv(t, name)
	vars["JWT_SECRET"] = secret
	h := newHarness(t, vars)
	h.useChromium()
	stop, done := h.start(t)
	defer func() {
		stop()
		<-done
	}()
	body := `{"format":"pdf","disposition":"inline","pdfSettings":{"fontFamily":"NotoSerifJP",` +
		`"fontSizes":{"title":20.5,"date":9,"fullName":13,"sectionHeading":14.5},` +
		`"tableHeaderColor":{"rgb":{"r":18,"g":52,"b":171}}}}`
	req, err := http.NewRequestWithContext(t.Context(), http.MethodPost,
		"http://"+h.addr+"/api/resumes/00000000-0000-4000-8000-000000000401/export", strings.NewReader(body))
	if err != nil {
		t.Fatalf("要求を作れません: %v", err)
	}
	// CSRF の確かめは、Cookie XSRF-TOKEN と X-XSRF-TOKEN ヘッダが同じ値かを比べる
	csrf := "export-csrf-token"
	req.Header.Set("Cookie", "accessToken="+token+"; XSRF-TOKEN="+csrf)
	req.Header.Set("X-XSRF-TOKEN", csrf)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/pdf, application/json")
	res, err := httpClient.Do(req)
	if err != nil {
		t.Fatalf("出力の要求を送れません: %v", err)
	}
	got, _ := io.ReadAll(res.Body)
	_ = res.Body.Close()
	if res.StatusCode != http.StatusOK || res.Header.Get("Content-Type") != "application/pdf" ||
		!bytes.HasPrefix(got, []byte("%PDF-")) {
		head := got[:min(len(got), 200)]
		t.Errorf("設定を付けた PDF の出力 = %d %q %q, want 200 application/pdf と %%PDF- で始まる本文",
			res.StatusCode, res.Header.Get("Content-Type"), head)
	}
}

// Dispatcher は、動いているあいだロックを持つ。
func dispatcherLocks(t *testing.T, name string) int {
	t.Helper()
	var n int
	if err := adminPool.QueryRow(t.Context(), `SELECT count(*) FROM pg_locks l JOIN pg_database d ON d.oid = l.database
		WHERE l.locktype = 'advisory' AND l.granted AND d.datname = $1`, name).Scan(&n); err != nil {
		t.Fatalf("勧告ロックの数を読めません: %v", err)
	}
	return n
}

func waitDispatcher(t *testing.T, h *harness, name string) {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for dispatcherLocks(t, name) == 0 {
		if time.Now().After(deadline) {
			t.Fatalf("起動から10秒たっても、Dispatcher が送る処理のロックを取りません: %s", h.logs.String())
		}
		time.Sleep(100 * time.Millisecond)
	}
}

// 偽の AWS は SQS の要求を断るので、転送の処理が動いていれば、キューを探せなかったことのログが出る。
func TestRun_StartsContactForwarder(t *testing.T) {
	env := testEnv(t, newDatabase(t))
	env["KEIREKIPRO_CONTACT_QUEUE_NAME"] = "contact-queue"
	env["KEIREKIPRO_CONTACT_FORWARD_TO"] = "owner@example.com"
	h := newHarness(t, env)
	stop, done := h.start(t)
	deadline := time.Now().Add(10 * time.Second)
	for h.logs.find(t, "contact_mail_queue_url_failed") == nil {
		if time.Now().After(deadline) {
			t.Fatalf("起動から10秒たっても、転送の処理がキューを探しません: %s", h.logs.String())
		}
		time.Sleep(100 * time.Millisecond)
	}
	stop()
	select {
	case code := <-done:
		if code != 0 {
			t.Errorf("終了コード = %d, want 0: %s", code, h.logs.String())
		}
	case <-time.After(30 * time.Second):
		t.Fatal("止め始めてから30秒たっても、入口が終わりません")
	}
}

// 入口が、起動すると Dispatcher を動かし、止めるときに、HTTP の受け口を止めたあと、裏の処理が終わるのを待つことを確かめる。待つ時間を過ぎても裏の処理が終わらなければ、1で終わることも確かめる。
func TestRun_StartsDispatcherAndWaitsOnShutdown(t *testing.T) {
	name := newDatabase(t)
	h := newHarness(t, testEnv(t, name))
	var finished atomic.Bool
	h.deps.workers = func(s *announcement.Service) []func(context.Context) {
		// 止める合図のあと1秒かけて終わる裏の処理を足し、入口がその終わりを待つかを確かめる
		return append(announcementWorkers(s), func(ctx context.Context) {
			<-ctx.Done()
			time.Sleep(time.Second)
			finished.Store(true)
		})
	}
	stop, done := h.start(t)
	waitDispatcher(t, h, name)
	stop()
	select {
	case code := <-done:
		if code != 0 {
			t.Errorf("終了コード = %d, want 0: %s", code, h.logs.String())
		}
	case <-time.After(30 * time.Second):
		t.Fatal("止め始めてから30秒たっても、入口が終わりません")
	}
	if !finished.Load() {
		t.Error("入口が、裏の処理が終わるのを待たずに終わりました")
	}
	if n := dispatcherLocks(t, name); n != 0 {
		t.Errorf("入口が終わったあとの送る処理のロック = %d, want 0", n)
	}
	assertReleased(t, h, name)

	t.Run("待つ時間を過ぎても裏の処理が終わらなければ、1で終わる", func(t *testing.T) {
		h := newHarness(t, testEnv(t, newDatabase(t)))
		h.deps.shutdownTimeout = 2 * time.Second
		release := make(chan struct{})
		t.Cleanup(func() { close(release) })
		h.deps.workers = func(s *announcement.Service) []func(context.Context) {
			return append(announcementWorkers(s), func(context.Context) { <-release })
		}
		stop, done := h.start(t)
		began := time.Now()
		stop()
		select {
		case code := <-done:
			assertFailed(t, h, code, "shutdown_timeout", "裏の処理が 2s のあいだに終わりません")
			if elapsed := time.Since(began); elapsed < 2*time.Second || elapsed > 15*time.Second {
				t.Errorf("止めるまでの時間 = %s, want 2秒ほど", elapsed)
			}
		case <-time.After(30 * time.Second):
			t.Fatal("待つ時間を過ぎても、入口が終わりません")
		}
	})
}

// テストの AWS の接続先は SQS に答えないので、キューを読みに行くと ERROR のログが出る。
func TestRun_StartsWithoutEventsQueue(t *testing.T) {
	name := newDatabase(t)
	h := newHarness(t, testEnv(t, name))
	stop, done := h.start(t)
	waitDispatcher(t, h, name)
	stop()
	if code := <-done; code != 0 {
		t.Errorf("終了コード = %d, want 0: %s", code, h.logs.String())
	}
	for _, record := range h.logs.records(t) {
		if event, _ := record["message"].(string); strings.HasPrefix(event, "announcement_events_") ||
			field(record, "log.level") == "ERROR" {
			t.Errorf("キューの名前が空なのに、キューを読むか誤りのログを書きました: %v", record)
		}
	}
}

// 入口が、Dispatcher が動いているあいだも、認証のメールの受け口と、組み立てたお知らせの処理を受け口に答えさせることを
// 確かめる。internal/httpapi のテストは httpapi.New に自分で AnnouncementHandlers を渡すので、
// main.go が渡し忘れても通ってしまうためである。
func TestRun_AuthMailWhileDispatcherRuns(t *testing.T) {
	name := newDatabase(t)
	h := newHarness(t, testEnv(t, name))
	stop, done := h.start(t)
	defer func() {
		stop()
		<-done
	}()
	waitDispatcher(t, h, name)

	res, err := httpClient.Post("http://"+h.addr+"/api/auth/password/reset/request", "application/json",
		strings.NewReader(`{"email":"nobody@example.com"}`))
	if err != nil {
		t.Fatalf("パスワードの再設定の要求を送れません: %v", err)
	}
	body, _ := io.ReadAll(res.Body)
	_ = res.Body.Close()
	if res.StatusCode != http.StatusNoContent {
		t.Errorf("パスワードの再設定の要求 = %d %s, want 204", res.StatusCode, body)
	}

	res, err = httpClient.Get("http://" + h.addr + "/api/public/notices")
	if err != nil {
		t.Fatalf("ログイン無しのお知らせの要求を送れません: %v", err)
	}
	body, _ = io.ReadAll(res.Body)
	_ = res.Body.Close()
	if res.StatusCode != http.StatusOK || strings.TrimSpace(string(body)) != "[]" {
		t.Errorf("ログイン無しのお知らせ = %d %s, want 200 []", res.StatusCode, body)
	}
}

// 入口が、止めるときに、パスワードの再設定の要求に答えたあとの処理が終わるのを、データベースの接続を閉じる前に待つことを
// 確かめる。
func TestRun_WaitsForPasswordResetAfterAnswer(t *testing.T) {
	name := newDatabase(t)
	h := newHarness(t, testEnv(t, name))
	stop, done := h.start(t)
	lock, err := connect(t, name).Begin(t.Context())
	if err != nil {
		t.Fatalf("トランザクションを始められません: %v", err)
	}
	defer func() { _ = lock.Rollback(context.WithoutCancel(t.Context())) }()
	if _, err := lock.Exec(t.Context(), "LOCK TABLE users IN ACCESS EXCLUSIVE MODE"); err != nil {
		t.Fatalf("利用者の表をロックできません: %v", err)
	}

	res, err := httpClient.Post("http://"+h.addr+"/api/auth/password/reset/request", "application/json",
		strings.NewReader(`{"email":"locked@example.com"}`))
	if err != nil {
		t.Fatalf("パスワードの再設定の要求を送れません: %v", err)
	}
	_ = res.Body.Close()
	if res.StatusCode != http.StatusNoContent {
		t.Errorf("利用者の表を読めないあいだの要求 = %d, want 204", res.StatusCode)
	}
	stop()
	select {
	case code := <-done:
		t.Fatalf("入口が、答えたあとの処理を待たずに %d で終わりました: %s", code, h.logs.String())
	case <-time.After(2 * time.Second):
	}
	// データベースの接続を閉じる処理も、読み込みが終わるのを待つ。入口が終わらないことだけでは、答えたあとの処理を待ったと言えない
	if record := h.logs.find(t, "stopped"); record != nil {
		t.Errorf("答えたあとの処理を待たずに、部品を閉じ始めました: %v", record)
	}
	if err := lock.Rollback(t.Context()); err != nil {
		t.Fatalf("ロックを外せません: %v", err)
	}
	select {
	case code := <-done:
		if code != 0 {
			t.Errorf("終了コード = %d, want 0: %s", code, h.logs.String())
		}
	case <-time.After(30 * time.Second):
		t.Fatal("答えたあとの処理が終わっても、入口が30秒で終わりません")
	}
	if record := h.logs.find(t, "password_reset_mail_failed"); record != nil {
		t.Errorf("答えたあとの処理が失敗しました: %v", record)
	}
}
