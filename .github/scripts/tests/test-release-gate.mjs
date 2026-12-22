// release.yaml のデプロイゲートの振る舞いを固定するテスト。
// ステップの属性(条件・無効化フラグ)を検査し、デプロイするコミットを選ぶスクリプトを抽出して
// GitHub APIをモックして実行する。APIに渡すクエリも検証する。
// 選んだコミットが backend と frontend の両方に渡ることと、デプロイと main の検査が
// 互いを取り消さない concurrency の設定も検査する(#1223)。
// terraform の適用もれを調べるステップが、デプロイの前に動き、無効化されていないことも検査する(#1295)。
// 実行方法: node .github/scripts/tests/test-release-gate.mjs

import { readFileSync } from 'node:fs';

const GUARD_STEP = 'Reject dispatch from non-main ref';
const RESOLVE_STEP = 'Resolve verified deploy commit';
const readWorkflow = (name) => readFileSync(`.github/workflows/${name}`, 'utf8').split(/\r?\n/);
const lines = readWorkflow('release.yaml');
const failures = [];

const check = (label, condition, detail) => {
    if (condition) {
        console.log(`  ok   ${label}`);
        return;
    }
    console.log(`  FAIL ${label}${detail ? ` -> ${detail}` : ''}`);
    failures.push(label);
};

// 見つけた行から、同じ深さの次の行の直前までを取り出す
const blockAt = (source, start) => {
    if (start === -1) return null;
    const indent = source[start].search(/\S/);
    const body = [source[start]];
    for (let i = start + 1; i < source.length; i += 1) {
        const line = source[i];
        if (line.trim() !== '' && line.search(/\S/) <= indent) break;
        body.push(line);
    }
    return body;
};
const stepBlock = (stepName, source = lines) => blockAt(source, source.findIndex((line) => line.includes(`- name: ${stepName}`)));
const keyBlock = (key, source = lines) => blockAt(source, source.findIndex((line) => line === key));
// コメントの行を除いた本文
const code = (block) => (block ?? []).filter((line) => !line.trim().startsWith('#')).join('\n');

// 1. main以外のrefを拒否するステップ
const guard = stepBlock(GUARD_STEP);
check('拒否ステップが存在する', guard !== null);
if (guard) {
    const block = guard.join('\n');
    check("拒否条件が github.ref != 'refs/heads/main'", block.includes("if: github.ref != 'refs/heads/main'"), guard[1]);
    check('拒否ステップが exit 1 で失敗する', block.includes('exit 1'));
    check('拒否ステップが continue-on-error で無効化されていない', !block.includes('continue-on-error'));
}

// 2. CI が成功したコミットを選ぶステップ
const resolve = stepBlock(RESOLVE_STEP);
check('コミットを選ぶステップが存在する', resolve !== null);
if (resolve) {
    const block = resolve.join('\n');
    check('コミットを選ぶステップが continue-on-error で無効化されていない', !block.includes('continue-on-error'));
    check('コミットを選ぶステップが if で無効化されていない', !/^\s+if:/m.test(block));
}

// 3. コミットを選ぶスクリプト(YAMLのブロックスカラーから本文を取り出す)
const extractScript = () => {
    if (!resolve) return null;
    const scriptIndex = resolve.findIndex((line) => line.trim() === 'script: |');
    if (scriptIndex === -1) return null;
    const indent = resolve[scriptIndex].search(/\S/) + 2;
    return resolve.slice(scriptIndex + 1).map((line) => line.slice(indent)).join('\n');
};

const script = extractScript();
check('コミットを選ぶスクリプトを抽出できる', script !== null && script.includes('ci.yaml'));

const OLD = 'a'.repeat(40);
const MID = 'b'.repeat(40);
const NEW = 'c'.repeat(40);
const OUTSIDE = 'd'.repeat(40); // main に無いコミット(PR のブランチのコミットなど)
const titles = { [OLD]: 'fix: 古い変更 (#1)', [MID]: 'feat: <b>中</b> & 変更 (#2)\n\n本文', [NEW]: 'feat: 新しい変更 (#3)', [OUTSIDE]: 'wip' };
const ciRun = (number, sha, over = {}) => ({
    id: number * 10, run_number: number, head_sha: sha, head_branch: 'main', event: 'push',
    status: 'completed', conclusion: 'success', ...over,
});
const RUNNING = { status: 'in_progress', conclusion: null };

