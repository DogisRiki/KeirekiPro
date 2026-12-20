import { useQuery } from "@tanstack/react-query";

import { renderAnnouncementPreview } from "@/lib/api/generated";
import type { AnnouncementInput, AnnouncementRenderResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 確認する画面で、選んだ宛先1人に届くメールとお知らせを、差し込んだあとの形で取るフック
 * @param input 送信の入力。null のあいだは取らない
 * @param userId 宛先の利用者の ID。null のあいだは取らない
 */
export const useRenderAnnouncementPreview = (input: AnnouncementInput | null, userId: string | null) =>
    useQuery<AnnouncementRenderResponse>({
        queryKey: ["renderAnnouncementPreview", input, userId],
        queryFn: async () =>
            (await renderAnnouncementPreview({ ...(input as AnnouncementInput), userId: userId as string })).data,
        enabled: input !== null && userId !== null,
    });
