import { screen, waitFor } from "@testing-library/react";
import { useState } from "react";
import { Route, Routes, useParams } from "react-router";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { paths } from "@/config/paths";
import { EmailVerificationContainer } from "@/features/auth";
import type { VerifyEmailResult } from "@/lib/api/generated/keirekiProAPI.schemas";
import { DEFAULT_ACCEPT, publicFetch } from "@/lib/apiClient";
import { useErrorMessageStore, useNotificationStore } from "@/stores";
import {
    createApiResponse,
    createCancelError,
    installPasskeyMock,
    passkeyCreationOptions,
    readRequest,
    registrationCredentialJson,
    removePasskeyMock,
    renderWithProviders,
    resetStoresAndMocks,
} from "@/test";

const TOKEN = "verification-token";

const mockVerifyResult = (
    result: VerifyEmailResult,
    tokens: { passwordResetToken?: string; passkeyRegistrationToken?: string } = {},
) => {
    vi.mocked(publicFetch).mockResolvedValueOnce(
        createApiResponse({ result, passwordResetToken: null, passkeyRegistrationToken: null, ...tokens }),
    );
};

const mockPasskeyOptions = () => {
    vi.mocked(publicFetch).mockResolvedValueOnce(
        createApiResponse({ result: "REGISTRATION_READY", publicKey: passkeyCreationOptions }),
    );
};

const EnrollmentDestination = () => <div>enrollment destination: {useParams().token}</div>;

const renderVerifyEmail = (route = `${paths.email.verify}#${TOKEN}`) =>
    renderWithProviders(
        <Routes>
            <Route path={paths.email.verify} element={<EmailVerificationContainer />} />
            <Route path={paths.login} element={<div>login destination</div>} />
            <Route path={paths.passkey.reset} element={<EnrollmentDestination />} />
        </Routes>,
        { route },
    );

const submitRegistration = async (user: ReturnType<typeof renderVerifyEmail>["user"]) => {
    const username = await screen.findByRole("textbox", { name: /ユーザー名/ });
    expect(username).toHaveValue("");
    expect(screen.queryByLabelText(/パスワード/)).not.toBeInTheDocument();
    await user.type(username, "new-user");
    await user.click(screen.getByRole("button", { name: "パスキーを登録" }));
};

const RemountingParent = () => {
    const [count, setCount] = useState(0);
    return (
        <>
            <button type="button" onClick={() => setCount((c) => c + 1)}>
                出し直す
            </button>
            <EmailVerificationContainer key={count} />
        </>
    );
};

