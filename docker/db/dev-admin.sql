-- 開発環境の管理者を作る。start-dev.sh が、backend の起動のあとに動かす。本番では動かさない。
-- パスワードは Passw0rd!(bcrypt の強さ 10)である。start-dev.sh が表示する値と揃える。
-- backend は、パスキーも2段階認証も無い管理者のログインを断る。パスワードだけでログインできるように、
-- 仮のパスキーを付ける。鍵の中身が無いので、このパスキーでのログインと本人確認はできない。
WITH created AS (
    INSERT INTO users (id, email, password, username, two_factor_auth_enabled, created_at, updated_at, email_verified_at)
    VALUES (gen_random_uuid(), 'admin@example.com', '$2a$10$/hGD5keoxMgQAHr4ML99Y.ojANrslhau/Z1ef5RbPpWQoKqsx/08W',
        '開発用管理者', FALSE, NOW(), NOW(), NOW())
    ON CONFLICT (email) DO NOTHING
    RETURNING id
), roled AS (
    INSERT INTO user_roles (user_id, role_id, created_at)
    SELECT created.id, roles.id, NOW() FROM created CROSS JOIN roles WHERE roles.name IN ('USER', 'ADMIN')
), versioned AS (
    INSERT INTO user_token_versions (user_id, token_version, updated_at)
    SELECT id, 0, NOW() FROM created
)
INSERT INTO user_passkeys (id, user_id, credential_id, public_key, algorithm, sign_count, aaguid,
    backup_eligible, backup_state, name, created_at)
SELECT gen_random_uuid(), id, uuid_send(gen_random_uuid()), '', -7, 0, uuid_send('00000000-0000-0000-0000-000000000000'),
    FALSE, FALSE, '仮のパスキー', NOW()
FROM created;
