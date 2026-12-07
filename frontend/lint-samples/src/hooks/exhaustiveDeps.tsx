// フックの依存の配列の決まりに反する見本: 効果の中で使う値 label を依存の配列に書かない。
import { useEffect, useState } from "react";

export const ExhaustiveDeps = ({ label }: { label: string }) => {
    const [text, setText] = useState("");
    useEffect(() => {
        setText(label);
    }, []);
    return <p>{text}</p>;
};
