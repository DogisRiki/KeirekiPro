// Package database は、PostgreSQL への pgx の接続の束を作る。
// つなぎ先の値は引数で受け取り、設定の部品を読まない。
package database

import (
	"context"
	"crypto/x509"
	_ "embed" // RDS の証明書の束を埋め込む
	"fmt"
	"net"
	"net/url"
	"strconv"

	"github.com/jackc/pgx/v5/pgxpool"
)

// MaxConns は、接続の束の接続の最大である。接続の最大は10にする。
const MaxConns = 10

// TimeZone は、接続ごとに設定する時間帯である。日時を日本の時刻で読み書きするためである。
const TimeZone = "Asia/Tokyo"

// RDSRootCAs は、東京リージョンの RDS の認証局の証明書の束(PEM)である。AWS が次の場所で配る。
// https://truststore.pki.rds.amazonaws.com/ap-northeast-1/ap-northeast-1-bundle.pem
//
//go:embed rds-ap-northeast-1-bundle.pem
var RDSRootCAs string

// Options は、データベースのつなぎ先である。
type Options struct {
	Host     string
	Port     int
	Database string
	User     string
	Password string
	// RootCAs は、つなぎ先の証明書を確かめるための、認証局の証明書の束(PEM)である。
	// 空でなければ、証明書とホストの名前を確かめた TLS だけでつなぐ。
	// 空なら、データベースが TLS を受けるときは証明書を確かめない TLS で、受けないときは TLS を使わずにつなぐ。
	RootCAs string
}

// Open は、接続の束を作り、1回つないで確かめてから返す。
// 誤りには、パスワードを書かない。
func Open(ctx context.Context, opts Options) (*pgxpool.Pool, error) {
	sslmode := "prefer"
	if opts.RootCAs != "" {
		sslmode = "verify-full"
	}
	connURL := url.URL{
		Scheme:   "postgres",
		User:     url.UserPassword(opts.User, opts.Password),
		Host:     net.JoinHostPort(opts.Host, strconv.Itoa(opts.Port)),
		Path:     "/" + opts.Database,
		RawQuery: "sslmode=" + sslmode,
	}
	config, err := pgxpool.ParseConfig(connURL.String())
	if err != nil {
		// 接続の文字列にはパスワードが入るので、誤りの中身を返さない。
		return nil, fmt.Errorf("database: %s:%d/%s への接続の設定を作れません", opts.Host, opts.Port, opts.Database)
	}
	if opts.RootCAs != "" {
		roots := x509.NewCertPool()
		if !roots.AppendCertsFromPEM([]byte(opts.RootCAs)) {
			return nil, fmt.Errorf("database: %s:%d/%s の証明書を確かめるための、認証局の証明書の束を読めません", opts.Host, opts.Port, opts.Database)
		}
		config.ConnConfig.TLSConfig.RootCAs = roots
	}
	config.MaxConns = MaxConns
	config.ConnConfig.RuntimeParams["timezone"] = TimeZone

	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		return nil, fmt.Errorf("database: 接続の束を作れません: %w", err)
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("database: %s:%d/%s につなげません: %w", opts.Host, opts.Port, opts.Database, err)
	}
	return pool, nil
}
