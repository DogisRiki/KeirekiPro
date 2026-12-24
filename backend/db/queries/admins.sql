-- 管理者の数を読んで決める操作を1つずつ処理するために、役割 ADMIN の行をロックする。
-- 役割の行を参照する user_roles への行の追加を止めないように、FOR UPDATE より弱い FOR NO KEY UPDATE を使う。
-- name: LockAdminRole :exec
SELECT id FROM roles WHERE name = 'ADMIN' FOR NO KEY UPDATE;

-- name: IsAdmin :one
SELECT EXISTS (
    SELECT 1
    FROM user_roles ur
        JOIN roles r ON r.id = ur.role_id
    WHERE ur.user_id = $1 AND r.name = 'ADMIN'
);

-- name: ExistsOtherAdmin :one
SELECT EXISTS (
    SELECT 1
    FROM user_roles ur
        JOIN roles r ON r.id = ur.role_id
    WHERE ur.user_id <> $1 AND r.name = 'ADMIN'
);

-- name: CountAdmins :one
SELECT COUNT(*)
FROM user_roles ur
    JOIN roles r ON r.id = ur.role_id
WHERE r.name = 'ADMIN';

-- name: ListAdmins :many
SELECT
    u.id,
    u.username,
    u.email,
    ur.created_at AS granted_at,
    EXISTS (SELECT 1 FROM user_passkeys k WHERE k.user_id = u.id) AS has_passkey
FROM user_roles ur
    JOIN roles r ON r.id = ur.role_id
    JOIN users u ON u.id = ur.user_id
WHERE r.name = 'ADMIN'
ORDER BY ur.created_at, u.id
LIMIT @page_size::bigint OFFSET @page_offset::bigint;

-- name: SearchAdminCandidates :many
-- pattern の % と _ と \ は、呼ぶ側が \ を前に付ける。
SELECT
    u.id,
    u.username,
    u.email,
    u.created_at,
    (u.email IS NOT NULL AND u.email_verified_at IS NOT NULL)::boolean AS has_verified_email,
    EXISTS (SELECT 1 FROM user_passkeys k WHERE k.user_id = u.id) AS has_passkey,
    EXISTS (
        SELECT 1
        FROM user_roles ur
            JOIN roles r ON r.id = ur.role_id
        WHERE ur.user_id = u.id AND r.name = 'ADMIN'
    ) AS is_admin
FROM users u
WHERE u.username ILIKE '%' || @pattern::text || '%' ESCAPE '\'
   OR u.email ILIKE '%' || @pattern::text || '%' ESCAPE '\'
ORDER BY u.username, u.id
LIMIT 50;

-- name: InsertAdminRoleChange :exec
INSERT INTO admin_role_changes (id, change_type, actor_id, target_id, changed_at)
VALUES (@id, @change_type, sqlc.narg(actor_id), @target_id, @changed_at);

-- name: CountAdminRoleChanges :one
SELECT COUNT(*) FROM admin_role_changes;

-- name: ListAdminRoleChanges :many
SELECT
    c.id,
    c.change_type,
    c.changed_at,
    c.actor_id,
    a.username AS actor_username,
    a.email AS actor_email,
    c.target_id,
    t.username AS target_username,
    t.email AS target_email
FROM admin_role_changes c
    LEFT JOIN users a ON a.id = c.actor_id
    LEFT JOIN users t ON t.id = c.target_id
ORDER BY c.changed_at DESC, c.id DESC
LIMIT @page_size::bigint OFFSET @page_offset::bigint;
