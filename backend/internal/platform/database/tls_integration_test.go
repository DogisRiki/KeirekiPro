package database

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"errors"
	"math/big"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/testcontainers/testcontainers-go"
	"github.com/testcontainers/testcontainers-go/modules/postgres"
)

// authority は、テストが作る認証局である。
type authority struct {
	cert *x509.Certificate
	key  *ecdsa.PrivateKey
	pem  string
}

// newAuthority は、自分で署名した認証局を作る。
func newAuthority(t *testing.T) authority {
	t.Helper()
	key := newKey(t)
	template := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "テストの認証局"},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(time.Hour),
		IsCA:                  true,
		BasicConstraintsValid: true,
		KeyUsage:              x509.KeyUsageCertSign,
	}
	der, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatalf("認証局の証明書を作れません: %v", err)
	}
	cert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatalf("認証局の証明書を読めません: %v", err)
	}
	return authority{cert: cert, key: key, pem: string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))}
}

func newKey(t *testing.T) *ecdsa.PrivateKey {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatalf("鍵を作れません: %v", err)
	}
	return key
}

// issue は、ホストの名前 host のサーバの証明書と鍵を作り、ファイルに書いて、その場所を返す。
func (a authority) issue(t *testing.T, host string) (certFile, keyFile string) {
	t.Helper()
	key := newKey(t)
	der, err := x509.CreateCertificate(rand.Reader, &x509.Certificate{
		SerialNumber: big.NewInt(2),
		Subject:      pkix.Name{CommonName: host},
		DNSNames:     []string{host},
		NotBefore:    time.Now().Add(-time.Hour),
		NotAfter:     time.Now().Add(time.Hour),
		KeyUsage:     x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}, a.cert, &key.PublicKey, a.key)
	if err != nil {
		t.Fatalf("サーバの証明書を作れません: %v", err)
	}
	keyDER, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatalf("サーバの鍵を書けません: %v", err)
	}
	dir := t.TempDir()
	certFile, keyFile = filepath.Join(dir, "server.cert"), filepath.Join(dir, "server.key")
	for file, block := range map[string]*pem.Block{
		certFile: {Type: "CERTIFICATE", Bytes: der},
		keyFile:  {Type: "PRIVATE KEY", Bytes: keyDER},
	} {
		if err := os.WriteFile(file, pem.EncodeToMemory(block), 0o600); err != nil {
			t.Fatalf("%s を書けません: %v", file, err)
		}
	}
	return certFile, keyFile
}

// startTLSPostgres は、TLS を受ける Postgres を動かし、そのつなぎ先を返す。証明書は、認証局 ca がホストの名前に出す。
func startTLSPostgres(t *testing.T, ca authority) Options {
	t.Helper()
	ctx := t.Context()
	caFile := filepath.Join(t.TempDir(), "ca.pem")
	if err := os.WriteFile(caFile, []byte(ca.pem), 0o600); err != nil {
		t.Fatalf("認証局の証明書を書けません: %v", err)
	}
	certFile, keyFile := ca.issue(t, testOptions.Host)
	const dir = "/tmp/testcontainers-go/postgres/"
	container, err := postgres.Run(ctx, postgresImage,
		postgres.WithDatabase("keireki_pro"),
		postgres.WithUsername("postgres"),
		postgres.WithPassword("postgres"),
		postgres.WithSSLCert(caFile, certFile, keyFile),
		testcontainers.WithCmdArgs("-c", "ssl=on", "-c", "ssl_cert_file="+dir+"server.cert", "-c", "ssl_key_file="+dir+"server.key"),
		postgres.BasicWaitStrategies(),
	)
	t.Cleanup(func() {
		if err := testcontainers.TerminateContainer(container); err != nil {
			t.Errorf("Postgres のコンテナを止められません: %v", err)
		}
	})
	if err != nil {
		t.Fatalf("TLS を受ける Postgres のコンテナを動かせません: %v", err)
	}
	port, err := container.MappedPort(ctx, "5432/tcp")
	if err != nil {
		t.Fatalf("Postgres のつなぎ先を読めません: %v", err)
	}
	opts := testOptions
	opts.Port = int(port.Num())
	return opts
}

