// フックの依存の配列の決まりに反する見本: 効果の中で使う値 label を依存の配列に書かない。
import { useEffect } from "react";

export const ExhaustiveDeps = ({ label }: { label: string }) => {
    useEffect(() => {
        document.title = label;
    }, []);
    return <p>{label}</p>;
};
