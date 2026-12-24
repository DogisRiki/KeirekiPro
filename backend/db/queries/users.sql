-- 退会の12の問い合わせは、ほかの表の行を参照する表の行から先に消し、users の行を最後に消す順に並べる。
-- 呼ぶ側は、1つのトランザクションの中で、このファイルに並べた順に呼ぶ。
-- 利用者の連携とロールを消す問い合わせは auth.sql にもあるが、退会の順をこのファイルだけで読めるように、ここにも置く。
-- users か resumes の行を参照する表が足されたら、その表の行を消す問い合わせを、参照される表の行を消す問い合わせより前に足す。
-- ただし、users を ON DELETE SET NULL で参照し、退会のあとも行を残す表には、行を消す問い合わせを足さない。
-- 管理者の送信の表(announcement_templates、announcements、announcement_selected_users、announcement_recipients、
-- notice_reads)と、管理者権限の変更履歴の表 admin_role_changes がこれに当たる。users の行を消すと、これらの表の利用者の欄が
-- NULL になり、記録の行が残る。

-- name: DeleteAccountProjectTechStacks :exec
DELETE FROM project_tech_stacks
WHERE project_id IN (
    SELECT p.id
    FROM projects p
        INNER JOIN resumes r ON r.id = p.resume_id
    WHERE r.user_id = $1
);

-- name: DeleteAccountProjects :exec
DELETE FROM projects
WHERE resume_id IN (SELECT id FROM resumes WHERE user_id = $1);

-- name: DeleteAccountCareers :exec
DELETE FROM careers
WHERE resume_id IN (SELECT id FROM resumes WHERE user_id = $1);

-- name: DeleteAccountCertifications :exec
DELETE FROM certifications
WHERE resume_id IN (SELECT id FROM resumes WHERE user_id = $1);

-- name: DeleteAccountPortfolios :exec
DELETE FROM portfolios
WHERE resume_id IN (SELECT id FROM resumes WHERE user_id = $1);

-- name: DeleteAccountSnsPlatforms :exec
DELETE FROM sns_platforms
WHERE resume_id IN (SELECT id FROM resumes WHERE user_id = $1);

-- name: DeleteAccountSelfPromotions :exec
DELETE FROM self_promotions
WHERE resume_id IN (SELECT id FROM resumes WHERE user_id = $1);

-- name: DeleteAccountResumes :exec
DELETE FROM resumes WHERE user_id = $1;

-- name: DeleteAccountAuthProviders :exec
DELETE FROM user_auth_providers WHERE user_id = $1;

-- name: DeleteAccountRoles :exec
DELETE FROM user_roles WHERE user_id = $1;

-- name: DeleteAccountPasskeys :exec
DELETE FROM user_passkeys WHERE user_id = $1;

-- name: DeleteAccountUser :exec
DELETE FROM users WHERE id = $1;
