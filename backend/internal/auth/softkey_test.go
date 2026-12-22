package auth

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"testing"

	"github.com/go-webauthn/webauthn/protocol/webauthncbor"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"

	"github.com/DogisRiki/KeirekiPro/backend/internal/platform/database/sqlcgen"
)

const chromeOnWindows = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/156.0.0.0 Safari/537.36"

// softKey は、端末の代わりに、ES256 のパスキーを作って署名する。項目を変えると、正しくない応答も作れる。
type softKey struct {
	private    *ecdsa.PrivateKey
	id         []byte
	userHandle []byte
	count      uint32
	origin     string
	// unverified が真なら、端末が本人を確かめなかった応答を作る。
	unverified bool
}

func newSoftKey(t *testing.T) *softKey {
	t.Helper()
	private, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	id := uuid.New()
	return &softKey{private: private, id: id[:], origin: "http://localhost:5173"}
}

func b64(b []byte) string { return base64.RawURLEncoding.EncodeToString(b) }

func mustJSON(t *testing.T, v any) []byte {
	t.Helper()
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func (k *softKey) clientData(t *testing.T, kind, challenge string) []byte {
	t.Helper()
	return mustJSON(t, map[string]any{"type": kind, "challenge": challenge, "origin": k.origin, "crossOrigin": false})
}

// authenticatorData の旗の値は、WebAuthn の決まりの、利用者が触れた(0x01)、本人を確かめた(0x04)、鍵の情報を含む(0x40)である。
func (k *softKey) authenticatorData(rpID string, flags byte) []byte {
	hash := sha256.Sum256([]byte(rpID))
	if !k.unverified {
		flags |= 0x04
	}
	return binary.BigEndian.AppendUint32(append(hash[:], flags|0x01), k.count)
}

// create は、作成の始まりの値 options に答えて、パスキーを作る。
func (k *softKey) create(t *testing.T, options json.RawMessage) []byte {
	t.Helper()
	var o struct {
		Challenge string `json:"challenge"`
		RP        struct {
			ID string `json:"id"`
		} `json:"rp"`
		User struct {
			ID string `json:"id"`
		} `json:"user"`
	}
	if err := json.Unmarshal(options, &o); err != nil {
		t.Fatal(err)
	}
	handle, err := base64.RawURLEncoding.DecodeString(o.User.ID)
	if err != nil {
		t.Fatal(err)
	}
	k.userHandle = handle
	point, err := k.private.PublicKey.Bytes()
	if err != nil {
		t.Fatal(err)
	}
	// 鍵の種類(1)は EC2 の 2、方式(3)は ES256 の -7、曲線(-1)は P-256 の 1 である。
	public, err := webauthncbor.Marshal(map[int]any{1: 2, 3: -7, -1: 1, -2: point[1:33], -3: point[33:]})
	if err != nil {
		t.Fatal(err)
	}
	data := append(k.authenticatorData(o.RP.ID, 0x40), make([]byte, 16)...)
	data = append(data, 0, byte(len(uuid.UUID{})))
	data = append(append(data, k.id...), public...)
	object, err := webauthncbor.Marshal(map[string]any{"fmt": "none", "attStmt": map[string]any{}, "authData": data})
	if err != nil {
		t.Fatal(err)
	}
	return k.credential(t, map[string]any{
		"clientDataJSON":    b64(k.clientData(t, "webauthn.create", o.Challenge)),
		"attestationObject": b64(object),
		"transports":        []string{"internal"},
	})
}

// sign は、ログインか確かめ直しの始まりの値 options に答えて、署名する。
func (k *softKey) sign(t *testing.T, options json.RawMessage) []byte {
	t.Helper()
	var o struct {
		Challenge string `json:"challenge"`
		RPID      string `json:"rpId"`
	}
	if err := json.Unmarshal(options, &o); err != nil {
		t.Fatal(err)
	}
	client := k.clientData(t, "webauthn.get", o.Challenge)
	data := k.authenticatorData(o.RPID, 0)
	clientHash := sha256.Sum256(client)
	digest := sha256.Sum256(append(append([]byte{}, data...), clientHash[:]...))
	signature, err := ecdsa.SignASN1(rand.Reader, k.private, digest[:])
	if err != nil {
		t.Fatal(err)
	}
	return k.credential(t, map[string]any{
		"clientDataJSON":    b64(client),
		"authenticatorData": b64(data),
		"signature":         b64(signature),
		"userHandle":        b64(k.userHandle),
	})
}

func (k *softKey) credential(t *testing.T, response map[string]any) []byte {
	t.Helper()
	return mustJSON(t, map[string]any{
		"id": b64(k.id), "rawId": b64(k.id), "type": "public-key",
		"response": response, "clientExtensionResults": map[string]any{},
	})
}

// verifiedPasskey は、利用者 id のために作り、確かめ終えたパスキーを返す。
func verifiedPasskey(t *testing.T, s *Service, id uuid.UUID, k *softKey) newPasskey {
	t.Helper()
	u := passkeyUser{id: id, name: "taro"}
	options, err := s.beginPasskeyCreation(t.Context(), ceremonyAccount, u, "")
	if err != nil {
		t.Fatalf("beginPasskeyCreation: %v", err)
	}
	p, err := s.finishPasskeyCreation(t.Context(), options.Ceremony, ceremonyAccount, u, "", k.create(t, options.PublicKey), chromeOnWindows)
	if err != nil {
		t.Fatalf("finishPasskeyCreation: %v", err)
	}
	return p
}

// addSoftKey は、利用者 id にパスキーの行を足す。パスワードは変えない。
func addSoftKey(t *testing.T, s *Service, id uuid.UUID) *softKey {
	t.Helper()
	k := newSoftKey(t)
	err := s.insertPasskey(t.Context(), sqlcgen.New(testPool), pgtype.UUID{Bytes: id, Valid: true}, verifiedPasskey(t, s, id, k), s.dbNow())
	if err != nil {
		t.Fatalf("insertPasskey: %v", err)
	}
	return k
}

func passkeysOf(t *testing.T, id uuid.UUID) []sqlcgen.UserPasskey {
	t.Helper()
	rows, err := loadPasskeys(t.Context(), sqlcgen.New(testPool), id)
	if err != nil {
		t.Fatal(err)
	}
	return rows
}

// registrationInput は、登録のリンクで作成を始めてパスキーを作り、登録の仕上げに渡す値を返す。使えないリンクなら、パスキーを作らない。
func registrationInput(t *testing.T, s *Service, token, username string) CompleteRegistrationInput {
	t.Helper()
	options, _, err := s.StartRegistrationPasskey(t.Context(), token, username)
	if err != nil {
		t.Fatalf("StartRegistrationPasskey: %v", err)
	}
	in := CompleteRegistrationInput{Token: token, Username: username, Ceremony: options.Ceremony, UserAgent: chromeOnWindows}
	if options.Ceremony != "" {
		in.Credential = newSoftKey(t).create(t, options.PublicKey)
	}
	return in
}

// insertPasskeyRow は、利用者 id にパスキーの行を足す。端末の応答を使わないので、足したパスキーではログインできない。
func insertPasskeyRow(t *testing.T, id uuid.UUID) {
	t.Helper()
	credentialID := uuid.New()
	if _, err := testPool.Exec(t.Context(),
		`INSERT INTO user_passkeys (id, user_id, credential_id, public_key, algorithm, sign_count, transports, aaguid, backup_eligible, backup_state, name, created_at)
		 VALUES (gen_random_uuid(), $1::uuid, $2, '\x00', -7, 0, '{}', $2, false, false, 'Windows の Chrome', now())`,
		id.String(), credentialID[:]); err != nil {
		t.Fatalf("パスキーの行を足せない: %v", err)
	}
}
