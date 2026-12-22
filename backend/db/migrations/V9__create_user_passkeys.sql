-- パスキーでの登録とログインのために、利用者が登録したパスキーの表を足す。
-- 日時の列は、今の表と同じく日本の時刻の見た目を入れる。
-- 公開鍵は、署名の方式によって長さが大きく違うので、長さを決めない型にする。

CREATE TABLE user_passkeys (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    credential_id BYTEA NOT NULL UNIQUE,
    public_key BYTEA NOT NULL,
    algorithm INTEGER NOT NULL,
    sign_count BIGINT NOT NULL,
    transports TEXT[] NOT NULL DEFAULT '{}',
    aaguid BYTEA NOT NULL,
    backup_eligible BOOLEAN NOT NULL,
    backup_state BOOLEAN NOT NULL,
    name VARCHAR(255) NOT NULL,
    created_at TIMESTAMP(6) NOT NULL,
    last_used_at TIMESTAMP(6)
);

CREATE INDEX idx_user_passkeys_user_id ON user_passkeys (user_id);

COMMENT ON TABLE user_passkeys IS 'パスキー';
COMMENT ON COLUMN user_passkeys.id IS '識別子';
COMMENT ON COLUMN user_passkeys.user_id IS 'ユーザーID';
COMMENT ON COLUMN user_passkeys.credential_id IS '認証器が決めたパスキーのID';
COMMENT ON COLUMN user_passkeys.public_key IS '公開鍵(COSE の形)';
COMMENT ON COLUMN user_passkeys.algorithm IS '署名の方式(COSE の番号)';
COMMENT ON COLUMN user_passkeys.sign_count IS '認証器が数えた署名の回数';
COMMENT ON COLUMN user_passkeys.transports IS '認証器とのつなぎ方';
COMMENT ON COLUMN user_passkeys.aaguid IS '認証器の種類のID';
COMMENT ON COLUMN user_passkeys.backup_eligible IS 'ほかの端末と同期できるパスキーかどうか';
COMMENT ON COLUMN user_passkeys.backup_state IS 'ほかの端末と同期されているかどうか';
COMMENT ON COLUMN user_passkeys.name IS 'パスキー名';
COMMENT ON COLUMN user_passkeys.created_at IS '登録日時';
COMMENT ON COLUMN user_passkeys.last_used_at IS '最終利用日時';
