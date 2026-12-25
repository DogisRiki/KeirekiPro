import { matchPath } from "react-router";

import { paths } from "@/config/paths";

export interface Place {
    label: string;
    path: string;
}

const resumeList: Place = { label: "職務経歴書一覧", path: paths.resume.list };
const adminTop: Place = { label: "管理トップ", path: paths.admin.root };
const notices: Place = { label: "お知らせ", path: paths.notices.list };
const userSettings: Place = { label: "ユーザー設定", path: paths.user };
const announcements: Place = { label: "メール・お知らせ配信履歴", path: paths.admin.announcements };
const announcementNew: Place = { label: "新規配信", path: paths.admin.announcementNew };
const resumeEdit: Place = { label: "職務経歴書", path: paths.resume.edit };
const templates: Place = { label: "メール・お知らせテンプレート", path: paths.admin.templates };
const admins: Place = { label: "管理者一覧", path: paths.admin.admins };

/**
 * 画面ごとの、上の画面からいまの画面までの並び。最後の1つがいまの画面。
 * 先に当たったものを使うので、`:id` を含むパスは、同じ形の決まったパス(`/new` など)のあとに置く
 */
const trails: Place[][] = [
    [resumeList, { label: "新規作成", path: paths.resume.new }],
    [resumeList, resumeEdit],
    [resumeList, { label: "バックアップ", path: paths.backup }],
    [resumeList, { label: "お問い合わせ", path: paths.contact }],
    [resumeList, notices],
    [resumeList, notices, { label: "詳細", path: paths.notices.detail }],
    [resumeList, userSettings],
    [resumeList, userSettings, { label: "パスワード変更", path: paths.password.change }],
    [resumeList, userSettings, { label: "メールアドレスの設定", path: paths.email.set }],
    [adminTop, announcements],
    [adminTop, announcementNew],
    [adminTop, announcementNew, { label: "配信内容の確認", path: paths.admin.announcementConfirm }],
    [adminTop, announcements, { label: "配信詳細", path: paths.admin.announcementDetail }],
    [adminTop, templates],
    [adminTop, templates, { label: "新規作成", path: paths.admin.templateNew }],
    [adminTop, templates, { label: "編集", path: paths.admin.templateEdit }],
    [adminTop, admins],
    [adminTop, admins, { label: "管理者を追加", path: paths.admin.adminNew }],
    [adminTop, { label: "権限変更履歴", path: paths.admin.roleChanges }],
];

/**
 * 開いている画面の、上の画面からの並びを返す
 * @param pageName 開いている職務経歴書の名前。まだ分からないときは null
 * @returns 行き先の画面(職務経歴書一覧と管理トップ)のように、並びを出さない画面では null
 */
export const getLocationTrail = (pathname: string, isAdmin: boolean, pageName: string | null): Place[] | null => {
    // 管理者でない人には、管理の画面の代わりに見つからない画面が出る
    if (!isAdmin && matchPath({ path: paths.admin.root, end: false }, pathname)) {
        return [resumeList, { label: "ページが見つかりません", path: pathname }];
    }
    // 職務経歴書一覧のパスは、職務経歴書の編集画面の `/resume/:id` にも当たる
    if (matchPath(resumeList.path, pathname)) {
        return null;
    }
    const trail = trails.find((places) => matchPath(places[places.length - 1].path, pathname));
    // 名前の欄を空にして入力している途中は、決まった名前を出す
    if (trail?.includes(resumeEdit) && pageName) {
        return [resumeList, { ...resumeEdit, label: pageName }];
    }
    return trail ?? null;
};
