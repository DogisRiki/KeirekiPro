import { screen, waitFor } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    publicFetch: vi.fn(),
}));

import { RequestPasskeyEnrollmentContainer, RequestPasswordResetContainer } from "@/features/auth";
import { ApiError, publicFetch } from "@/lib/apiClient";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";

const guideTitle = "メールをご確認ください";

const findEmailField = () => screen.findByRole("textbox", { name: /メールアドレス/ });

describe.each([
    { name: "パスキーの再登録", Container: RequestPasskeyEnrollmentContainer },
    { name: "パスワードリセット", Container: RequestPasswordResetContainer },
])("$name: メールを申し込む画面", ({ name, Container }) => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(publicFetch).mockReset();
    });

    const renderAndSend = async (email: string) => {
        const { user, container } = renderWithProviders(<Container />);
        await user.type(await findEmailField(), email);
        await user.click(screen.getByRole("button", { name: "送信" }));
        return { user, container };
    };

    it("送信が済むと、入力欄と送信ボタンを消し、送信先と決まった文だけの案内に切り替えること", async () => {
        vi.mocked(publicFetch).mockResolvedValueOnce(createApiResponse(undefined, 204));

        const { container } = await renderAndSend("user@example.com");

        expect(await screen.findByRole("heading", { name: guideTitle })).toBeInTheDocument();
        expect(screen.queryByRole("textbox")).not.toBeInTheDocument();
        expect(screen.queryByRole("button", { name: "送信" })).not.toBeInTheDocument();
        expect(container).toHaveTextContent(
            new RegExp(
                [
                    "^ログインへ戻る",
                    guideTitle,
                    "ご登録がある場合、次の宛先にメールが届きます。",
                    "メールの案内に沿って進めてください。",
                    "user@example\\.com",
                    "届かない場合は、迷惑メールフォルダをご確認ください。",
                    "再送信する場合は、1分以上たってからお試しください。",
                    "メールアドレスの入力に戻る$",
                ].join(""),
            ),
        );
    });

    it("送信の途中で入力を変えても、実際に送ったメールアドレスを送信先に出すこと", async () => {
        let finishSending = () => {};
        vi.mocked(publicFetch).mockReturnValueOnce(
            new Promise((resolve) => {
                finishSending = () => resolve(createApiResponse(undefined, 204));
            }),
        );

        const { user } = await renderAndSend("user@example.com");
        await user.type(await findEmailField(), ".changed");
        finishSending();

        expect(await screen.findByText("user@example.com")).toBeInTheDocument();
        expect(readRequest(publicFetch)).toMatchObject({ body: { email: "user@example.com" } });
    });

    it("送信に失敗したときは、入力欄とメールアドレスを残し、案内に切り替えないこと", async () => {
        vi.mocked(publicFetch).mockRejectedValueOnce(new ApiError(500, undefined, new Headers()));

        await renderAndSend("user@example.com");

        await waitFor(() => expect(screen.getByRole("button", { name: "送信" })).toBeEnabled());
        expect(publicFetch).toHaveBeenCalledOnce();
        expect(await findEmailField()).toHaveValue("user@example.com");
        expect(screen.getByRole("heading", { name })).toBeInTheDocument();
        expect(screen.queryByRole("heading", { name: guideTitle })).not.toBeInTheDocument();
    });

    it("案内から戻ると、空の入力欄から別のメールアドレスで送り直せること", async () => {
        vi.mocked(publicFetch).mockImplementation(() => Promise.resolve(createApiResponse(undefined, 204)));

        const { user } = await renderAndSend("first@example.com");
        await user.click(await screen.findByRole("button", { name: "メールアドレスの入力に戻る" }));

        const field = await findEmailField();
        expect(field).toHaveValue("");
        expect(screen.getByRole("heading", { name })).toBeInTheDocument();

        await user.type(field, "second@example.com");
        await user.click(screen.getByRole("button", { name: "送信" }));

        expect(await screen.findByText("second@example.com")).toBeInTheDocument();
        expect(screen.queryByText("first@example.com")).not.toBeInTheDocument();
        expect(publicFetch).toHaveBeenCalledTimes(2);
    });
});
