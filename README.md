# Null Engine

**Self-hosted alternate reality game and interactive narrative platform**  
Version `0.1.0-rc1` · fresh-install release candidate

Null Engine provides a player terminal, Creator Studio and owner command center for independently authored investigations. It is derived from the engine developed for The Null Archive, not a copy of its live installation. The repository contains the complete application source, five database migrations, templates, static UI artwork, protected evidence delivery, a neutral public gateway and native Debian deployment tools. No production accounts, databases, secrets, campaign data, solutions, recordings or private editorial lore are included. A new installation starts with an empty campaign directory and eight default staff boards.

## Features

- Player accounts, email verification/recovery, access requests and scoped creator/contributor/administrator roles.
- Campaigns, chapters, investigations, original NPCs, conditional dialogue, five quest mechanics, prerequisite and flag gates, per-player progress.
- Reviewed publication and revisions, protected image/audio/video/document evidence, event scripts and durable scheduled transmissions.
- Private staff mailbox, discussion boards, moderation, Foundation Library templates and integrated technical Help.
- Themed desktop and terminal, eight appearances each, optional local soundtrack transport and protected inline media previews.
- Native Django 5.2, PostgreSQL, Gunicorn and Caddy; no Docker requirement. Event worker is a systemd timer, approximately every 30 seconds.

## 1. System requirements

| Component | Minimum recommended for evaluation | Suggested small community |
|---|---|---|
| OS | Debian 13 (Trixie), booted systemd VM, amd64 | Dedicated Debian 13 VM; amd64 or arm64 target |
| CPU | 2 vCPU | 4 vCPU |
| Memory | 2 GB RAM | 4 GB or more |
| Storage | 15 GB free | 40 GB+ SSD, separate backups |
| Networking | Outbound package/PyPI access; public DNS hostname | HTTPS, firewall, SMTP provider if public signup is needed |

Resource figures are starting estimates, not measured capacity guarantees. Protected evidence is stored in PostgreSQL (8 MiB/file, 512 MiB/campaign under the current limits); plan storage and backup capacity accordingly. The installer requires root/sudo, a fresh dedicated machine, Internet access for Debian packages and Python dependencies, and a terminal. It is not an upgrade script, not an installation for shared hosting, and will refuse an existing Caddy installation or occupied application paths. Other OS releases, arm64 and production scale have not been independently acceptance-tested. The Python requirement ranges are listed in `app/requirements.txt` (Django 5.2, psycopg 3, Gunicorn 23, WhiteNoise 6); the installer resolves compatible dependency versions at install time. For offline use, prepare a trusted APT mirror and wheelhouse separately; the engine files themselves are local and no campaign assets are downloaded.

### HTTPS modes

- **Direct:** DNS A/AAAA must point to this host; TCP 80/443 must reach Caddy and outbound certificate issuance must work. Configure firewall/router accordingly. Caddy obtains public TLS certificates; don't put unverified DNS behind a proxy during initial certificate issuance unless configured appropriately.
- **Tunnel:** same-host trusted HTTPS reverse tunnel to `http://127.0.0.1:8080`, forwarding the configured public Host. Configure public HTTPS enforcement with your provider (e.g. Cloudflare Always Use HTTPS). The wizard does not install cloudflared, create DNS/tunnel records or require a provider account. The origin is loopback only. A Cloudflare tunnel can supply the trusted client IP header; other tunnel providers may share the fallback throttle bucket until configured by an administrator. Never expose this origin to untrusted peers or forward arbitrary client-controlled identity headers.

Gunicorn listens only at `127.0.0.1:8000`; PostgreSQL is accessed through a local Unix socket using peer authentication. Ensure the distro's PostgreSQL local peer policy is intact and that PostgreSQL TCP is not publicly exposed. Only Caddy's public ports should be exposed in direct mode; restrict SSH to administration networks. The wizard does not alter firewall rules. No default password, no default public registration and no plaintext HTTP authentication.

## 2. Obtain the source

**From the release archive:** extract `null-engine-0.1.0-rc1.zip` into a local directory, then `cd null-engine`.

**From GitHub after the maintainer creates a repository:** substitute the actual repository owner. The URL below is a placeholder, not an existing repository.

```bash
sudo apt-get update && sudo apt-get install -y git
# Substitute YOUR-GITHUB-OWNER with the actual account or organization.
git clone https://github.com/YOUR-GITHUB-OWNER/null-engine.git
cd null-engine
# For a reviewed release, check out its published tag, when created:
# git checkout v0.1.0-rc1
```

For a private repository, authenticate with GitHub CLI or an SSH key using your normal GitHub workflow; do not paste tokens into commands, repository files or logs. Review the source and manifest before running it as root. Do not use `curl | bash`. The installer reads `app/`, `site/` and `deploy/` relative to its own location, not a GitHub URL or the current working directory. Git isn't needed if you extracted the release archive. Keep the checkout separate from installed directories.

