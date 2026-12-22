import ExpandLessIcon from "@mui/icons-material/ExpandLess";
import ExpandMoreIcon from "@mui/icons-material/ExpandMore";
import { Box } from "@mui/material";
import Grid from "@mui/material/Grid";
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
            <SearchForm
                searchWord={searchWord}
                setSearchWord={setSearchWord}
                sortType={sortType}
                setSortType={setSortType}
            />
            {isLoading ? (
                <Loading active variant="content" sx={{ minHeight: "calc(100vh - 300px)" }} />
            ) : !isSuccess ? null : filteredResumeData.length > 0 ? (
                <Grid container spacing={3} sx={{ my: 4 }}>
                    {filteredResumeData.slice(0, currentDisplayCount).map((resume) => (
                        <Grid size={{ xs: 12, sm: 6, md: 4 }} key={resume.id}>
                            <ResumeCard
                                key={resume.id}
                                resumeId={resume.id}
                                resumeName={resume.resumeName}
                                createdAt={resume.createdAt}
                                updatedAt={resume.updatedAt}
                                onClick={() => handleCardClick(resume.id)}
                            />
                        </Grid>
                    ))}
                </Grid>
            ) : (
                <Box
                    sx={{
                        display: "flex",
                        justifyContent: "center",
                        alignItems: "center",
                        height: "calc(100vh - 300px)",
                        overflow: "hidden",
                    }}
                >
                    <NoData variant="h6" message={"表示するデータがありません。"} />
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
