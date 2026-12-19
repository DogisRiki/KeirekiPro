import { Box, Link as MuiLink } from "@mui/material";

/** `http://` か `https://` で始まり、空白か改行の前で終わる部分 */
const URL_PATTERN = /(https?:\/\/\S+)/;

type LinkifiedTextProps = {
    /** 出す文。HTML として解釈しない */
    text: string;
};

/**
 * 本文の URL をリンクにして出す部品
 * `http://` か `https://` で始まる部分を、新しいタブで開くリンクにし、ほかの部分は文字のまま出す。改行はそのまま出す
 */
export const LinkifiedText = ({ text }: LinkifiedTextProps) => {
    // 捕まえる組を付けて分けるので、奇数番目が URL になる
    const parts = text.split(URL_PATTERN);

    return (
        <Box component="span" sx={{ whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>
            {parts.map((part, index) =>
                index % 2 === 1 ? (
                    <MuiLink key={index} href={part} target="_blank" rel="noopener noreferrer">
                        {part}
                    </MuiLink>
                ) : (
                    part
                ),
            )}
        </Box>
    );
};
