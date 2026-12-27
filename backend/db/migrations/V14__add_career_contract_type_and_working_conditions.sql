-- 就業形態には初期値を付ける。この列ができる前に登録した職歴と、この列を知らないバージョンのアプリが登録する職歴は、
-- 会社員の職歴として扱うためである。
-- 稼働条件の5つの列は、入力が任意なので NULL を許す。

ALTER TABLE careers
    ADD COLUMN contract_type VARCHAR(16) NOT NULL DEFAULT 'employee' CHECK (contract_type IN ('employee', 'freelance'));

ALTER TABLE resumes ADD COLUMN available_days VARCHAR(255);
ALTER TABLE resumes ADD COLUMN available_from VARCHAR(255);
ALTER TABLE resumes ADD COLUMN work_style VARCHAR(255);
ALTER TABLE resumes ADD COLUMN nearest_station VARCHAR(255);
ALTER TABLE resumes ADD COLUMN desired_rate VARCHAR(255);

COMMENT ON COLUMN careers.contract_type IS '就業形態。employee は会社員、freelance は業務委託・フリーランス';
COMMENT ON COLUMN resumes.available_days IS '稼働可能日数';
COMMENT ON COLUMN resumes.available_from IS '稼働開始可能日';
COMMENT ON COLUMN resumes.work_style IS '稼働形態';
COMMENT ON COLUMN resumes.nearest_station IS '最寄り駅';
COMMENT ON COLUMN resumes.desired_rate IS '希望単価';
