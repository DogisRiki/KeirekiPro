export const RESUME_NAME_MAX_LENGTH = 50;

const COPY_SUFFIX = "（コピー）";

export const toCopiedResumeName = (resumeName: string): string => {
    const maxLength = RESUME_NAME_MAX_LENGTH - COPY_SUFFIX.length;
    let base = "";
    // 入力欄の maxLength と同じ数え方で数え、絵文字などの2つで1文字になるものは途中で切らない
    for (const character of resumeName) {
        if (base.length + character.length > maxLength) break;
        base += character;
    }
    return base + COPY_SUFFIX;
};