// 認証局の証明書を渡すと、その認証局がホストの名前に出した証明書を持つデータベースにだけ、TLS でつなぐことを確かめる。
func TestOpen_VerifiesServerCertificate(t *testing.T) {
	ca := newAuthority(t)
	opts := startTLSPostgres(t, ca)

	t.Run("認証局もホストの名前も合えば、TLS でつなぐ", func(t *testing.T) {
		opts := opts
		opts.RootCAs = ca.pem
		pool, err := Open(t.Context(), opts)
		if err != nil {
			t.Fatalf("Open: %v", err)
		}
		t.Cleanup(pool.Close)
		var encrypted bool
		if err := pool.QueryRow(t.Context(), "SELECT ssl FROM pg_stat_ssl WHERE pid = pg_backend_pid()").Scan(&encrypted); err != nil || !encrypted {
			t.Errorf("TLS の接続 = %t, %v, want true", encrypted, err)
		}
	})

	t.Run("別の認証局なら断る", func(t *testing.T) {
		opts := opts
		opts.RootCAs = newAuthority(t).pem
		var unknown x509.UnknownAuthorityError
		if err := openError(t, opts); !errors.As(err, &unknown) {
			t.Errorf("Open の誤り = %v, want 知らない認証局の誤り", err)
		}
	})

	t.Run("ホストの名前が証明書と違えば断る", func(t *testing.T) {
		opts := opts
		opts.RootCAs = ca.pem
		opts.Host = addressOf(t, opts.Host)
		var mismatch x509.HostnameError
		if err := openError(t, opts); !errors.As(err, &mismatch) {
			t.Errorf("Open の誤り = %v, want ホストの名前が違う誤り", err)
		}
	})

	t.Run("データベースが TLS を受けなければ断る", func(t *testing.T) {
		opts := testOptions
		opts.RootCAs = ca.pem
		if err := openError(t, opts); err == nil || !strings.Contains(err.Error(), "TLS") {
			t.Errorf("Open の誤り = %v, want TLS を受けない誤り", err)
		}
	})

	t.Run("認証局の証明書の束を読めなければ断る", func(t *testing.T) {
		opts := opts
		opts.RootCAs = "証明書ではない"
		if err := openError(t, opts); err == nil || !strings.Contains(err.Error(), "認証局の証明書の束を読めません") {
			t.Errorf("Open の誤り = %v, want 認証局の証明書の束を読めない誤り", err)
		}
	})
}

// openError は、opts でつなげないことを確かめ、その誤りを返す。
func openError(t *testing.T, opts Options) error {
	t.Helper()
	pool, err := Open(t.Context(), opts)
	if err == nil {
		pool.Close()
		t.Error("Open の誤り = nil, want つなげない誤り")
	}
	return err
}

// addressOf は、ホストの名前 host の IPv4 のアドレスを返す。
func addressOf(t *testing.T, host string) string {
	t.Helper()
	addresses, err := net.DefaultResolver.LookupNetIP(t.Context(), "ip4", host)
	if err != nil {
		t.Fatalf("%s のアドレスを引けません: %v", host, err)
	}
	return addresses[0].Unmap().String()
}

// 埋め込んだ RDS の証明書の束が、東京リージョンの3つの認証局の、自分で署名した証明書だけを持つことを確かめる。
func TestRDSRootCAs_TokyoRootsOnly(t *testing.T) {
	var certificates [][]byte
	for rest := []byte(RDSRootCAs); ; {
		var block *pem.Block
		if block, rest = pem.Decode(rest); block == nil {
			break
		}
		certificates = append(certificates, block.Bytes)
	}
	if len(certificates) != 3 {
		t.Fatalf("証明書の数 = %d, want 3", len(certificates))
	}
	for _, der := range certificates {
		cert, err := x509.ParseCertificate(der)
		if err != nil {
			t.Fatalf("証明書を読めません: %v", err)
		}
		if err := cert.CheckSignatureFrom(cert); err != nil || !strings.HasPrefix(cert.Subject.CommonName, "Amazon RDS ap-northeast-1 Root CA ") {
			t.Errorf("証明書 %q, 署名の確かめ %v, want 東京リージョンの、自分で署名した認証局", cert.Subject.CommonName, err)
		}
	}
}
