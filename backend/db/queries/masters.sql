-- 並べ方は指定しない。
-- name: ListCertificationNames :many
SELECT
    name
FROM
    certification_mst;

-- 並べ方は指定しない。
-- name: ListSnsPlatformNames :many
SELECT
    name
FROM
    sns_platform_mst;

-- 呼ぶ側が、大分類と小分類で答えの鍵に振り分ける。
-- name: ListTechStacks :many
SELECT
    c.main_category,
    c.sub_category,
    m.name
FROM
    tech_stack_category_mst c
    JOIN tech_stack_mst m ON m.category_code = c.code
ORDER BY
    c.main_category,
    c.sub_category,
    m.id;
