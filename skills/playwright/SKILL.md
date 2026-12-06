# D365 F&O Playwright testing — instructions for Claude

Follow this file when asked to test X++ changes with Playwright. Generate the tests, run them, and report the results.

## 1. Environment

| Item | Value |
|---|---|
| Playwright project | `C:\Playwright\d365-tests` |
| Node / npm | If `node` is not on PATH, use the copy bundled with Visual Studio: prepend `C:\Program Files\Microsoft Visual Studio\2022\Professional\MSBuild\Microsoft\VisualStudio\NodeJs` to PATH and call `npm.cmd` / `npx.cmd`. |
| Browser | Installed Chrome (`channel: 'chrome'`), so no Playwright browser download is needed. Edge crashed on load with a saved login on dev VMs. |
| Environment files | `%USERPROFILE%\.claude\references\d365-environments\<name>.env`, one per environment, shared through the `.claude` git repo. Override the folder with `D365_ENV_DIR`. |
| Environment selector | `TEST_ENV` variable = the file name without `.env` |
| Auth state | `C:\Playwright\d365-tests\.auth\<name>.json`, one per environment, local only. It expires after about a day. |
| Harness model | `PwTest` (package `PwTest`, USR layer, test-only, never part of a PR). Create it if missing: descriptor in `K:\AosService\PackagesLocalDirectory\PwTest\Descriptor\PwTest.xml` referencing the feature model and the packages its tests use. |
| Harness project | `C:\Playwright\d365-tests\harness\Projects\PwTest_<Initials>_<Feature>.sln`, created with `python -I ~/.claude/skills/scripts/vsproj.py --repo C:\Playwright\d365-tests\harness ... PwTest <AxType\Name> ...` |
| Harness prefix | `PwTest` |

### 1.1 Environment files

Each file holds the settings for one environment. To add one, copy `_template.env` to `<name>.env`. Example `dev1.env`:

```
ENV_TYPE=dev
D365_URL=https://usnconeboxax1aos.cloud.onebox.dynamics.com
D365_COMPANY=USMF
VM_HOSTNAME=<hostname of the dev VM>
D365_MODEL=<default target model on that VM>
```

1. `ENV_TYPE` must be one of `dev`, `test`, `uat`, `prod`.
2. Never put secrets (passwords, client secrets, tokens) in these files. They are committed and shared, and only describe where to connect.
3. Use the environment the user names ("run against dev2" means `TEST_ENV=dev2`). If they name none, use the file whose `VM_HOSTNAME` matches `hostname`, else the only `dev` file. If there are several, ask which one.
4. To list the available environments, read the `*.env` file names in the folder, skipping names that start with `_`.

### 1.2 `playwright.config.ts`

Create this file if it is missing. Requires `npm i -D @playwright/test dotenv` (set `PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1`).

```ts
import { defineConfig } from '@playwright/test';
import * as dotenv from 'dotenv';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';

const envName = process.env.TEST_ENV;
if (!envName) throw new Error('TEST_ENV not set. Example: $env:TEST_ENV="dev1"');

// Shared environment definitions live in the .claude repo
const envDir = process.env.D365_ENV_DIR
  ?? path.join(os.homedir(), '.claude', 'references', 'd365-environments');
const envFile = path.join(envDir, `${envName}.env`);
if (!fs.existsSync(envFile)) throw new Error(`Environment file not found: ${envFile}`);
dotenv.config({ path: envFile, override: true, quiet: true });

const envType = process.env.ENV_TYPE;
if (envType === 'prod') throw new Error('Refusing to run against a prod environment.');
if (envType !== 'dev' && process.env.ALLOW_NON_DEV !== 'true')
  throw new Error(`ENV_TYPE=${envType}. Set ALLOW_NON_DEV=true to run against a non-dev environment.`);

export const authFile = path.join(__dirname, '.auth', `${envName}.json`);

export default defineConfig({
  testDir: './tests',
  timeout: 120_000,
  expect: { timeout: 30_000 },
  reporter: [['list'], ['html', { outputFolder: `playwright-report/${envName}`, open: 'never' }]],
  outputDir: `test-results/${envName}`,
  use: {
    baseURL: process.env.D365_URL,
    channel: 'chrome',
    ignoreHTTPSErrors: true,
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  projects: [
    { name: 'setup', testMatch: /auth\.setup\.ts/ },
    { name: 'd365', testIgnore: /auth\.setup\.ts/, use: { storageState: authFile } },
  ],
});
```

