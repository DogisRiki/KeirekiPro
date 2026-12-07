import { screen, waitFor, within } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// バックアップのフックは、タスク5.7で作った関数に替えるまで axios で要求を送る
vi.mock("@/lib", () => ({
    protectedApiClient: {
        get: vi.fn(),
    },
}));

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

vi.mock("file-saver", () => ({
    saveAs: vi.fn(),
}));

import { BackupContainer, BackupSection } from "@/features/resume";
import { protectedApiClient } from "@/lib";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, createAxiosResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";

import { resumeSummaries } from "./resumeTestData";

describe("resume backup", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedApiClient.get).mockReset();
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedApiClient.get).mockResolvedValue(
            createAxiosResponse(new Blob(["{}"], { type: "application/json" }), {
                headers: { "content-disposition": 'attachment; filename="backup.json"' },
            }),
        );
    });

    it("BackupSectionは未選択では実行できずconfirm時だけバックアップAPIを呼ぶこと", async () => {
        const { user } = renderWithProviders(<BackupSection resumeList={resumeSummaries} />);

        const backupButton = screen.getByRole("button", { name: "バックアップ" });
        expect(backupButton).toBeDisabled();

        await user.click(screen.getByRole("combobox"));
        await user.click(screen.getByRole("option", { name: "Alpha Resume" }));
        expect(backupButton).toBeEnabled();

        await user.click(backupButton);
        await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "いいえ" }));
        await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
        expect(protectedApiClient.get).not.toHaveBeenCalled();

        await user.click(backupButton);
        await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "はい" }));

        await waitFor(() =>
            expect(protectedApiClient.get).toHaveBeenCalledWith(
                "/resumes/resume-1/backup",
                expect.objectContaining({ responseType: "blob" }),
            ),
        );
    });

    it("BackupContainerは一覧の初回取得中に空表示を出さないこと", () => {
        vi.mocked(protectedFetch).mockImplementationOnce(() => new Promise(() => {}));

        renderWithProviders(<BackupContainer />);

        expect(screen.getByRole("progressbar")).toBeVisible();
        expect(screen.queryByText("バックアップ可能な職務経歴書がありません。")).not.toBeInTheDocument();
    });

    it("BackupContainerは一覧取得後に対象がない場合だけ空表示を出すこと", async () => {
        vi.mocked(protectedFetch).mockResolvedValueOnce(createApiResponse({ resumes: [] }));

        renderWithProviders(<BackupContainer />);

        expect(await screen.findByText("バックアップ可能な職務経歴書がありません。")).toBeInTheDocument();
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes",
            method: "GET",
            body: undefined,
            accept: DEFAULT_ACCEPT,
        });
    });
});
