# Landing page deployment

The public Staza landing page is deployed independently of the application by
`.github/workflows/deploy-landing.yml`. One workflow renders the English and
German pages with the dependency-free static exporter
(`scripts/export-landing.mjs`) and syncs the staged artifact over SSH using
`scripts/deploy-landing.sh`.

Relevant pushes to `main` deploy automatically to DEV. From the Actions tab,
use **Run workflow** and select `dev` or `prod` to choose the target
environment. All runs check out `main`; no release tags are used. Each GitHub
Environment supplies its own credentials, public URL, and `LANDING_REMOTE_PATH`,
so DEV and PROD deploy to separate webroots. DEV runs are superseded by newer
deployments; an active PROD deployment is not cancelled.

No application, VPS, database, container, or backend service is deployed, and
the workflows never run `npm install`, application compilation, or the test
suite.

## One-time environment setup

Create the two GitHub Environments and set the default SSH port. Run these only
after implementation approval; do not set secrets with the CLI.

```bash
gh api --method PUT repos/tomislaveric/locus/environments/landing-dev --input - <<< '{}'
gh api --method PUT repos/tomislaveric/locus/environments/landing-prod --input - <<< '{}'
gh variable set LANDING_SSH_PORT --env landing-dev --body 22
gh variable set LANDING_SSH_PORT --env landing-prod --body 22
```

Configure the remaining values **separately on each environment** in the GitHub
UI, using distinct host paths and public URLs for DEV and PROD.

Secrets (Settings → Environments → *env* → Environment secrets):

| Secret | Description |
| --- | --- |
| `LANDING_SSH_HOST` | Shared-host SSH hostname. |
| `LANDING_SSH_USER` | SSH account username. |
| `LANDING_SSH_PASSWORD` | Password for the SSH account. |

Variables (Settings → Environments → *env* → Environment variables):

| Variable | Description |
| --- | --- |
| `LANDING_REMOTE_PATH` | Existing dedicated absolute landing webroot. |
| `LANDING_PUBLIC_URL` | Public environment URL shown in GitHub deployments. Must be a full absolute URL including the scheme, e.g. `https://staza.world/` (PROD) or `https://dev.staza.world/` (DEV). Without `https://` GitHub will not render a clickable deployment link. |
| `LANDING_SSH_PORT` | SSH port (default `22`). |

Optional PROD reviewers or protection rules are configured manually in the
GitHub UI.

## Safe remote deployment

`scripts/deploy-landing.sh` enforces the following before any file transfer:

- Uses `sshpass` to provide the password noninteractively without printing it.
  SSH password authentication must be enabled by the host.
- Pins the host key with `ssh-keyscan` into a temporary `known_hosts` and
  connects with `StrictHostKeyChecking=yes`; host-key checking is never
  disabled globally.
- Requires `LANDING_REMOTE_PATH` to be an absolute, dedicated directory and
  rejects `/`, the home directory, and traversal components. The directory must
  already exist on the host — it is never created automatically.
- Syncs only the staged artifact with `rsync -az --delete` scoped to the
  validated webroot.
- Includes a root `.htaccess` with `DirectoryIndex index.html` and directory
  listing disabled; it is staged with mode `644`. It also redirects PROD to
  `https://staza.world` and DEV to `https://dev.staza.world`; both need a valid
  certificate.

`rsync --delete` is destructive within the configured webroot. There is no
automated rollback; recovery from an interrupted sync relies on a host-side
backup.

If Apache still reports that it cannot read `.htaccess`, check that the
webroot and its parent directories are traversable by the web-server account
(typically mode `755`) and that the deployed `.htaccess` is readable
(typically mode `644`). The file contents cannot fix incorrect ownership or
permissions on the webroot or its parent directories.

## Local export check

```bash
node scripts/export-landing.mjs /tmp/landing-out
```

The command stages the artifact and fails on incomplete localization,
unresolved `{{landing.*}}` placeholders, or missing referenced assets. The
staged tree contains only the two localized pages, the `public/landing`
supporting files, and the referenced `favicon.svg` and `logo-full.svg`.
It also includes the root `.htaccess` required for Apache directory handling.
