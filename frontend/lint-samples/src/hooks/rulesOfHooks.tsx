// フックを呼んでよい場所の決まりに反する見本: 条件の中でフックを呼ぶ。
import { useState } from "react";

export const RulesOfHooks = ({ enabled }: { enabled: boolean }) => {
    if (enabled) {
        const [count] = useState(0);
        return <p>{count}</p>;
    }
    return null;
};