describe("EmailVerificationContainer", () => {
    let passkey: ReturnType<typeof installPasskeyMock>;

    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
        passkey = installPasskeyMock();
    });

    afterEach(() => {
        window.history.replaceState(null, "", "/");
        removePasskeyMock();
    });

    it("VERIFIED では確認が済んだこととログインの画面へ進むボタンを出す", async () => {
        mockVerifyResult("VERIFIED");

        const { user } = renderVerifyEmail();

        expect(
            await screen.findByText("メールアドレスの確認が済み、手続きが完了しました。ログインしてください。"),
        ).toBeInTheDocument();
        expect(readRequest(publicFetch)).toEqual({
            url: "/api/auth/email-verification/verify",
            method: "POST",
            body: { token: TOKEN },
            accept: DEFAULT_ACCEPT,
        });

        await user.click(screen.getByRole("button", { name: "ログイン画面へ" }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
    });

    it("REGISTRATION_READY では空の入力欄を出し、ユーザー名とパスキーをリンクのトークンで送り、ログインの画面へ進むボタンを出す", async () => {
        mockVerifyResult("REGISTRATION_READY");
        mockPasskeyOptions();
        mockVerifyResult("VERIFIED");

        const { user } = renderVerifyEmail();
        await submitRegistration(user);

        expect(await screen.findByText("登録が完了しました。パスキーでログインしてください。")).toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "パスキーを登録" })).not.toBeInTheDocument();
        expect(readRequest(publicFetch, 2)).toEqual({
            url: "/api/auth/register/complete",
            method: "POST",
            body: {
                token: TOKEN,
                username: "new-user",
                credential: registrationCredentialJson,
            },
            accept: DEFAULT_ACCEPT,
        });

        await user.click(screen.getByRole("button", { name: "ログイン画面へ" }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
    });

    it("登録を送ったときにリンクが使えなくなっていたら、その結果の文とボタンを出す", async () => {
        mockVerifyResult("REGISTRATION_READY");
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse({ result: "EXPIRED", publicKey: null }));

        const { user } = renderVerifyEmail();
        await submitRegistration(user);

        expect(
            await screen.findByText("このリンクは使えなくなっています。確認のメールを送り直してください。"),
        ).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "確認のメールを送り直す" })).toBeInTheDocument();
    });

    it("登録の入力の誤りは、入力欄を残したまま、欄ごとに文を出す", async () => {
        mockVerifyResult("REGISTRATION_READY");
        vi.mocked(publicFetch).mockImplementationOnce(() => {
            useErrorMessageStore.setState({
                message: "入力内容に誤りがあります。",
                errors: {
                    username: ["ユーザー名の誤り"],
                },
            });
            return Promise.reject(new Error("failed"));
        });

        const { user } = renderVerifyEmail();
        await submitRegistration(user);

        expect(await screen.findByText(/ユーザー名の誤り/)).toBeInTheDocument();
        expect(screen.getByRole("textbox", { name: /ユーザー名/ })).toHaveValue("new-user");
        expect(screen.getByRole("button", { name: "パスキーを登録" })).toBeEnabled();
        expect(screen.queryByRole("button", { name: "Googleで登録" })).not.toBeInTheDocument();
    });

    it("パスキーの作成を取り消したら、入力欄を残したまま、Google と GitHub で登録するボタンも出す", async () => {
        passkey.create.mockRejectedValue(createCancelError());
        mockVerifyResult("REGISTRATION_READY");
        mockPasskeyOptions();

        const { user } = renderVerifyEmail();
        await submitRegistration(user);

        expect(await screen.findByRole("button", { name: "Googleで登録" })).toBeEnabled();
        expect(screen.getByRole("button", { name: "GitHubで登録" })).toBeEnabled();
        expect(screen.getByRole("textbox", { name: /ユーザー名/ })).toHaveValue("new-user");
        expect(screen.getByRole("button", { name: "パスキーを登録" })).toBeEnabled();
    });

    it("パスキーを使えない端末では、ユーザー名の欄を出さず、ほかの端末か Google と GitHub での登録を案内する", async () => {
        removePasskeyMock();
        mockVerifyResult("REGISTRATION_READY");

        renderVerifyEmail();

        expect(await screen.findByRole("alert")).toHaveTextContent(
            "お使いの端末またはブラウザは、パスキーに対応していません。対応している端末でこのリンクを開くか、GoogleまたはGitHubのアカウントで登録してください。",
        );
        expect(screen.getByRole("button", { name: "Googleで登録" })).toBeEnabled();
        expect(screen.queryByRole("textbox")).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "パスキーを登録" })).not.toBeInTheDocument();
    });

    it("PASSKEY_ENROLLMENT_READY では、受け取ったトークンでパスキーの再登録の画面へ移す", async () => {
        mockVerifyResult("PASSKEY_ENROLLMENT_READY", { passkeyRegistrationToken: "enrollment-token" });

        renderVerifyEmail();

        expect(await screen.findByText("enrollment destination: enrollment-token")).toBeInTheDocument();
    });

    it("PASSWORD_RESET_READY ではパスワードの再設定の入力欄を出し、再設定のトークンで送る", async () => {
        mockVerifyResult("PASSWORD_RESET_READY", { passwordResetToken: "reset-token" });
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse({ passkeyRegistrationToken: null }));

        const { user } = renderVerifyEmail();

        expect(
            await screen.findByText("メールアドレスの確認が済みました。続けて新しいパスワードを設定してください。"),
        ).toBeInTheDocument();
        await user.type(screen.getByPlaceholderText("新しいパスワード"), "new-pass123");
        await user.type(screen.getByPlaceholderText("新しいパスワード(確認)"), "new-pass123");
        await user.click(screen.getByRole("button", { name: "パスワードを変更" }));

        expect(await screen.findByText("login destination")).toBeInTheDocument();
        expect(readRequest(publicFetch, 1)).toEqual({
            url: "/api/auth/password/reset",
            method: "POST",
            body: {
                token: "reset-token",
                password: "new-pass123",
                confirmPassword: "new-pass123",
            },
            accept: DEFAULT_ACCEPT,
        });
    });

    it("ALREADY_VERIFIED では確認がすでに済んだことを出す", async () => {
        mockVerifyResult("ALREADY_VERIFIED");

        renderVerifyEmail();

        expect(
            await screen.findByText("メールアドレスの確認はすでに済んでいます。ログインしてください。"),
        ).toBeInTheDocument();
        expect(screen.getByRole("button", { name: "ログイン画面へ" })).toBeInTheDocument();
    });

    it("EXPIRED では送り直すボタンを出し、押すとトークンで送り直す", async () => {
        mockVerifyResult("EXPIRED");
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { user } = renderVerifyEmail();

        expect(
            await screen.findByText("このリンクは使えなくなっています。確認のメールを送り直してください。"),
        ).toBeInTheDocument();

        await user.click(screen.getByRole("button", { name: "確認のメールを送り直す" }));

        await waitFor(() =>
            expect(readRequest(publicFetch, 1)).toEqual({
                url: "/api/auth/email-verification/resend",
                method: "POST",
                body: {
                    token: TOKEN,
                },
                accept: DEFAULT_ACCEPT,
            }),
        );
        await waitFor(() =>
            expect(useNotificationStore.getState().message).toBe(
                "確認のメールを送り直しました。メールの中の確認のリンクを押してください。",
            ),
        );
    });

    it("REGISTRATION_GONE では登録し直す案内と登録の画面へのリンクを出す", async () => {
        mockVerifyResult("REGISTRATION_GONE");

        renderVerifyEmail();

        expect(
            await screen.findByText("このリンクは使えなくなっています。お手数ですが、もう一度登録してください。"),
        ).toBeInTheDocument();
        expect(screen.getByRole("link", { name: "登録の画面へ" })).toHaveAttribute("href", paths.register);
        expect(screen.queryByRole("button", { name: "確認のメールを送り直す" })).not.toBeInTheDocument();
    });

    it("EMAIL_TAKEN ではこのメールアドレスは使えないことを出す", async () => {
        mockVerifyResult("EMAIL_TAKEN");

        renderVerifyEmail();

        expect(
            await screen.findByText("このメールアドレスは、すでにほかのアカウントが使っているため、使えません。"),
        ).toBeInTheDocument();
    });

    it("INVALID ではリンクが正しくないことを出す", async () => {
        mockVerifyResult("INVALID");

        renderVerifyEmail();

        expect(await screen.findByText("このリンクは正しくありません。")).toBeInTheDocument();
    });

    it("確認の API が失敗したときは、リンクが正しくないことを出す", async () => {
        vi.mocked(publicFetch).mockRejectedValueOnce(new Error("failed"));

        renderVerifyEmail();

        expect(await screen.findByText("このリンクは正しくありません。")).toBeInTheDocument();
    });

    it("URL にトークンが無いときは、確認の API を呼ばずに、リンクが正しくないことを出す", () => {
        renderVerifyEmail(paths.email.verify);

        expect(screen.getByText("このリンクは正しくありません。")).toBeInTheDocument();
        expect(publicFetch).not.toHaveBeenCalled();
    });

    it("トークンを読んだあと、URL から # 以降を消す", async () => {
        window.history.replaceState(null, "", `${paths.email.verify}?from=mail#${TOKEN}`);
        mockVerifyResult("VERIFIED");

        renderVerifyEmail();

        await screen.findByText("メールアドレスの確認が済み、手続きが完了しました。ログインしてください。");
        expect(window.location.hash).toBe("");
        expect(window.location.pathname).toBe(paths.email.verify);
        expect(window.location.search).toBe("?from=mail");
    });

    it("出し直しても、確認の API を2回呼ばない", async () => {
        mockVerifyResult("VERIFIED");

        const { user } = renderWithProviders(<RemountingParent />, { route: `${paths.email.verify}#${TOKEN}` });

        await screen.findByText("メールアドレスの確認が済み、手続きが完了しました。ログインしてください。");
        await user.click(screen.getByRole("button", { name: "出し直す" }));

        expect(
            screen.getByText("メールアドレスの確認が済み、手続きが完了しました。ログインしてください。"),
        ).toBeInTheDocument();
        expect(publicFetch).toHaveBeenCalledTimes(1);
    });
});
