import AddIcon from "@mui/icons-material/Add";
import ExpandLessIcon from "@mui/icons-material/ExpandLess";
import ExpandMoreIcon from "@mui/icons-material/ExpandMore";
import { alpha, Box, ButtonBase, Typography } from "@mui/material";
import { useState } from "react";
import { useNavigate } from "react-router";

import { NoData } from "@/components/errors";
import { Button, Loading } from "@/components/ui";
import { paths } from "@/config/paths";
import { ResumeCard, SearchForm, useGetResumeList } from "@/features/resume";
import { useDebouncedValue } from "@/hooks";

export const ResumeListContainer = () => {
    const navigate = useNavigate();

    const [searchWord, setSearchWord] = useState<string>("");

    const debouncedSearchWord = useDebouncedValue(searchWord, 500);

    const [sortType, setSortType] = useState<"name" | "date">("date");

    const itemPerPage = 9 as const;

    const [currentDisplayCount, setCurrentDisplayCount] = useState<number>(itemPerPage);

    const { data, isLoading, isSuccess } = useGetResumeList();

    const resumeData = data?.resumes ?? [];

    const handleShowMore = () => {
        const nextCount = Math.min(currentDisplayCount + itemPerPage, filteredResumeData.length);
        setCurrentDisplayCount(nextCount);
    };

    const handleShowLess = () => {
        setCurrentDisplayCount(itemPerPage);
    };

    const handleCardClick = (resumeId: string) => {
        const editPath = paths.resume.edit.replace(":id", resumeId);
        navigate(editPath);
    };

    const handleCreateClick = () => {
        navigate(paths.resume.new);
    };

    /**
     * フィルタリング時、半角全角と大文字小文字を区別しない
     */
    const filteredResumeData = resumeData
        .filter((resume) => {
            const normalizedName = resume.resumeName.normalize("NFKC").toLowerCase();

            const normalizedSearchWord = debouncedSearchWord.normalize("NFKC").toLowerCase();

            return normalizedName.includes(normalizedSearchWord);
        })
        .sort((a, b) => {
            if (sortType === "name") {
                return a.resumeName.normalize("NFKC").localeCompare(b.resumeName.normalize("NFKC"));
            } else {
                return new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime();
            }
        });

    return (
        <>
            <Typography
                component="h1"
                sx={{ fontSize: { xs: 22, sm: 26 }, fontWeight: "bold", lineHeight: 1.4, mb: 2.5 }}
            >
                職務経歴書
            </Typography>
            <SearchForm
                searchWord={searchWord}
                setSearchWord={setSearchWord}
                sortType={sortType}
                setSortType={setSortType}
            />
            {isLoading ? (
                <Loading active variant="content" sx={{ minHeight: "calc(100vh - 340px)" }} />
            ) : !isSuccess ? null : filteredResumeData.length > 0 ? (
                <Box
                    sx={{
                        display: "grid",
                        gridTemplateColumns: {
                            xs: "repeat(2, minmax(0, 1fr))",
                            sm: "repeat(auto-fill, minmax(210px, 1fr))",
                        },
                        gap: { xs: 2, sm: "28px 24px" },
                        mt: 3,
                    }}
                >
                    <ButtonBase
                        onClick={handleCreateClick}
                        sx={(theme) => ({
                            aspectRatio: "210 / 290",
                            flexDirection: "column",
                            gap: 1,
                            border: `1.5px dashed ${alpha(theme.palette.primary.main, 0.5)}`,
                            color: "primary.main",
                            typography: "subtitle2",
                            "&:hover, &:focus-visible": { bgcolor: alpha(theme.palette.primary.main, 0.08) },
                        })}
                    >
                        <AddIcon sx={{ fontSize: 32 }} />
                        新規作成
                    </ButtonBase>
                    {filteredResumeData.slice(0, currentDisplayCount).map((resume) => (
                        <ResumeCard
                            key={resume.id}
                            resumeId={resume.id}
                            resumeName={resume.resumeName}
                            updatedAt={resume.updatedAt}
                            onClick={() => handleCardClick(resume.id)}
                        />
                    ))}
                </Box>
            ) : (
                <Box
                    sx={{
                        display: "flex",
                        flexDirection: "column",
                        justifyContent: "center",
                        alignItems: "center",
                        gap: 3,
                        minHeight: "calc(100vh - 340px)",
                    }}
                >
                    <NoData variant="h6" color="textSecondary" message={"表示するデータがありません。"} />
                    {resumeData.length === 0 && (
                        <Button startIcon={<AddIcon />} onClick={handleCreateClick}>
                            新規作成
                        </Button>
                    )}
                </Box>
            )}
            <Box sx={{ display: "flex", justifyContent: "center", gap: 2, my: 4 }}>
                {currentDisplayCount < filteredResumeData.length ? (
                    <Button variant="contained" endIcon={<ExpandMoreIcon />} onClick={handleShowMore}>
                        もっと見る
                    </Button>
                ) : filteredResumeData.length > itemPerPage ? (
                    <Button variant="contained" endIcon={<ExpandLessIcon />} onClick={handleShowLess}>
                        表示を減らす
                    </Button>
                ) : null}
            </Box>
        </>
    );
};