// runs: CI の実行の一覧。noDist: frontend-dist が無い実行の id。expired: 期限が切れた実行の id
const runResolve = async ({ runs, commit = '', backend = true, frontend = true, noDist = [], expired = [], commitError = null }) => {
    const result = { failed: null, outputs: {}, summary: '', queries: [] };
    const summary = {
        addHeading: (text) => { result.summary += text; return summary; },
        addTable: (rows) => { result.summary += JSON.stringify(rows); return summary; },
        write: async () => { result.written = true; },
    };
    const core = {
        setFailed: (message) => { result.failed = message; },
        setOutput: (name, value) => { result.outputs[name] = value; },
        info: () => { },
        summary,
    };
    const github = {
        paginate: async (_route, { run_id: id }) => (noDist.includes(id) ? [{ name: 'frontend-test-results', expired: false }]
            : [{ name: 'frontend-dist', expired: expired.includes(id) }]),
        rest: {
            actions: {
                listWorkflowRunArtifacts: 'listWorkflowRunArtifacts',
                // GitHub と同じく、渡された条件で絞り込む
                listWorkflowRuns: async (query) => {
                    result.queries.push(query);
                    return {
                        data: {
                            workflow_runs: runs.filter((run) => (!query.head_sha || run.head_sha === query.head_sha)
                                && (!query.status || run.conclusion === query.status)),
                        },
                    };
                },
            },
            repos: {
                getCommit: async ({ ref }) => {
                    if (commitError) throw Object.assign(new Error('api'), { status: commitError });
                    const sha = Object.keys(titles).find((full) => full.startsWith(ref));
                    if (!sha) throw Object.assign(new Error('No commit found'), { status: 422 });
                    return { data: { sha, html_url: `https://example.test/${sha}`, commit: { message: titles[sha] } } };
                },
            },
        },
    };
    const context = { repo: { owner: 'DogisRiki', repo: 'KeirekiPro' }, sha: NEW };
    const env = { COMMIT_SHA: commit, DEPLOY_BACKEND: String(backend), DEPLOY_FRONTEND: String(frontend) };
    const fn = new Function('github', 'context', 'core', 'process', `return (async () => {\n${script}\n})();`);
    try {
        await fn(github, context, core, { env });
    } catch (error) {
        result.thrown = error;
    }
    return result;
};

