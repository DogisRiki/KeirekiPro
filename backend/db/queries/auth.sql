-- 時刻は、user_roles の付与日時だけをデータベースの NOW() で決め、ほかは呼ぶ側が渡す。
-- 利用者を読む3つの問い合わせは、外部認証の連携とロールを LEFT JOIN でつなぐため、
-- 連携の数とロールの数を掛けた数の行を返す。呼ぶ側が、重なった行をまとめる。
-- 世代の番号も同じ文で読む。パスワードのハッシュと世代の番号が、同じ時点の値になるようにするためである。
-- 世代の番号の行が無いときは 0 を返す。

-- name: GetUserRowsByID :many
SELECT
    u.id AS u_id,
    u.email AS u_email,
    u.password AS u_password,
    u.username AS u_username,
    u.profile_image AS u_profile_image,
    u.two_factor_auth_enabled AS u_two_factor_auth_enabled,
    u.created_at AS u_created_at,
    u.updated_at AS u_updated_at,
    u.email_verified_at AS u_email_verified_at,
    u.pending_email AS u_pending_email,
    u.admin_mail_opt_in AS u_admin_mail_opt_in,
    p.id AS p_id,
    p.provider_name AS p_provider_name,
    p.provider_user_id AS p_provider_user_id,
    p.created_at AS p_created_at,
    p.updated_at AS p_updated_at,
    r.name AS r_name,
    COALESCE(v.token_version, 0)::bigint AS v_token_version,
    EXISTS (SELECT 1 FROM user_passkeys k WHERE k.user_id = u.id) AS u_has_passkey
FROM users u
    LEFT JOIN user_auth_providers p ON p.user_id = u.id
    LEFT JOIN user_roles ur ON ur.user_id = u.id
    LEFT JOIN roles r ON r.id = ur.role_id
    LEFT JOIN user_token_versions v ON v.user_id = u.id
WHERE u.id = $1;

-- name: GetUserRowsByEmail :many
SELECT
    u.id AS u_id,
    u.email AS u_email,
    u.password AS u_password,
    u.username AS u_username,
    u.profile_image AS u_profile_image,
    u.two_factor_auth_enabled AS u_two_factor_auth_enabled,
    u.created_at AS u_created_at,
    u.updated_at AS u_updated_at,
    u.email_verified_at AS u_email_verified_at,
    u.pending_email AS u_pending_email,
    u.admin_mail_opt_in AS u_admin_mail_opt_in,
    p.id AS p_id,
    p.provider_name AS p_provider_name,
    p.provider_user_id AS p_provider_user_id,
    p.created_at AS p_created_at,
    p.updated_at AS p_updated_at,
    r.name AS r_name,
    COALESCE(v.token_version, 0)::bigint AS v_token_version,
    EXISTS (SELECT 1 FROM user_passkeys k WHERE k.user_id = u.id) AS u_has_passkey
FROM users u
    LEFT JOIN user_auth_providers p ON p.user_id = u.id
    LEFT JOIN user_roles ur ON ur.user_id = u.id
    LEFT JOIN roles r ON r.id = ur.role_id
    LEFT JOIN user_token_versions v ON v.user_id = u.id
WHERE u.email = $1;

-- 外部認証の連携から利用者を探す。連携は INNER JOIN でつなぐため、
-- 返る行の連携は、探した1件だけである。呼ぶ側は、見つけた利用者の id で GetUserRowsByID を呼び直す。
-- name: GetUserRowsByProvider :many
SELECT
    u.id AS u_id,
    u.email AS u_email,
    u.password AS u_password,
    u.username AS u_username,
    u.profile_image AS u_profile_image,
    u.two_factor_auth_enabled AS u_two_factor_auth_enabled,
    u.created_at AS u_created_at,
    u.updated_at AS u_updated_at,
    u.email_verified_at AS u_email_verified_at,
    u.pending_email AS u_pending_email,
    u.admin_mail_opt_in AS u_admin_mail_opt_in,
    p.id AS p_id,
    p.provider_name AS p_provider_name,
    p.provider_user_id AS p_provider_user_id,
    p.created_at AS p_created_at,
    p.updated_at AS p_updated_at,
    r.name AS r_name,
    COALESCE(v.token_version, 0)::bigint AS v_token_version,
    EXISTS (SELECT 1 FROM user_passkeys k WHERE k.user_id = u.id) AS u_has_passkey
