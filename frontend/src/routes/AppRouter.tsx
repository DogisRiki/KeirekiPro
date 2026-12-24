import { lazy, Suspense } from "react";
import type { RouteObject } from "react-router";
import { createBrowserRouter } from "react-router";
import { RouterProvider } from "react-router/dom";

import { ErrorFallback, NotFound, ServerError } from "@/components/errors";
import { ProtectedLayout, PublicLayout } from "@/components/layouts";
import { Loading } from "@/components/ui";
import { paths } from "@/config/paths";
import { AdminGuard } from "@/routes/AdminGuard";
import { ProtectedLoader, PublicLoader } from "@/routes/AppLoader";

const AdminList = lazy(() => import("@/pages/AdminList").then((module) => ({ default: module.AdminList })));
const AdminNew = lazy(() => import("@/pages/AdminNew").then((module) => ({ default: module.AdminNew })));
const AdminRoleChangeList = lazy(() =>
    import("@/pages/AdminRoleChangeList").then((module) => ({ default: module.AdminRoleChangeList })),
);
const AdminAnnouncementConfirm = lazy(() =>
    import("@/pages/AdminAnnouncementConfirm").then((module) => ({ default: module.AdminAnnouncementConfirm })),
);
const AdminAnnouncementDetail = lazy(() =>
    import("@/pages/AdminAnnouncementDetail").then((module) => ({ default: module.AdminAnnouncementDetail })),
);
const AdminTemplateList = lazy(() =>
    import("@/pages/AdminTemplateList").then((module) => ({ default: module.AdminTemplateList })),
);
const AdminTemplateEdit = lazy(() =>
    import("@/pages/AdminTemplateEdit").then((module) => ({ default: module.AdminTemplateEdit })),
);
const AdminHome = lazy(() => import("@/pages/AdminHome").then((module) => ({ default: module.AdminHome })));
const AdminAnnouncementList = lazy(() =>
    import("@/pages/AdminAnnouncementList").then((module) => ({ default: module.AdminAnnouncementList })),
);
const AdminAnnouncementNew = lazy(() =>
    import("@/pages/AdminAnnouncementNew").then((module) => ({ default: module.AdminAnnouncementNew })),
);
const Backup = lazy(() => import("@/pages/Backup").then((module) => ({ default: module.Backup })));
const ChangePassword = lazy(() =>
    import("@/pages/ChangePassword").then((module) => ({ default: module.ChangePassword })),
);
const Contact = lazy(() => import("@/pages/Contact").then((module) => ({ default: module.Contact })));
const LandingPage = lazy(() => import("@/pages/LandingPage").then((module) => ({ default: module.LandingPage })));
const Login = lazy(() => import("@/pages/Login").then((module) => ({ default: module.Login })));
const Maintenance = lazy(() => import("@/pages/Maintenance").then((module) => ({ default: module.Maintenance })));
const NoticeDetail = lazy(() => import("@/pages/NoticeDetail").then((module) => ({ default: module.NoticeDetail })));
const NoticeList = lazy(() => import("@/pages/NoticeList").then((module) => ({ default: module.NoticeList })));
const PasskeyInvite = lazy(() => import("@/pages/PasskeyInvite").then((module) => ({ default: module.PasskeyInvite })));
const PasskeyRegister = lazy(() =>
    import("@/pages/PasskeyRegister").then((module) => ({ default: module.PasskeyRegister })),
);
const PasskeyReset = lazy(() => import("@/pages/PasskeyReset").then((module) => ({ default: module.PasskeyReset })));
const Privacy = lazy(() => import("@/pages/Privacy").then((module) => ({ default: module.Privacy })));
const Register = lazy(() => import("@/pages/Register").then((module) => ({ default: module.Register })));
const RequestPasskeyReset = lazy(() =>
    import("@/pages/RequestPasskeyReset").then((module) => ({ default: module.RequestPasskeyReset })),
);
const RequestPasswordReset = lazy(() =>
    import("@/pages/RequestPasswordReset").then((module) => ({ default: module.RequestPasswordReset })),
);
const ResetPassword = lazy(() => import("@/pages/ResetPassword").then((module) => ({ default: module.ResetPassword })));
const Resume = lazy(() => import("@/pages/Resume").then((module) => ({ default: module.Resume })));
const ResumeList = lazy(() => import("@/pages/ResumeList").then((module) => ({ default: module.ResumeList })));
const ResumeNew = lazy(() => import("@/pages/ResumeNew").then((module) => ({ default: module.ResumeNew })));
const SetEmail = lazy(() => import("@/pages/SetEmail").then((module) => ({ default: module.SetEmail })));
const SettingUser = lazy(() => import("@/pages/SettingUser").then((module) => ({ default: module.SettingUser })));
const Terms = lazy(() => import("@/pages/Terms").then((module) => ({ default: module.Terms })));
const TwoFactor = lazy(() => import("@/pages/TwoFactor").then((module) => ({ default: module.TwoFactor })));
const VerifyEmail = lazy(() => import("@/pages/VerifyEmail").then((module) => ({ default: module.VerifyEmail })));