if (script) {
    const all = [ciRun(3, NEW), ciRun(2, MID), ciRun(1, OLD)];
    const selects = [
        ['指定が無ければ、CI が成功した一番新しいコミットを選ぶ', { runs: all }, NEW],
        ['一番新しいコミットの CI が終わっていなければ、その前の成功したコミットを選ぶ', { runs: [ciRun(3, NEW, RUNNING), ciRun(2, MID), ciRun(1, OLD)] }, MID],
        ['一番新しいコミットの CI が失敗していれば、その前の成功したコミットを選ぶ', { runs: [ciRun(3, NEW, { conclusion: 'failure' }), ciRun(2, MID)] }, MID],
        ['GitHub が返す順番が違っても、一番新しいコミットを選ぶ', { runs: [ciRun(1, OLD), ciRun(3, NEW), ciRun(2, MID)] }, NEW],
        ['frontend をデプロイするときは、frontend-dist の無い実行を選ばない', { runs: all, noDist: [30] }, MID],
        ['frontend をデプロイするときは、期限の切れた frontend-dist の実行を選ばない', { runs: all, expired: [30, 20] }, OLD],
        ['backend だけをデプロイするときは、frontend-dist が無くても選ぶ', { runs: all, noDist: [30], frontend: false }, NEW],
        ['PR の実行と main のほかのブランチの実行は選ばない', { runs: [ciRun(5, OUTSIDE, { event: 'pull_request' }), ciRun(4, OUTSIDE, { head_branch: 'x' }), ciRun(1, OLD)] }, OLD],
        ['指定したコミットを選ぶ', { runs: all, commit: OLD }, OLD],
        ['短い番号で指定したコミットを選ぶ', { runs: all, commit: ' BBBBBBB ' }, MID],
        ['指定したコミットは、main の先頭の CI が終わっていなくても選ぶ', { runs: [ciRun(3, NEW, RUNNING), ciRun(1, OLD)], commit: OLD }, OLD],
    ];
    for (const [label, input, sha] of selects) {
        const { failed, thrown, outputs } = await runResolve(input);
        const run = input.runs.find((candidate) => candidate.head_sha === sha);
        check(label, !failed && !thrown && outputs.deploy_sha === sha && outputs.artifact_run_id === String(run.id),
            failed ?? thrown?.message ?? JSON.stringify(outputs));
    }

    const rejects = [
        ['指定したコミットの CI が終わっていなければ落ちる', { runs: [ciRun(3, NEW, RUNNING), ciRun(1, OLD)], commit: NEW }, '終わっていません'],
        ['指定したコミットの CI が失敗していれば落ちる', { runs: [ciRun(3, NEW, { conclusion: 'failure' }), ciRun(1, OLD)], commit: NEW }, '成功した main の CI Workflow がありません'],
        ['指定したコミットの CI が取り消されていれば落ちる', { runs: [ciRun(3, NEW, { conclusion: 'cancelled' })], commit: NEW }, '成功した main の CI Workflow がありません'],
        ['main に無いコミットを指定すると落ちる', { runs: all, commit: OUTSIDE }, '成功した main の CI Workflow がありません'],
        ['PR の CI の成功だけでは、指定したコミットを選ばない', { runs: [ciRun(4, OUTSIDE, { event: 'pull_request', head_branch: 'x' })], commit: OUTSIDE }, '成功した main の CI Workflow がありません'],
        ['指定したコミットの frontend-dist が無ければ落ちる', { runs: all, commit: OLD, noDist: [10] }, 'frontend の成果物が残っていません'],
        ['無いコミットを指定すると落ちる', { runs: all, commit: '1234567' }, '見つかりません'],
        ['ブランチの名前を指定すると落ちる', { runs: all, commit: 'main' }, '7桁から40桁'],
        ['CI が成功したコミットが無ければ落ちる', { runs: [ciRun(3, NEW, RUNNING)] }, '見つかりません'],
    ];
    for (const [label, input, expected] of rejects) {
        const { failed, outputs } = await runResolve(input);
        check(label, failed !== null && failed.includes(expected) && outputs.deploy_sha === undefined, failed ?? '(落ちなかった)');
    }

    const broken = await runResolve({ runs: all, commit: OLD, commitError: 500 });
    check('コミットを読めないときは、見つからないと扱わずに失敗する', broken.thrown?.status === 500 && broken.outputs.deploy_sha === undefined);

    // APIに渡すクエリの検証。workflow_id と event と branch を外すと、別の検査や PR の成功でゲートが通過する
    for (const [label, input] of [['指定が無いとき', { runs: all }], ['指定したとき', { runs: all, commit: OLD }]]) {
        const { queries } = await runResolve(input);
        const query = queries[0];
        check(`${label}、main への push の CI Workflow だけを読む`,
            query?.workflow_id === 'ci.yaml' && query?.event === 'push' && query?.branch === 'main', JSON.stringify(query));
    }
    const { queries: [explicitQuery] } = await runResolve({ runs: all, commit: OLD });
    check('指定したコミットの SHA で CI の実行を絞り込んでいる', explicitQuery?.head_sha === OLD, JSON.stringify(explicitQuery));

    const shown = await runResolve({ runs: all, commit: MID });
    check('Summary にコミットの番号と題名を書く', shown.written && shown.summary.includes(MID) && shown.summary.includes('中') && !shown.summary.includes('本文'), shown.summary);
    check('題名の記号を、表示を崩さない形に直す', shown.summary.includes('&lt;b&gt;中&lt;/b&gt; &amp; 変更'), shown.summary);
}

