import { render, screen } from "@testing-library/react";

import { LinkifiedText } from "@/components/ui";

describe("LinkifiedText", () => {
    it('http と https で始まる部分を rel="noopener noreferrer" のリンクにする', () => {
        const { container } = render(
            <LinkifiedText
                text={"詳しくは https://example.com/a?b=1 を見てください。\n旧版は http://old.example.com です。"}
            />,
        );

        const links = screen.getAllByRole("link");
        expect(links).toHaveLength(2);
        expect(links[0]).toHaveAttribute("href", "https://example.com/a?b=1");
        expect(links[0]).toHaveTextContent("https://example.com/a?b=1");
        expect(links[1]).toHaveAttribute("href", "http://old.example.com");
        for (const link of links) {
            expect(link).toHaveAttribute("target", "_blank");
            expect(link).toHaveAttribute("rel", "noopener noreferrer");
        }
        expect(container).toHaveTextContent(
            "詳しくは https://example.com/a?b=1 を見てください。 旧版は http://old.example.com です。",
            {
                normalizeWhitespace: true,
            },
        );
        expect(container).toHaveTextContent(/を見てください。\n旧版は/, { normalizeWhitespace: false });
        // 改行を改行のまま見せる
        expect(container.firstChild).toHaveStyle({ whiteSpace: "pre-wrap" });
    });

    it("URL は空白か改行の前で終わる", () => {
        render(<LinkifiedText text={"https://example.com/x\nhttps://example.com/y\tz https://example.com/w"} />);

        expect(screen.getAllByRole("link").map((link) => link.getAttribute("href"))).toEqual([
            "https://example.com/x",
            "https://example.com/y",
            "https://example.com/w",
        ]);
    });

    it("javascript: をリンクにしない", () => {
        const { container } = render(
            <LinkifiedText text={"javascript:alert(1) data:text/html,x ftp://example.com //example.com"} />,
        );

        expect(screen.queryByRole("link")).not.toBeInTheDocument();
        expect(container.querySelector("a")).toBeNull();
        expect(container).toHaveTextContent("javascript:alert(1) data:text/html,x ftp://example.com //example.com");
    });

    it("HTML を文字として出す", () => {
        const { container } = render(
            <LinkifiedText
                text={'<b>太字</b><img src="x" onerror="alert(1)"> https://example.com/"><script>x</script>'}
            />,
        );

        expect(container.querySelector("b")).toBeNull();
        expect(container.querySelector("img")).toBeNull();
        expect(container.querySelector("script")).toBeNull();
        expect(container).toHaveTextContent('<b>太字</b><img src="x" onerror="alert(1)">');
        expect(screen.getByRole("link")).toHaveAttribute("href", 'https://example.com/"><script>x</script>');
    });

    it("URL の無い文と空の文はそのまま出す", () => {
        const { container, rerender } = render(<LinkifiedText text="お知らせの本文です。" />);

        expect(container).toHaveTextContent("お知らせの本文です。");
        expect(screen.queryByRole("link")).not.toBeInTheDocument();

        rerender(<LinkifiedText text="" />);

        expect(container.firstChild).toBeEmptyDOMElement();
    });
});
