#!/usr/bin/env node
// 選んだ箇所を1つずつ書き換え、足したテストが失敗することを確かめる(mutation-tests.pl の check が、
// frontend のコンテナの中で動かす)
//
// 使い方: node check.mjs <作業のフォルダ>   (frontend/ で動かす)
//   読むファイル: picked.json(select.mjs が書く)、plan.json(mutation-tests.pl が形を確かめたもの)
//   書くファイル: result.json {"ok":<真偽>,"rows":[{"id","mutant","ok","detail"}]}
//
// 作業フォルダのコードは書き換えない。frontend/ のファイルを一時のフォルダに写し、写しの中で書き換える。
// 「失敗した」とみなすのは、書き換える前の写しで通り、書き換えた写しで失敗したテストだけである。
// テストのファイルを読み込めずに落ちたときは、テストが書き換えに気づいたことにならないので、不合格にする。
import { spawn } from 'node:child_process';
import { cpSync, existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const NOT_COPIED = new Set(['node_modules', 'dist', 'coverage', 'reports', 'test-results', 'playwright-report', '.stryker-tmp']);
// 1回のテストの時間の上限。書き換えで処理が終わらなくなることがある。環境変数は、テストだけが使う
const TIMEOUT_MS = Number(process.env.KP_MUTATION_TEST_TIMEOUT_MS ?? 120_000);

const dir = process.argv[2];
if (!dir) {
    console.error('使い方: node check.mjs <作業のフォルダ>');
    process.exit(64);
}
const readJson = (path) => JSON.parse(readFileSync(path, 'utf8'));
const { spots } = readJson(join(dir, 'picked.json'));
const tests = readJson(join(dir, 'plan.json')).rows.filter((r) => r.kind === 'test');
const mutantOf = (row) => spots.find((s) => s.id === row.id).mutants.find((m) => m.n === row.mutant);
const fileOf = (row) => spots.find((s) => s.id === row.id).file;

const root = mkdtempSync(join(tmpdir(), 'mutation-check-'));
process.on('exit', () => rmSync(root, { recursive: true, force: true }));

function makeCopy(name) {
    const copy = join(root, name);
    for (const entry of readdirSync('.')) {
        if (!NOT_COPIED.has(entry)) {
            cpSync(entry, join(copy, entry), { recursive: true });
        }
    }
    symlinkSync(resolve('node_modules'), join(copy, 'node_modules'));
    return copy;
}

// テストを1回流し、「<describe> > <it>」の名前ごとの結果を返す。{ tests: Map<名前, {status, message}>, timedOut }
function runTests(copy, args) {
    const report = join(copy, 'check-report.json');
    rmSync(report, { force: true });
    return new Promise((done) => {
        const child = spawn(
            join(copy, 'node_modules/.bin/vitest'),
            ['run', '--reporter=json', `--outputFile=${report}`, '--maxWorkers=1', ...args],
            { cwd: copy, stdio: 'ignore', detached: true },
        );
        let timedOut = false;
        const timer = setTimeout(() => {
            timedOut = true;
            process.kill(-child.pid, 'SIGKILL');
        }, TIMEOUT_MS);
        child.on('close', () => {
            clearTimeout(timer);
            const found = new Map();
            if (!timedOut && existsSync(report)) {
                for (const t of readJson(report).testResults.flatMap((f) => f.assertionResults)) {
                    found.set([...t.ancestorTitles, t.title].join(' > '), { status: t.status, message: t.failureMessages?.[0] ?? '' });
                }
            }
            done({ tests: found, timedOut });
        });
    });
}

const escape = (name) => name.replace(/[\\^$.*+?()[\]{}|]/g, '\\$&');
// -t は、describe と it の名前を「 > 」でつないだ文に当てる。名前の一部にも当たる。ほかのテストの結果と取り違えないよう、結果は row.name で引く
const only = (row) => [row.file, '-t', escape(row.name)];

// 書き換える前の結果は、同じテストを使う行で使い回す
const passing = new Map();
function statusBefore(copy, row) {
    const key = `${row.file}\n${row.name}`;
    if (!passing.has(key)) {
        passing.set(
            key,
            runTests(copy, only(row)).then((r) => r.tests.get(row.name)?.status),
        );
    }
    return passing.get(key);
}

async function checkRow(copy, row) {
    const status = await statusBefore(copy, row);
    if (status !== 'passed') {
        return { ok: false, detail: `書き換える前のコードで、このテストが通らない(${status ?? 'この名前のテストが無い'})` };
    }
    const target = join(copy, fileOf(row));
    // 書き換える位置は、測定のときの LF のファイルで数えてある
    const source = readFileSync(target, 'utf8').replaceAll('\r\n', '\n');
    const m = mutantOf(row);
    if (source.slice(m.from, m.to) !== m.original) {
        return { ok: false, detail: '選んだあとに、書き換えるコードが変わっている' };
    }
    writeFileSync(target, source.slice(0, m.from) + m.replacement + source.slice(m.to));
    try {
        const after = await runTests(copy, only(row));
        if (after.timedOut) {
            // PC が混んでいて遅いだけなら、書き換える前のコードでも終わらない
            writeFileSync(target, source);
            const again = await runTests(copy, only(row));
            if (again.tests.get(row.name)?.status !== 'passed') {
                return { ok: false, detail: '時間の上限までに終わらず、書き換える前のコードでも通らない。check をもう一度動かす' };
            }
            return { ok: true, detail: '書き換えると、テストが時間の上限までに終わらない' };
        }
        const result = after.tests.get(row.name);
        if (!result) {
            return { ok: false, detail: '書き換えると、テストのファイルを読み込めない' };
        }
        return result.status === 'failed'
            ? { ok: true, detail: result.message.split('\n')[0] }
            : { ok: false, detail: '書き換えても、テストが失敗しない' };
    } finally {
        writeFileSync(target, source);
    }
}

const rows = [];
const queue = [...tests];
async function worker(copy) {
    for (let row = queue.shift(); row; row = queue.shift()) {
        rows.push({ id: row.id, mutant: row.mutant, ...(await checkRow(copy, row)) });
    }
}
const workers = Math.min(Math.max(1, Math.floor(Number(process.env.VITEST_MAX_WORKERS ?? 4) / 2)), tests.length);
await Promise.all(Array.from({ length: workers }, (_, i) => worker(makeCopy(`copy-${i}`))));
writeFileSync(join(dir, 'result.json'), JSON.stringify({ ok: rows.every((r) => r.ok), rows }));
