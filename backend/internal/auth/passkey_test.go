package auth

import (
	"math"
	"testing"

	"github.com/go-webauthn/webauthn/protocol/webauthncbor"
	"github.com/go-webauthn/webauthn/protocol/webauthncose"
	"github.com/jackc/pgx/v5/pgtype"
)

func TestPasskeyAlgorithm(t *testing.T) {
	key := func(kind webauthncose.COSEKeyType, algorithm webauthncose.COSEAlgorithmIdentifier) webauthncose.PublicKeyData {
		return webauthncose.PublicKeyData{KeyType: int64(kind), Algorithm: int64(algorithm)}
	}
	for name, tc := range map[string]struct {
		key  any
		want int32
	}{
		"ML-DSA-65": {webauthncose.AKPPublicKeyData{
			PublicKeyData: key(webauthncose.AKP, webauthncose.AlgMLDSA65), PublicKey: make([]byte, 1952),
		}, -49},
		"RS256": {webauthncose.RSAPublicKeyData{
			PublicKeyData: key(webauthncose.RSAKey, webauthncose.AlgRS256), Modulus: []byte{0xc1, 0x01}, Exponent: []byte{1, 0, 1},
		}, -257},
	} {
		t.Run(name, func(t *testing.T) {
			raw, err := webauthncbor.Marshal(tc.key)
			if err != nil {
				t.Fatal(err)
			}
			if got, err := passkeyAlgorithm(raw); err != nil || got != tc.want {
				t.Errorf("passkeyAlgorithm = %d, %v, want %d", got, err, tc.want)
			}
		})
	}
	if got, err := passkeyAlgorithm([]byte("x")); err == nil {
		t.Errorf("読めない公開鍵の passkeyAlgorithm = %d, nil, want 誤り", got)
	}
	for _, algorithm := range []webauthncose.COSEAlgorithmIdentifier{math.MinInt32 - 1, math.MaxInt32 + 1} {
		raw, err := webauthncbor.Marshal(webauthncose.RSAPublicKeyData{
			PublicKeyData: key(webauthncose.RSAKey, algorithm), Modulus: []byte{0xc1, 0x01}, Exponent: []byte{1, 0, 1},
		})
		if err != nil {
			t.Fatal(err)
		}
		if got, err := passkeyAlgorithm(raw); err == nil {
			t.Errorf("方式 %d の passkeyAlgorithm = %d, nil, want 誤り", algorithm, got)
		}
	}
}

func TestPasskeyUserName(t *testing.T) {
	s := New(Deps{App: devApp(t)})
	for _, tc := range []struct {
		email, username pgtype.Text
		want            string
	}{
		{someText("a@example.com"), someText("taro"), "a@example.com"},
		{pgtype.Text{}, someText("taro"), "taro"},
		{pgtype.Text{}, someText("  "), "KeirekiPro"},
	} {
		if got := s.passkeyUserName(tc.email, tc.username); got != tc.want {
			t.Errorf("passkeyUserName(%v, %v) = %q, want %q", tc.email, tc.username, got, tc.want)
		}
	}
}
