import { Box, Typography } from "@mui/material";

import { SettingButton } from "@/features/user";
import type { Passkey } from "@/types";
import { formatDateJa } from "@/utils";

export interface PasskeyListProps {
    passkeys: Passkey[];
    /** 「削除」を出すか。削除の前の本人確認にもパスキーを使うので、使えない端末では出さない */
    showRemove: boolean;
    removable: boolean;
    onRemove: (passkey: Passkey) => void;
    loading: boolean;
}

const columnsSx = {
    display: { md: "grid" },
    gridTemplateColumns: { md: "minmax(0,1fr) 116px 116px" },
    columnGap: 2,
    alignItems: "center",
    flex: 1,
    minWidth: 0,
};

// 広い画面では列の見出しが日付の意味を示すので、行ごとの言葉は見えなくし、読み上げにだけ残す
const dateLabelSx = {
    position: { md: "absolute" },
    width: { md: "1px" },
    height: { md: "1px" },
    overflow: { md: "hidden" },
    clipPath: { md: "inset(50%)" },
};

export const PasskeyList = ({ passkeys, showRemove, removable, onRemove, loading }: PasskeyListProps) => (
    <Box sx={{ pl: 4.5, pt: { xs: 0.5, md: 0 } }}>
        <Box
            aria-hidden
            sx={{
                display: { xs: "none", md: "flex" },
                gap: 2,
                color: "text.secondary",
                fontSize: 12,
                lineHeight: "26px",
            }}
        >
            <Box sx={columnsSx}>
                <span>名前</span>
                <span>登録日</span>
                <span>最終利用日</span>
            </Box>
            {showRemove && <Box sx={{ width: 64 }} />}
        </Box>
        <Box component="ul" aria-label="登録済みのパスキー" sx={{ listStyle: "none", m: 0, p: 0 }}>
            {passkeys.map((passkey) => (
                <Box
                    key={passkey.id}
                    component="li"
                    sx={{
                        display: "flex",
                        alignItems: "center",
                        gap: { xs: 1, md: 2 },
                        borderTop: 1,
                        borderColor: "divider",
                        minHeight: 38,
                        py: { xs: 1, md: "3px" },
                    }}
                >
                    <Box sx={columnsSx}>
                        <Typography variant="body2" sx={{ overflowWrap: "anywhere" }}>
                            {passkey.name}
                        </Typography>
                        {[
                            { label: "登録日", value: formatDateJa(passkey.createdAt) },
                            {
                                label: "最終利用日",
                                value: passkey.lastUsedAt ? formatDateJa(passkey.lastUsedAt) : "なし",
                            },
                        ].map(({ label, value }) => (
                            <Typography
                                key={label}
                                variant="body2"
                                color="text.secondary"
                                sx={{ fontSize: { xs: 13, md: 14 }, whiteSpace: "nowrap" }}
                            >
                                <Box component="span" sx={dateLabelSx}>
                                    {`${label} `}
                                </Box>
                                {value}
                            </Typography>
                        ))}
                    </Box>
                    {showRemove && (
                        <SettingButton
                            aria-label={`${passkey.name}を削除する`}
                            disabled={!removable || loading}
                            onClick={() => onRemove(passkey)}
                        >
                            削除
                        </SettingButton>
                    )}
                </Box>
            ))}
        </Box>
    </Box>
);
