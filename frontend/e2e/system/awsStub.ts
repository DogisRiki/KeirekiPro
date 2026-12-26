import { createServer } from "node:http";

/**
 * 総合テストの間、AWS の代わりに応答するサーバー
 *
 * backend が起動と新規登録で使う、Secrets Manager の GetSecretValue と SES の SendEmail にだけ応答する。
 * ほかの操作は 501 を返す。総合テストの対象の操作を増やして別の操作が必要になったら、ここに追加する。
 * テストは GET /mails で、backend が送信したメールを読む。
 *
 * 使い方: node e2e/system/awsStub.ts <ポート>
 */

export type SentMail = { to: string; subject: string; text: string };

const port = Number(process.argv[2]);
const mails: SentMail[] = [];

/** backend は値が空だと起動しない。Google と GitHub には接続しないので、実在しない値を入れる */
const oidcClients = {
    google_client_id: "system-test",
    google_client_secret: "system-test",
    github_client_id: "system-test",
    github_client_secret: "system-test",
};

const server = createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk as Buffer);
    const body = Buffer.concat(chunks).toString("utf8");

    if (request.method === "GET" && request.url === "/mails") {
        response.setHeader("content-type", "application/json");
        response.end(JSON.stringify(mails));
        return;
    }

    if (request.headers["x-amz-target"] === "secretsmanager.GetSecretValue") {
        const { SecretId } = JSON.parse(body) as { SecretId: string };
        if (SecretId === "keirekipro/oidc") {
            response.setHeader("content-type", "application/x-amz-json-1.1");
            response.end(JSON.stringify({ Name: SecretId, SecretString: JSON.stringify(oidcClients) }));
            return;
        }
    }

    const form = new URLSearchParams(body);
    if (form.get("Action") === "SendEmail") {
        mails.push({
            to: form.get("Destination.ToAddresses.member.1") ?? "",
            subject: form.get("Message.Subject.Data") ?? "",
            text: form.get("Message.Body.Text.Data") ?? "",
        });
        response.setHeader("content-type", "text/xml");
        response.end(
            `<SendEmailResponse xmlns="http://ses.amazonaws.com/doc/2010-12-01/"><SendEmailResult><MessageId>${mails.length}</MessageId></SendEmailResult></SendEmailResponse>`,
        );
        return;
    }

    console.error(
        `awsStub: 応答を用意していない操作です: ${request.method} ${request.url} ${request.headers["x-amz-target"] ?? form.get("Action") ?? ""}`,
    );
    response.statusCode = 501;
    response.end();
});

server.listen(port, "127.0.0.1");
