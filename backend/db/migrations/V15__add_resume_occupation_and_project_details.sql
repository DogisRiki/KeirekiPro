-- 職種、URL、規模は、入力が任意なので NULL を許す。
-- 追加した作業工程の列には初期値を付ける。この列を知らないバージョンのアプリが登録するプロジェクトも、読めるようにするためである。
-- 職種と作業工程のコードは、選択肢を増やすたびにマイグレーションが必要になるのを避けるため、CHECK で制限しない。アプリが検査する。

ALTER TABLE resumes ADD COLUMN occupation VARCHAR(32);

ALTER TABLE projects ADD COLUMN url VARCHAR(255);
ALTER TABLE projects ADD COLUMN scale VARCHAR(255);
ALTER TABLE projects ADD COLUMN additional_processes TEXT[] NOT NULL DEFAULT '{}';

COMMENT ON COLUMN resumes.occupation IS '職種のコード。NULL は未選択';
COMMENT ON COLUMN projects.url IS '公開したサービスなどのURL';
COMMENT ON COLUMN projects.scale IS '規模';
COMMENT ON COLUMN projects.additional_processes IS '真偽の列が無い作業工程のコード';
