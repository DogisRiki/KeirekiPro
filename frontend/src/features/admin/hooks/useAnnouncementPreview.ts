import { keepPreviousData, useQuery } from "@tanstack/react-query";

import { previewAnnouncement } from "@/lib/api/generated";
import type { AnnouncementInput, AnnouncementPreviewResponse } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 取り直すあいだは前の答えを出す
 * @param input 送信の入力。null のあいだは取らない
 * @param recipientQuery 宛先の見本を絞る文字。空のときは絞らない
 */
export const useAnnouncementPreview = (input: AnnouncementInput | null, recipientQuery: string) => {
    const query = recipientQuery.trim();
    return useQuery<AnnouncementPreviewResponse>({
        queryKey: ["previewAnnouncement", "confirm", input, query],
        queryFn: async () =>
            (
                await previewAnnouncement({
                    ...(input as AnnouncementInput),
                    ...(query === "" ? {} : { recipientQuery: query }),
                })
            ).data,
        enabled: input !== null,
        placeholderData: keepPreviousData,
    });
};