`tests/auth.setup.ts` saves the login per environment:

```ts
import { test } from '@playwright/test';
import { authFile } from '../playwright.config';

test('login', async ({ page }) => {
  test.setTimeout(300_000);
  await page.goto(`/?cmp=${process.env.D365_COMPANY}`);
  await page.waitForURL(/dynamics\.com\/.*cmp=/i, { timeout: 300_000 });
  await page.context().storageState({ path: authFile });
});
```

`.gitignore` must contain `.auth/`, `test-results/`, `playwright-report/` and `node_modules/`.

## 2. Hard rules

1. Never run against an environment whose `ENV_TYPE` is `prod`. Never set `ALLOW_NON_DEV=true` yourself. Only the user sets it, in their own shell, for a non-dev run.
2. Never type credentials and never run `--project=setup`. If the run lands on `login.microsoftonline.com` (`AUTH_EXPIRED`), or `.auth/<name>.json` is missing, give the user this one command, then wait in the background for the file's modified time to change and continue on your own:
   `$env:Path = "<VS NodeJs folder>;$env:Path"; Set-Location C:\Playwright\d365-tests; $env:TEST_ENV="<name>"; npx.cmd playwright test --project=setup --headed`
3. Never commit, print or copy anything in `.auth/`.
4. Never create or edit a file in `references\d365-environments\` unless the user asks.
5. Test only code that has been built and synced on the target environment.
   1. Build the feature project and the harness project with `d365-build.ps1 -Project <.sln>`. A class built only with `-Model` (xppc) is not loaded by the application ("The specified class ... does not exist").
   2. After an object was deleted, build with `d365-build.ps1 -Project` (it removes the deleted object's compiled metadata and netmodule, which a project build alone keeps), then run `iisreset`. Until then the AOS still runs the deleted object; for a deleted CoC class the symptom is "The type initializer for '<extended class>' threw an exception".
   3. Run `d365-dbsync.ps1` for new or changed tables and table extensions.
   4. For a remote environment, you cannot check this, so state in the report that the deployed build was assumed.
6. Harness classes go only in the harness model and harness project. Never add them to the feature model's `.rnrproj` or to a PR.
7. Never use fixed sleeps (`waitForTimeout`). Wait on a locator or on `expect` / `expect.poll`.
8. Records a test creates carry a `PW` prefix in their key or description. Delete them (or `ttsabort`) unless the user wants to check them in the system; then commit them and list them in the report.
9. Never weaken an assertion just to make a test pass. A failing test is a finding: report it.
10. Never hard-code a URL or company in a spec. Use `baseURL` (relative `page.goto`) and `process.env.D365_COMPANY`.
11. Never change environment setup (system parameters, posting profiles, number sequences) to make a test pass. Work around it in the harness and report it under Environment.

## 3. Workflow

The work runs in two phases with a user review between them. Phase 1 runs before any X++ is written, so the code is designed from real data and the test run after review only checks the feature.

### Phase 1: baseline (before coding, called from `xpp-codegen`)

1. **Preflight** (section 7, step 1). Do it first: an expired login or a stopped batch service found mid-run costs a full run.
2. **Derive test cases** from the requirement: one case per behaviour, at least feature on and feature off. Name each by the behaviour.
3. **Pick test data that makes every case observable.** Each source record the feature acts on must produce result records of its own; results that standard merges or summarises cannot show a per-source value. Take master data from documents that already completed the same process in the company, and check blocking parameters with SQL against `AxDB`. Read `~\.claude\references\d365-process-notes.md` for the process.
4. **Write the process harness** (section 4): it runs the business process for each case. Build it with `d365-build.ps1 -Project`. It must not depend on the feature's new objects, so it runs on the current code.
5. **Run it once and dump the result**: every record the process created or changed that the requirement is about, with the fields the requirement changes, the source record each one comes from (and the link used), and whether it is shared by several source records.
6. **Write the expected-result table** from that dump: per target record, the value today and the value the feature must give. This is the design input for `xpp-codegen` and the oracle for the check class. A record whose source cannot be found in the dump is a design question: raise it before coding.

### Phase 2: test (after the user approves the code)

1. **Preflight** again (section 7, step 1), and build the feature and harness projects.
2. **Write the check harness** that asserts the expected-result table, and the spec in `tests/<TicketId>/<feature>.spec.ts` (section 6).
3. **Run** the spec (section 7).
4. **Triage a failure** before reporting: test or harness bug, environment or auth, or X++ defect. Fix test and harness bugs and rerun, at most 3 times. Never touch the X++ under test unless the user asked for fixes.
5. **Report** using the format in section 8.

UI cases (type B): read the form XML for control names (`<Name>` under `<Controls>`); do not guess from labels. If a name cannot be found, write `TODO verify selector` and say so in the report.

| Case | Test type |
|---|---|
| Business logic, calculations, class methods, posting results | A. Harness class via `SysClassRunner` |
| Form behaviour: field defaults, validation messages, enabled/visible controls, buttons | B. UI form test |
| Batch jobs or integrations | A. Harness that calls the job's `run()` or service method synchronously, then checks the resulting data |

## 4. Type A — harness class pattern

Each harness method writes one result line with a marker that the spec asserts on.

```xpp
/// Playwright harness for <TicketId>. Test-only model; never ship.
public final class PwTest<TicketId><Feature>
{
    public static void main(Args _args)
    {
        PwTest<TicketId><Feature> harness = new PwTest<TicketId><Feature>();
        harness.runCase('case1');
        info('PW-DONE');
    }

