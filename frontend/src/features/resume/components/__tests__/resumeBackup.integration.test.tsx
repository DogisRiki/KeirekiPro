import { screen, waitFor, within } from "@testing-library/react";
import { vi } from "vitest";

import type * as ApiClient from "@/lib/apiClient";

// モックをセット(送る関数だけを差し替える)
vi.mock("@/lib/apiClient", async (importOriginal) => ({
    ...(await importOriginal<typeof ApiClient>()),
    protectedFetch: vi.fn(),
}));

vi.mock("@/lib/saveFile", () => ({
    saveFile: vi.fn(),
}));

import { BackupContainer, BackupSection } from "@/features/resume";
import { DEFAULT_ACCEPT, protectedFetch } from "@/lib/apiClient";
import { createApiResponse, readRequest, renderWithProviders, resetStoresAndMocks } from "@/test";

import { resumeSummaries } from "./resumeTestData";

describe("resume backup", () => {
    beforeEach(() => {
        resetStoresAndMocks([]);
        vi.mocked(protectedFetch).mockReset();
        vi.mocked(protectedFetch).mockResolvedValue({
            ...createApiResponse(new Blob(["{}"], { type: "application/json" })),
            headers: new Headers({ "Content-Disposition": 'attachment; filename="backup.json"' }),
        });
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
        expect(protectedFetch).not.toHaveBeenCalled();

        await user.click(backupButton);
        await user.click(within(screen.getByRole("dialog")).getByRole("button", { name: "はい" }));

        await waitFor(() => expect(protectedFetch).toHaveBeenCalledOnce());
        expect(readRequest(protectedFetch)).toEqual({
            url: "/api/resumes/resume-1/backup",
            method: "GET",
            body: undefined,
            accept: "application/json",
        });
        expect(vi.mocked(protectedFetch).mock.calls[0]?.[1]).toMatchObject({ responseType: "blob" });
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
