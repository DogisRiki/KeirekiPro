import { Paper, Table, TableBody, TableCell, TableRow, Typography } from "@mui/material";
import { Fragment, type ReactNode, type Ref } from "react";

/** 送信の画面の枠 */
export const AnnouncementSection = ({
    title,
    children,
    ref,
}: {
    title?: string;
    children: ReactNode;
    ref?: Ref<HTMLDivElement>;
}) => (
    <Paper ref={ref} elevation={1} sx={{ p: 3, mb: 3 }}>
        {title !== undefined && (
            <Typography variant="h6" component="h2" sx={{ mb: 2 }}>
                {title}
            </Typography>
        )}
        {children}
    </Paper>
);

const nameCellSx = { width: 160, color: "text.secondary", border: 0 } as const;
const valueCellSx = { whiteSpace: "pre-wrap", wordBreak: "break-word" } as const;

/**
 * 項目の名前と中身を並べた表。columns が 2 のときは、前から2項目ずつ1行に並べ、余った1項目は1行を使って出す
 */
export const DetailTable = ({
    label,
    rows,
    columns = 1,
}: {
    label: string;
    rows: [string, ReactNode][];
    columns?: 1 | 2;
}) => {
    const lines: [string, ReactNode][][] = [];
    for (let index = 0; index < rows.length; index += columns) {
        lines.push(rows.slice(index, index + columns));
    }
    return (
        <Table size="small" aria-label={label}>
            <TableBody>
                {lines.map((line) => (
                    <TableRow key={line[0][0]}>
                        {line.map(([name, value]) => (
                            <Fragment key={name}>
                                <TableCell component="th" scope="row" sx={nameCellSx}>
                                    {name}
                                </TableCell>
                                <TableCell
                                    colSpan={line.length < columns ? (columns - line.length) * 2 + 1 : undefined}
                                    sx={valueCellSx}
                                >
                                    {value}
                                </TableCell>
                            </Fragment>
                        ))}
                    </TableRow>
                ))}
            </TableBody>
        </Table>
    );
};

/** 数を1つ出す箱 */
export const CountBox = ({ label, count, unit = "" }: { label: string; count: number; unit?: string }) => (
    <Paper variant="outlined" sx={{ flex: 1, minWidth: 120, p: 2, textAlign: "center" }}>
        <Typography variant="caption" color="text.secondary">
            {label}
        </Typography>
        <Typography variant="h6" component="p">
            {count.toLocaleString()}
            {unit}
        </Typography>
    </Paper>
);
