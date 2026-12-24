-- 日時の列は、今の表と同じく日本の時刻の見た目を入れる。
-- 退会した人の名前とメールアドレスを残さないように、写しを持たず、users を参照する。退会すると参照が NULL になる。
-- コマンドの操作には操作者が居ないので、actor_id の NULL が退会なのかコマンドなのかは、change_type で見分ける。

CREATE TABLE admin_role_changes (
    id UUID PRIMARY KEY,
    change_type VARCHAR(20) NOT NULL
        CHECK (change_type IN ('grant', 'revoke', 'grant_command', 'revoke_command')),
    actor_id UUID REFERENCES users(id) ON DELETE SET NULL,
    target_id UUID REFERENCES users(id) ON DELETE SET NULL,
    changed_at TIMESTAMP(6) NOT NULL
);

CREATE INDEX idx_admin_role_changes_changed_at ON admin_role_changes (changed_at);
CREATE INDEX idx_admin_role_changes_actor_id ON admin_role_changes (actor_id);
CREATE INDEX idx_admin_role_changes_target_id ON admin_role_changes (target_id);

COMMENT ON TABLE admin_role_changes IS '管理者権限の変更履歴';
COMMENT ON COLUMN admin_role_changes.id IS '識別子';
COMMENT ON COLUMN admin_role_changes.change_type IS '操作の種類(grant: 付与、revoke: 解除、grant_command: コマンドでの付与、revoke_command: コマンドでの解除)';
COMMENT ON COLUMN admin_role_changes.actor_id IS '操作した管理者のユーザーID';
COMMENT ON COLUMN admin_role_changes.target_id IS '権限が変わったユーザーのユーザーID';
COMMENT ON COLUMN admin_role_changes.changed_at IS '操作日時';