    private void runCase(str _caseId)
    {
        int firstLine = infologLine();
        try
        {
            // Arrange: create or find data with a PW prefix
            // Act: call the code under test
            // Assert: emit the observed values
            info(strFmt('PW-RESULT|%1|%2|%3', _caseId, /*actual1*/ '', /*actual2*/ ''));
        }
        catch (Exception::Error)
        {
            info(strFmt('PW-ERROR|%1|%2', _caseId, this.messagesSince(firstLine)));
        }
    }

    // Every infolog line since _firstLine: the last line alone ("An error occurred during update") hides the cause.
    private str messagesSince(int _firstLine)
    {
        str messages;
        for (int i = _firstLine + 1; i <= infologLine(); i++)
        {
            messages += strReplace(infolog.text(i), '\t', ' ') + ' / ';
        }
        return messages;
    }
}
```

Rules:
1. The class is `public`. `SysClassRunner` lives in another package and cannot run an `internal` class.
2. One `PW-RESULT|<case>|<values...>` line per case, pipe-separated, with no labels inside the values.
3. Always emit `PW-DONE` last, so the spec knows the class finished.
4. On failure emit `PW-ERROR|<case>|<all messages since the case started>`. Some standard classes write errors to the infolog without throwing: check that the expected result record exists and emit `PW-ERROR` if not.
5. Emit counts and verdict inputs (expected vs found) from the harness, so the spec only compares numbers. Add a short `details` value (the key fields of each result record) for the report.
6. Use `ttsabort` for data nobody needs to see. If the user wants to check the records, commit and emit their keys.

Process facts (how to post a document, known blockers, where records come from) are in `~\.claude\references\d365-process-notes.md`. Read the section for the process before writing the harness, and add each new fact found while getting it to run.

URL to run a harness: `/?cmp=<Company>&mi=SysClassRunner&cls=<ClassName>`

## 5. Type B — UI form test pattern

1. Open forms by menu item: `/?cmp=<Company>&mi=<MenuItemName>`.
2. Selectors, in order of preference:
   1. `[data-dyn-controlname="<AOT control name>"]` (append ` input` for fields)
   2. `getByRole(...)` with an exact accessible name
   3. never CSS classes or positional XPath
3. After each action that triggers a server round trip, assert on the next expected state, such as a field value, a message, or a control becoming enabled.
4. Read messages with `expectMessage(page, text)`. It covers the message bar and infolog.

## 6. Helpers and spec template

`tests/helpers/d365.ts`: create it if it is missing. Reuse it, do not duplicate it.

```ts
import { Page, expect, test } from '@playwright/test';

export async function openMenuItem(page: Page, mi: string, cmp = process.env.D365_COMPANY!) {
  await page.goto(`/?cmp=${cmp}&mi=${mi}`);
  await assertLoggedIn(page);
}

