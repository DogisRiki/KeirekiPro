import { toCopiedResumeName } from "@/features/resume";

describe("toCopiedResumeName", () => {
    it.each([
        { name: "上限に収まる名前", resumeName: "あ".repeat(45), expected: `${"あ".repeat(45)}（コピー）` },
        { name: "上限を超える名前", resumeName: "あ".repeat(46), expected: `${"あ".repeat(45)}（コピー）` },
        {
            name: "境目に絵文字がある名前",
            resumeName: `${"あ".repeat(44)}😀`,
            expected: `${"あ".repeat(44)}（コピー）`,
        },
    ])("$name は、50文字以内にする", ({ resumeName, expected }) => {
        expect(toCopiedResumeName(resumeName)).toBe(expected);
    });
});
