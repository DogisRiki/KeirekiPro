export const paths = {
    top: "/",
    login: "/login",
    register: "/register",
    password: {
        resetRequest: "/password/reset",
        reset: "/password/reset/:token",
        change: "/password/change",
    },
    email: {
        verify: "/email/verify",
        set: "/email/set",
    },
    passkey: {
        resetRequest: "/passkey/reset",
        reset: "/passkey/reset/:token",
        invite: "/passkey/invite",
        register: "/passkey/register",
    },
    twoFactor: "/two-factor",
    resume: {
        list: "/resume/list",
        new: "/resume/new",
        edit: "/resume/:id",
    },
    backup: "/backup",
    user: "/user",
    /** ユーザー設定の種類を開く URL。backend が作る本人確認の戻り先とメールの末尾の URL も、同じ値を使う */
    userSettings: {
        login: "/user?tab=login",
        notice: "/user?tab=notice",
    },
    contact: "/contact",
    admin: {
        root: "/admin",
        announcements: "/admin/announcements",
        announcementNew: "/admin/announcements/new",
        announcementConfirm: "/admin/announcements/confirm",
        announcementDetail: "/admin/announcements/:id",
        templates: "/admin/templates",
        templateNew: "/admin/templates/new",
        templateEdit: "/admin/templates/:id",
    },
    notices: {
        list: "/notices",
        detail: "/notices/:id",
    },
    terms: "/terms",
    privacy: "/privacy",
    serverError: "/500",
    maintenance: "/maintenance",
};