const routeFallback = <Loading active variant="content" />;

export const routes: RouteObject[] = [
    {
        path: paths.top,
        element: <LandingPage />,
        loader: PublicLoader,
        errorElement: <ErrorFallback />,
    },
    {
        element: <PublicLayout />,
        loader: PublicLoader,
        errorElement: <ErrorFallback />,
        children: [
            { path: paths.login, element: <Login /> },
            { path: paths.twoFactor, element: <TwoFactor /> },
            { path: paths.register, element: <Register /> },
            { path: paths.password.resetRequest, element: <RequestPasswordReset /> },
            { path: paths.password.reset, element: <ResetPassword /> },
            { path: paths.passkey.resetRequest, element: <RequestPasskeyReset /> },
            { path: paths.passkey.reset, element: <PasskeyReset /> },
            { path: paths.passkey.register, element: <PasskeyRegister /> },
        ],
    },
    {
        // ログインの続きの画面なので、メニューの無いログイン前の見た目で出す
        element: <PublicLayout />,
        loader: ProtectedLoader,
        errorElement: <ErrorFallback />,
        children: [{ path: paths.passkey.invite, element: <PasskeyInvite /> }],
    },
    {
        element: <ProtectedLayout />,
        loader: ProtectedLoader,
        errorElement: <ErrorFallback />,
        children: [
            { path: paths.resume.list, element: <ResumeList /> },
            { path: paths.resume.new, element: <ResumeNew /> },
            { path: paths.resume.edit, element: <Resume /> },
            { path: paths.backup, element: <Backup /> },
            { path: paths.user, element: <SettingUser /> },
            { path: paths.password.change, element: <ChangePassword /> },
            { path: paths.email.set, element: <SetEmail /> },
            { path: paths.contact, element: <Contact /> },
            { path: paths.notices.list, element: <NoticeList /> },
            { path: paths.notices.detail, element: <NoticeDetail /> },
            {
                path: paths.admin.root,
                element: <AdminGuard />,
                children: [
                    { index: true, element: <AdminHome /> },
                    { path: paths.admin.announcements, element: <AdminAnnouncementList /> },
                    { path: paths.admin.announcementDetail, element: <AdminAnnouncementDetail /> },
                    { path: paths.admin.announcementNew, element: <AdminAnnouncementNew /> },
                    { path: paths.admin.announcementConfirm, element: <AdminAnnouncementConfirm /> },
                    { path: paths.admin.templates, element: <AdminTemplateList /> },
                    { path: paths.admin.templateNew, element: <AdminTemplateEdit /> },
                    { path: paths.admin.templateEdit, element: <AdminTemplateEdit /> },
                    { path: paths.admin.admins, element: <AdminList /> },
                    { path: paths.admin.adminNew, element: <AdminNew /> },
                    { path: paths.admin.roleChanges, element: <AdminRoleChangeList /> },
                ],
            },
        ],
    },

    { path: paths.terms, element: <Terms />, errorElement: <ErrorFallback /> },
    { path: paths.privacy, element: <Privacy />, errorElement: <ErrorFallback /> },
    { path: paths.email.verify, element: <VerifyEmail />, errorElement: <ErrorFallback /> },
    { path: paths.serverError, element: <ServerError />, errorElement: <ErrorFallback /> },
    { path: paths.maintenance, element: <Maintenance />, errorElement: <ErrorFallback /> },
    { path: "*", element: <NotFound />, errorElement: <ErrorFallback /> },
];

const router = createBrowserRouter(routes);

export const AppRouter = () => {
    return (
        <Suspense fallback={routeFallback}>
            <RouterProvider router={router} />
        </Suspense>
    );
};