FROM users u
    INNER JOIN user_auth_providers p ON u.id = p.user_id
    LEFT JOIN user_roles ur ON ur.user_id = u.id
    LEFT JOIN roles r ON r.id = ur.role_id
    LEFT JOIN user_token_versions v ON v.user_id = u.id
WHERE p.provider_name = sqlc.arg(provider_name)
    AND p.provider_user_id = sqlc.arg(provider_user_id);

-- 利用者の情報を書き換える操作を1つずつ処理するために、利用者の行をロックする。利用者が居なければ何もしない。
-- 利用者の行を参照する表への行の追加を止めないように、FOR UPDATE より弱い FOR NO KEY UPDATE を使う。
-- name: LockUser :exec
SELECT id FROM users WHERE id = $1 FOR NO KEY UPDATE;

-- 作成日時は書き換えない。
-- メールアドレスの一意の制約に反したときは、データベースがエラーを返す。
-- name: UpsertUser :exec
INSERT INTO users (
    id,
    email,
    password,
    username,
    profile_image,
    two_factor_auth_enabled,
    created_at,
    updated_at,
    email_verified_at,
    pending_email,
    admin_mail_opt_in
) VALUES (
    $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11
)
ON CONFLICT (id) DO UPDATE SET
    email = EXCLUDED.email,
    password = EXCLUDED.password,
    username = EXCLUDED.username,
    profile_image = EXCLUDED.profile_image,
    two_factor_auth_enabled = EXCLUDED.two_factor_auth_enabled,
    updated_at = EXCLUDED.updated_at,
    email_verified_at = EXCLUDED.email_verified_at,
    pending_email = EXCLUDED.pending_email,
    admin_mail_opt_in = EXCLUDED.admin_mail_opt_in;

-- name: DeleteUserAuthProviders :exec
DELETE FROM user_auth_providers WHERE user_id = $1;

-- name: InsertUserAuthProvider :exec
INSERT INTO user_auth_providers (
    id,
    user_id,
    provider_name,
    provider_user_id,
    created_at,
    updated_at
) VALUES (
    $1, $2, $3, $4, $5, $6
);

-- 役割を付けた日時を変えないように、残す役割の行には触れない。
-- name: DeleteUserRolesExcept :exec
DELETE FROM user_roles
WHERE user_id = sqlc.arg(user_id)::uuid
    AND role_id NOT IN (SELECT id FROM roles WHERE name = ANY(sqlc.arg(role_names)::text[]));

-- ロールの名前からロールの id を引いて付ける。名前の無いロールは付けない。
-- name: InsertUserRole :exec
INSERT INTO user_roles (user_id, role_id, created_at)
SELECT sqlc.arg(user_id)::uuid, id, NOW()
FROM roles
WHERE name = sqlc.arg(role_name)
ON CONFLICT (user_id, role_id) DO NOTHING;

-- 行が無いとき、呼ぶ側は世代の番号を 0 として扱う。
-- name: GetTokenVersion :one
SELECT token_version FROM user_token_versions WHERE user_id = $1;

-- ログインの状態の値を確かめるときに読む。利用者が居なければ行を返さない。世代の番号の行だけが無いときは 0 を返す。
-- role_names は、利用者が今持つ役割の名前で、役割が無ければ空の並びである。
-- name: GetExistingUserTokenState :one
SELECT
    COALESCE(v.token_version, 0)::bigint AS token_version,
    ARRAY(
        SELECT r.name::text
        FROM user_roles ur
            JOIN roles r ON r.id = ur.role_id
        WHERE ur.user_id = u.id
    )::text[] AS role_names,
    EXISTS (SELECT 1 FROM user_passkeys k WHERE k.user_id = u.id) AS has_passkey
FROM users u
    LEFT JOIN user_token_versions v ON v.user_id = u.id
WHERE u.id = $1;

-- name: InsertTokenVersion :exec
INSERT INTO user_token_versions (user_id, token_version, updated_at)
VALUES ($1, 0, $2);

-- name: IncrementTokenVersion :exec
UPDATE user_token_versions
SET token_version = token_version + 1,
    updated_at = $2
WHERE user_id = $1;
