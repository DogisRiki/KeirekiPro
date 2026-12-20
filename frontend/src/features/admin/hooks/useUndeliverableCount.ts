import { useQuery } from "@tanstack/react-query";

import { previewAnnouncement } from "@/lib/api/generated";
import type { AnnouncementInput } from "@/lib/api/generated/keirekiProAPI.schemas";

/**
 * 「メールだけ」の送信で、送り先のうちメールを送れない人数を数えるフック
 * @param input 送る前の人数の要求。null のあいだは数えない
 * @returns メールを送れない人数。数えていないあいだと、数え終わる前は undefined
 */
export const useUndeliverableCount = (input: AnnouncementInput | null): number | undefined => {
    const { data } = useQuery({
        queryKey: ["previewAnnouncement", "undeliverable", input],
        queryFn: async () => (input === null ? 0 : (await previewAnnouncement(input)).data.mailUndeliverable),
        enabled: input !== null,
    });
    return input === null ? undefined : data;
};
