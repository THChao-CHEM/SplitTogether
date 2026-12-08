# SplitTogether

A responsive, USD-only shared-expense website for GitHub Pages, powered by Supabase Auth and PostgreSQL. No Node build or dedicated web server required.

## Quick start (one-time setup)

### 1. Create the GitHub repository

1. Create a repository named `SplitTogether` at https://github.com/new (public for GitHub Free Pages; use a supported plan if you need a private repo).
2. Extract the ZIP. Upload **the contents** of the archive into the repository root: `index.html`, `css/`, `js/`, `database/`, `tests/`, `README.md`, `package.json`, and `.nojekyll`. Do not upload the ZIP itself or put the files in another nested folder. GitHub's browser upload may hide dotfiles; create an empty `.nojekyll` manually if needed.
3. Commit to `main`. Under **Settings → Pages → Build and deployment**, choose **Deploy from a branch**, `main`, `/(root)`, and Save. The URL will normally be `https://YOUR_USERNAME.github.io/SplitTogether/`. Use the actual URL shown in Pages settings.

### 2. Create the database

1. Sign in at https://supabase.com/dashboard and create a **new** project. Store its database password privately; the website never needs it.
2. Open **SQL Editor → New query**. Copy the entire `database/schema.sql` file into the editor and click **Run**. It creates tables, policies, triggers and functions in one transaction. Run only once in a fresh project. If a statement fails, the transaction rolls back; inspect the error before retrying. Do not use against an existing app's database without review.
3. Open the project's **Connect** dialog or **Settings → API Keys**. Copy your Project URL and **publishable** key (starts `sb_publishable_`), or legacy `anon` key. Edit `js/config.js` on GitHub:

```js
export const SUPABASE_URL = 'https://YOUR_ACTUAL_PROJECT_REF.supabase.co';
export const SUPABASE_KEY = 'sb_publishable_YOUR_ACTUAL_KEY';
```

A publishable/anon key is intended for browsers with proper RLS. **Never use an `sb_secret_` key, `service_role` key, database password, or SMTP password in this repository.**

### 3. Configure real email authentication

1. In Supabase open **Authentication → Providers / Sign In → Email**. Enable email/password and signups; keep email confirmation enabled. Set a password minimum of at least 8 characters if offered.
2. In **Authentication → URL Configuration**, set **Site URL** to the exact Pages URL including the trailing slash. Add these exact redirect URLs (replace username and repo):
   - `https://YOUR_USERNAME.github.io/SplitTogether/`
   - `https://YOUR_USERNAME.github.io/SplitTogether/?reset=1`
   - For local testing only: `http://localhost:8000/` and `http://localhost:8000/?reset=1`
3. **Configure custom SMTP before inviting real users.** Supabase's built-in email service is restricted and rate limited (typically only project team addresses), so ordinary friends may not receive verification or reset emails until a custom SMTP provider is configured. In Authentication settings find SMTP, enter your provider credentials privately, and verify the sender/domain with that provider. Keep default confirmation/recovery templates or ensure their confirmation links are preserved. See https://supabase.com/docs/guides/auth/auth-smtp . SMTP providers may have their own costs or limits. For temporary local tests you can disable confirmation in a test project, but re-enable it before real use.
4. Commit `js/config.js`, open the Pages site, and create two verified accounts with different emails. Confirm both can log in. If a reset link opens the wrong URL, check URL Configuration and the email template.

## Use the app

- **Friends:** add another verified user's email. They accept the in-app request. Open Shared expenses to create a private two-person group. No invitation email is sent by the app; ask your friend to sign up first.
- **Groups:** create a group and invite registered users by email. They must accept before they see financial records. Joining grants access to the complete group history. Any member can invite; direct groups cannot add a third person.
- **Expenses:** choose payer, date, amount and actual participants (including or excluding payer). Split equally, by exact amounts, percentages, or integer shares. Values are stored as integer cents, with rounding distributed using largest remainders. Edit or delete from Details (expense creator or group owner only).
- **Balances:** positive means money to receive; negative means money owed. The overview totals positive and negative *group net* balances separately. Group suggestions use greedy netting to reduce payments to at most `n-1` transfers, not necessarily the absolute mathematical minimum. No netting between different groups.
- **Settle up:** record a real external payment between members. The signed-in user must be sender or receiver. Payments are not sent through the app. Only the recorder can delete a repayment; delete and re-record to correct it. Overpayments are permitted and may reverse balances.
- **Activity:** review accessible expenses and repayments. Changes are stored centrally and loaded on login, after saves, on returning to the tab (except while editing), or by pressing Refresh. No live push updates in this version.
- **Account:** edit display name, change/reset password, and log out.

