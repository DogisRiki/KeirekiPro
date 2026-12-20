/**
 * パス設定
 */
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
    },
    emailPassword: {
        set: "/email-password/set",
    },
    twoFactor: "/two-factor",
    resume: {
        list: "/resume/list",
        new: "/resume/new",
        edit: "/resume/:id",
    },
    backup: "/backup",
    user: "/user",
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