// 4. 選んだコミットが、backend と frontend の両方に渡る
const backendJob = code(keyBlock('  backend-release:'));
const frontendJob = code(keyBlock('  frontend-release:'));
check('backend に、選んだコミットを渡す', backendJob.includes('deploy_sha: ${{ needs.resolve-source.outputs.deploy_sha }}') && backendJob.includes('needs: resolve-source'));
check('frontend に、選んだコミットの CI の実行を渡す', frontendJob.includes('artifact_run_id: ${{ needs.resolve-source.outputs.artifact_run_id }}'));

const backend = readWorkflow('backend-deploy.yaml');
const build = code(stepBlock('Build and push Docker image', backend));
check('デプロイするコミットを取り出す', code(stepBlock('Checkout deploy commit', backend)).includes('ref: ${{ inputs.deploy_sha }}'));
check('イメージを、取り出したコミットから組み立てる', build.includes('context: ./source/backend') && build.includes('file: ./source/docker/backend/Dockerfile.prod'));
check('backend-deploy.yaml が、起動したときの main の先頭をデプロイに使わない', !/github\.sha|GITHUB_SHA/.test(code(backend)));

// 5. terraform の適用もれを、デプロイの前に調べる
const sourceJob = keyBlock('  resolve-source:');
const terraformStep = code(stepBlock('Check terraform changes are applied', sourceJob ?? []));
check('適用もれを調べるステップが、デプロイするコミットを渡してスクリプトを動かす',
    terraformStep.includes('DEPLOY_SHA: ${{ steps.resolve.outputs.deploy_sha }}')
    && terraformStep.includes('run: bash .github/scripts/check-terraform-applied.sh "$DEPLOY_SHA"'), terraformStep);
check('適用もれを調べるステップが、if と continue-on-error で無効化されていない', !/^\s+(if|continue-on-error):/m.test(terraformStep));
check('適用もれを調べるジョブが continue-on-error で無効化されていない', !/^ {4}continue-on-error:/m.test(code(sourceJob)));
check('止めずに進む理由を、入力欄から環境変数で渡す', terraformStep.includes('SKIP_REASON: ${{ inputs.terraform_apply_skip_reason }}'));
check('適用もれを調べる前に、全部の履歴を取り出す', code(stepBlock('Checkout main with full history', sourceJob ?? [])).includes('fetch-depth: 0'));
check('frontend は、適用もれで止まったときにデプロイしない', frontendJob.includes("needs.resolve-source.result == 'success'"));
const listStep = code(stepBlock('List owner work of released pull requests', sourceJob ?? []));
check('所有者の作業の一覧を、適用もれで止まるときも出す',
    listStep.includes("steps.terraform.outcome == 'failure'") && listStep.includes('run: bash .github/scripts/list-owner-work.sh "$DEPLOY_SHA"'), listStep);
const recordJob = code(keyBlock('  record-release:'));
check('本番に出したコミットの記録は、backend と frontend の両方が終わったあとに残す',
    ['resolve-source', 'backend-release', 'frontend-release'].every((job) => recordJob.includes(`      - ${job}`)) && !/^\s+if:/m.test(recordJob), recordJob);

// 6. デプロイと main の検査が、互いを取り消さない
const concurrencyOf = (name) => code(keyBlock('concurrency:', readWorkflow(name)));
for (const name of ['release.yaml', 'frontend-rollback.yaml']) {
    const block = concurrencyOf(name);
    check(`${name} は production-release で1つずつ動き、待っている実行を取り消さない`,
        /^ {2}group: production-release$/m.test(block) && /^ {2}cancel-in-progress: false$/m.test(block) && /^ {2}queue: max$/m.test(block), block);
}
for (const name of ['ci.yaml', 'codeql.yaml']) {
    const block = concurrencyOf(name);
    check(`${name} は、main への push を実行ごとに別のグループで動かす`,
        !block.includes('production-release') && /github\.event_name/.test(block) && block.includes('github.run_id')
        && block.includes("cancel-in-progress: ${{ github.event_name == 'pull_request' }}"), block);
}

if (failures.length > 0) {
    console.error(`\nrelease.yaml のデプロイゲート: ${failures.length} 件の検証に失敗しました。`);
    process.exit(1);
}
console.log('\nrelease.yaml のデプロイゲート: すべての検証に成功しました。');