// Runs a harness class through SysClassRunner and waits for its PW-DONE line.
// Posting classes can take 10+ minutes on a dev VM: pass a longer timeout for them.
export async function runClass(page: Page, cls: string, timeout = 120_000, cmp = process.env.D365_COMPANY!) {
  await page.goto(`/?cmp=${cmp}&mi=SysClassRunner&cls=${cls}`, { timeout: 300_000 });   // first request after a build warms up the AOS
  await assertLoggedIn(page);
  await expect(page.getByText(/does not exist/)).toHaveCount(0);
  await expect(page.getByText('PW-DONE').first()).toBeAttached({ timeout });
}

// Reads a PW-RESULT / PW-ERROR line. Infolog lines can sit collapsed in the message list,
// so wait for them to be attached, not visible.
export async function resultFor(page: Page, caseId: string): Promise<string[]> {
  const line = page.getByText(new RegExp(`PW-(RESULT|ERROR)\\|${caseId}\\|`)).first();
  await expect(line).toBeAttached();
  return ((await line.textContent()) ?? '').trim().split('|');   // [marker, case, v1, v2, ...]
}

// One concise line per case for the report: printed with a "PW>" prefix and kept as a test annotation.
export function report(text: string) {
  console.log(`PW> ${text}`);
  test.info().annotations.push({ type: 'result', description: text });
}

export async function expectMessage(page: Page, text: string | RegExp) {
  await expect(page.getByText(text).first()).toBeVisible();
}

export function control(page: Page, name: string) {
  return page.locator(`[data-dyn-controlname="${name}"]`).first();
}

async function assertLoggedIn(page: Page) {
  if (/login\.microsoftonline\.com/.test(page.url()))
    throw new Error(`AUTH_EXPIRED: run $env:TEST_ENV="${process.env.TEST_ENV}"; npx playwright test --project=setup --headed`);
}
```

Spec rules:
1. When the cases share data created by one harness run, use one test: run the harness once, then one `test.step('<caseId>: <expected behaviour>')` per case with `expect.soft`, so every case is checked. Do not split them into tests after a `beforeAll`: a failed test restarts the worker, which reruns `beforeAll` and creates everything again.
2. Each step calls `report()` once with what happened (record keys and the observed values), then asserts. Assertion messages start with the case id and carry the `details` value.
3. Name steps and independent tests `<caseId>: <expected behaviour in plain words>`.
4. Test data must make each case observable (section 3, Phase 1, step 3).

## 7. Running

Run from `C:\Playwright\d365-tests`. Always set `TEST_ENV` in the same command.

1. Preflight (7.1), before every run:
   1. `.auth/<name>.json` exists and is less than 20 hours old. If older, ask for the login (rule 2) now, not after a failed run.
   2. `sc query DynamicsAxBatch` is RUNNING when the process runs anything in batch. Start it if not.
   3. The feature and harness projects were built with `d365-build.ps1 -Project` after the last code change, and `iisreset` was run if an object was deleted.
   4. Tell the user the expected duration when a run takes minutes (e.g. posting documents).
2. Run the ticket's specs in the background:
   - PowerShell: `$env:Path = "<VS NodeJs folder>;$env:Path"; $env:TEST_ENV="<name>"; npx.cmd playwright test tests/<TicketId> --project=d365 --reporter=list`
3. Rerun one failing test: the same command with `-g "<test title>"` in place of the path.
4. Run against several environments: run the command once per `TEST_ENV`, one after another, and report each separately.
5. On failure, read in this order: the `PW>` lines and the assertion message in the output, then `error-context.md` (page snapshot with the infolog lines), then the screenshot. Confirm data questions with SQL against `AxDB`.

## 8. Report format

Say per case what was expected, what happened, and why it failed. No explanation of the harness, no theory, one line each.

```
Playwright <TicketId>: <passed>/<total> passed (env <TEST_ENV>, <D365_COMPANY>)

1. <case>: PASS | FAIL | NOT RUN
   Expected: <the behaviour, in FDD words>
   Actual: <what the system did, with the record keys>
   Why: <FAIL only: X++ defect in <object.method> / test bug / environment: <one line cause>>

Records to check: <table: case and the keys of the records created> (only when data was committed)
Environment: <blocking setup found, one line each> (only when found)
Fix needed: <one line per change> (only for X++ defects)
```