## 3. Run the setup wizard

```bash
cd null-engine
sha256sum -c manifest.sha256
sudo bash install.sh
```

The wizard walks through:

1. Public site display name (default `Null Engine`).
2. Public HTTPS hostname (required; e.g. `arg.example.com`).
3. Application target (default `/opt/null-engine/app`).
4. Website target (default `/srv/null-engine/site`).
5. Direct TLS or local trusted tunnel, optional ACME email.
6. Optional encrypted SMTP host, port, authentication, verified sender, test recipient and whether to enable public signup. SMTP secrets are entered without echo. Mail and registration default to off. Registration remains off unless SMTP accepts a test message and the operator confirms its actual delivery.
7. Review all nonsecret parameters and explicitly approve installation. The wizard then installs prerequisites, copies files, creates the service account and PostgreSQL role/database, installs the virtual environment, generates a unique secret key, runs isolated tests, migrates, collects static files, prompts for the first owner username/email/password, configures Caddy, starts and checks web and event services.

Targets must be new, nonoverlapping canonical paths under `/opt`, `/srv` or `/var/www`, with no spaces or symlinked or insecure parents. The runtime and config directories are intentionally fixed for this one-instance-per-host release. Installation takes as long as package retrieval, tests and interactive setup require. Do not interrupt migrations. If interrupted, follow recovery below; do not rerun over a partial installation.

## 4. Installed layout

```text
/opt/null-engine/app/         # or your chosen application path
  manage.py
  manage-engine.sh           # run as root, executes as nullengine
  engine/                    # code, migrations, worker, tests, documentation
  templates/                 # HTML templates
  static/                    # source static files
/srv/null-engine/site/        # or your chosen website path
  index.html                 # installer-branded public gateway
  assets/                    # PUBLIC images, CSS, JS and optional soundtrack
/var/lib/null-engine/
  venv/                      # dependencies, root-owned
  static/                    # collected Django static assets
/etc/null-engine/
  config.json                # root:nullengine, 0640; contains secrets
/etc/caddy/Caddyfile          # generated for chosen mode
/etc/systemd/system/
  null-engine.service
  null-engine-events.service
  null-engine-events.timer
```

Narrative evidence is stored in PostgreSQL, not `site/assets/`. Never copy private story materials, answer keys, backups or credentials into the public website. The public folder only serves `/` and `/assets/*`; dynamic routes go to Django. `site/assets/branding/null-mark.svg` is a generic replaceable starter logo. The theme artwork is bundled as static UI assets, not story content; review redistribution rights before public repository publication.

## 5. First login and configuration

Open `https://YOUR-HOSTNAME/`, authenticate with the owner account, and confirm the Owner Command Center opens. The owner can open Creator Studio and the player terminal. Create a private campaign with at least one chapter and case, add quests and media, then submit and approve records through the Studio. Publish evidence and prerequisite records before dependent quests, and the campaign last. Test with independent player accounts; do not use the owner account to validate player-only permissions. No default playable campaign is included.

Without SMTP, create users through the owner-only Django administration and manually administer roles; signup, verification and password recovery are disabled. Do not mark users' email verified without actually verifying it. With SMTP, test public signup/verification, password reset, access requests and creator approval. To change configuration after install, edit `/etc/null-engine/config.json` as root, preserving permissions and the existing `DJANGO_SECRET_KEY`; `TNA_PUBLIC_SIGNUP` and `TNA_MAIL_ENABLED` are strings `"0"` or `"1"`. Restart `null-engine.service` after config changes and update the public landing link if signup changes. Origin changes also require Caddy and DNS updates; keep one consistent HTTPS hostname.

The Foundation Library is a set of neutral editable templates at `app/engine/foundation_library.json`; change root-owned documents intentionally (the HTML field is trusted, not user-supplied). No specific fictional lore is required. The technical help is in `app/engine/studio_help.py`. Creator roles and access controls are enforced server-side; normal users should never be granted Django staff/superuser status simply to access the Studio.

Optional original or licensed MP3s may be placed at the installed `site/assets/audio/` paths `archive-theme.mp3`, `ghosts-in-the-mainframe.mp3`, `fragments-of-a-forgotten-world.mp3`, `beyond-the-black-channel.mp3`. These names are legacy transport slots; recordings are deliberately not shipped. The transport detects available files and hides if absent. For a different soundtrack, update the catalog metadata in both `site/assets/js/archive-score.js` and `app/static/engine/portal-score.js`, then collect static and restart. Do not put protected recordings here. Browser autoplay policies may require interaction.

## 6. Validation and maintenance

Replace the app path below if you customized it.