## Local development

With Python installed, run from the repository root:

```sh
python3 -m http.server 8000
```

Open http://localhost:8000/ (do not double-click `index.html`, as ES modules require a web origin). Configure local redirects in Supabase as above. Run `npm test` with Node.js 18+ to run calculation tests; no npm install required. The frontend loads Supabase JS v2 from jsDelivr at runtime, so it needs internet access. The CDN version is major-version scoped rather than fully pinned; pin and audit an exact version or vendor it before a higher-security deployment.

## Security and limitations

- Supabase manages passwords and sessions. All public app tables enable row-level security. Anonymous users have no table access, authenticated users have scoped read access, and writes use explicit security-definer RPCs with fixed empty search paths, membership checks, validation and scoped execute grants. Expense shares are validated again on the server.
- Email addresses are not stored in public profiles. Exact email lookups for friend/group requests can reveal whether an account exists to an authenticated user. For a public deployment consider rate limits, CAPTCHA, abuse controls, invite tokens, and a privacy policy. Do not store sensitive financial account information; this is recordkeeping, not a payment processor.
- Current scope: no account deletion workflow, member removal, group deletion, blocking, receipt uploads, or push notifications. Profile foreign keys restrict deletion of users with ledger history; handle retention/deletion with a reviewed administrative process. Existing group members can invite other verified users, and creators/owners can alter expense history. No immutable audit log or optimistic concurrency control; simultaneous edits are last-write-wins. The app fetches authorized records in pages; intended for small personal groups, not a large commercial service. Separate reads may temporarily disagree during concurrent edits; refresh if needed.
- Keep confirmation enabled, monitor auth usage, and regularly back up the database. Supabase free plans have quotas and may pause inactive projects; check current terms and pricing. GitHub Pages is public static hosting, not a commercial SaaS hosting substitute. See https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits .
- Calculation tests passed; browser automation was blocked in the build environment and live Supabase integration has not been tested. Run the acceptance checklist below before sharing publicly.

## Acceptance checklist (after configuring a real project)

- Accounts A and B sign up, confirm email, sign in and reset passwords. Account C remains outside the group.
- A creates a group and invites B; B accepts. C should see no expenses, member records, or balances from that group. Before accepting, B should see the invitation but not the ledger.
- A adds a $100 expense split equally with B. A should get $50; B should owe $50. B records a $50 repayment to A; both should be zero after refresh.
- Test $1 divided across three participants (34/33/33 cents), exact amounts, percentages and weighted shares; try incorrect sums and unauthorized participant IDs. Verify SQL rejects unauthorized writes even when called directly via the API.
- Edit/delete an expense as creator or group owner; verify a different non-owner cannot edit it. Test direct shared expenses with an accepted friend. Test signout, mobile layout and reset link.

## Files

```text
index.html              Single-page application entry
css/style.css           Responsive styles
js/config.js            Public Supabase configuration (edit this)
js/app.js               Auth, data access, views and actions
js/ledger.js            Exact-cent splitting and balance calculations
database/schema.sql     Tables, RLS, triggers and validated RPCs
tests/ledger.test.js    Node calculation tests
package.json            Optional test command
.nojekyll               Serve files as-is on GitHub Pages
```

Official references: [GitHub Pages publishing](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site) · [Supabase Auth passwords](https://supabase.com/docs/guides/auth/passwords) · [Supabase RLS](https://supabase.com/docs/guides/database/postgres/row-level-security) · [Supabase API keys](https://supabase.com/docs/guides/api/api-keys).
