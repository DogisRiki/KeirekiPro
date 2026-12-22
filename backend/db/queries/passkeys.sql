-- 時刻は、呼ぶ側が渡す。

-- 登録した順に返す。同じ時刻に登録したものの順を毎回同じにするため、id も並べる条件に足す。
-- name: ListUserPasskeys :many
SELECT *
FROM user_passkeys
WHERE user_id = $1
ORDER BY created_at, id;

-- name: CountUserPasskeys :one
SELECT COUNT(*) FROM user_passkeys WHERE user_id = $1;

-- 認証器が決めたIDが、すでに登録されたものと同じときは、データベースがエラーを返す。
-- name: InsertUserPasskey :exec
INSERT INTO user_passkeys (
    id,
    user_id,
    credential_id,
    public_key,
    algorithm,
    sign_count,
    transports,
    aaguid,
    backup_eligible,
    backup_state,
    name,
    created_at
) VALUES (
    $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12
);

-- 署名の確かめのあいだに消されたパスキーでは、行を返さない。
-- name: RecordUserPasskeyUse :execrows
UPDATE user_passkeys
SET sign_count = $3,
    backup_state = $4,
    last_used_at = $5
WHERE id = $1 AND user_id = $2;

-- name: DeleteUserPasskey :one
DELETE FROM user_passkeys WHERE id = $1 AND user_id = $2 RETURNING name;

-- name: DeleteUserPasskeys :exec
DELETE FROM user_passkeys WHERE user_id = $1;