```bash
cd /opt/null-engine/app
sudo bash manage-engine.sh check
sudo bash manage-engine.sh showmigrations engine
sudo bash manage-engine.sh migrate --check
sudo systemctl status null-engine caddy null-engine-events.timer --no-pager
sudo journalctl -u null-engine -n 80 --no-pager
sudo journalctl -u null-engine-events.service -n 40 --no-pager
sudo systemctl list-timers null-engine-events.timer --no-pager
```

Run the regression suite against disposable SQLite/memory email, not the live database:

```bash
cd /opt/null-engine/app
sudo -u nullengine /var/lib/null-engine/venv/bin/python manage.py test engine --settings=engine.settings_test
```

The release wizard executes this suite before production migration. A test failure blocks installation; it does not mean the engine was installed. After install use `docs/ACCEPTANCE.md` for manual and live PostgreSQL validation. Direct mode reports Caddy started, not successful DNS/TLS issuance; check from an external browser. The timer is not a real-time SLA; monitor delayed/failed jobs in Studio.

### Backups and recovery

Keep consistent off-host backups of PostgreSQL, the installed app/site and private configuration. Example root commands (choose a root-only path and never upload secrets to a public repo):

```bash
sudo -i
umask 077
backup=/root/null-engine-backup-$(date +%Y%m%d-%H%M%S)
mkdir -m 700 "$backup"
runuser -u postgres -- pg_dump -Fc nullengine > "$backup/nullengine.dump"
pg_restore -l "$backup/nullengine.dump" > "$backup/catalog.txt"
cp -a /etc/null-engine /etc/caddy/Caddyfile "$backup/"
# Substitute your actual app/site paths.
cp -a /opt/null-engine/app /srv/null-engine/site "$backup/"
```

For a quiesced coordinated backup, stop the web service and timer/worker during a maintenance window, copy all components, then restart. Restore into a disposable separate VM and verify accounts, campaigns, blobs and event delivery before relying on recovery. Keep the secret key protected and stable; loss or rotation invalidates signed tokens and sessions. Do not restore over a live database without a maintenance/rollback plan.

If the wizard fails, capture the exact error and service logs (redact secrets and reset links). It refuses to overwrite partial state on rerun. Fresh RC evaluation should use a VM snapshot taken before setup; roll back the VM if appropriate, or have an administrator inspect partial directories, PostgreSQL roles and generated services. There is intentionally no destructive uninstall or automatic DB restore. Stop `null-engine-events.timer`, `null-engine-events.service`, `null-engine.service` and `caddy` during recovery if they were created. Do not delete an existing database or unrelated Caddy configuration.

## 7. Repository layout and Git workflow (maintainer)

```text
null-engine/
  README.md
  VERSION
  install.sh
  manifest.sha256
  app/                  # complete source, tests, migrations and UI assets
  site/                 # editable public website
  deploy/               # management and deployment generators
  docs/                 # acceptance, source provenance, maintenance guidance
  .github/workflows/    # isolated regression checks
  .gitignore
```

Create an **empty private GitHub repository** named `null-engine` initially. No repository has been created or published by this package. From the extracted local repository:

```bash
git init -b main
git add .
git diff --cached --stat
git diff --cached --check
git commit -m "Initial Null Engine release candidate"
git remote add origin https://github.com/YOUR-GITHUB-OWNER/null-engine.git
git push -u origin main
# After actual VM acceptance and rights/license review:
# git tag -a v0.1.0-rc1 -m 'Null Engine release candidate'
# git push origin v0.1.0-rc1
```

Review the staged file list for secrets, campaign spoilers and third-party content. No open-source license has been selected; a public GitHub repository alone does not grant redistribution rights. The maintainer must choose an appropriate license and confirm rights for included artwork and source before making it public. Dependency projects have their own licenses. The repository is initially intended for private testing and review.

For source edits, rebuild the manifest from repository root (do not include `.git`, runtime config, backups or generated test caches):

```bash
find app site deploy -type f ! -path '*/__pycache__/*' ! -name '*.pyc' -print0 \
  | sort -z | xargs -0 sha256sum > manifest.sha256
```

Commit the refreshed manifest with reviewed changes. The existing installer will not upgrade an installed site. Future changes should be delivered as versioned migrations and tested upgrade releases, not by recopying the checkout over a live deployment. Use `git pull --ff-only` to update a **development checkout**, not production directly.

## Release status

Reconstructed from the actual archived base/accounts files and original release-patch payloads through the current v0.4.9 UI and v0.5.0 campaign-navigation fix. Generic gateway replaces the project-specific signal landing; campaign and staff seed scripts are excluded. Settings, branding, reset URL generation, throttle proxy handling, neutral editorial templates and fresh deployment wiring are new distribution-specific changes. Local syntax/source/asset checks do not establish runtime or security acceptance. Full clean Debian 13 VM install, Django test suite, PostgreSQL, TLS, mail, and scheduler acceptance are required before a stable release. See `docs/ACCEPTANCE.md` and `docs/PROVENANCE.md`.
