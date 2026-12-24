import SearchIcon from "@mui/icons-material/Search";
import SortIcon from "@mui/icons-material/Sort";
import { Box, InputAdornment, Menu, MenuItem } from "@mui/material";
import { useState, type ChangeEvent, type Dispatch, type MouseEvent, type SetStateAction } from "react";

import { Button, TextField } from "@/components/ui";

interface SearchFormProps {
    searchWord: string;
    setSearchWord: Dispatch<SetStateAction<string>>;
    sortType: "name" | "date";
    setSortType: Dispatch<SetStateAction<"name" | "date">>;
}

export const SearchForm = ({ searchWord, setSearchWord, sortType, setSortType }: SearchFormProps) => {
    const [sortAnchorEl, setSortAnchorEl] = useState<HTMLElement | null>(null);

    const handleSortClick = (event: MouseEvent<HTMLElement>) => setSortAnchorEl(event.currentTarget);

    /**
     * 選択せずに閉じたときは並び順を変えない
     */
    const handleSortClose = () => setSortAnchorEl(null);

    const handleSortSelect = (type: "name" | "date") => {
        setSortAnchorEl(null);
        setSortType(type);
    };

    const handleChange = (event: ChangeEvent<HTMLInputElement>) => setSearchWord(event.target.value);

    return (
        <Box
            sx={{
                display: "flex",
                justifyContent: "space-between",
                gap: { xs: 0.5, sm: 1.5 },
            }}
        >
            <TextField
                placeholder="職務経歴書名で検索..."
                size="small"
                sx={{
                    flex: "0 1 360px",
                    "& .MuiOutlinedInput-root": { bgcolor: "background.paper" },
                }}
                slotProps={{
                    input: {
                        startAdornment: (
                            <InputAdornment position="start">
                                <SearchIcon fontSize="small" />
                            </InputAdornment>
                        ),
                    },
                }}
                value={searchWord}
                onChange={handleChange}
            />
            <Button variant="text" startIcon={<SortIcon />} onClick={handleSortClick} sx={{ flexShrink: 0 }}>
                {sortType === "name" ? "名前順" : "作成日順"}
            </Button>
            <Menu anchorEl={sortAnchorEl} open={Boolean(sortAnchorEl)} onClose={handleSortClose}>
                <MenuItem onClick={() => handleSortSelect("name")}>名前順</MenuItem>
                <MenuItem onClick={() => handleSortSelect("date")}>作成日順</MenuItem>
            </Menu>
        </Box>
    );
};
