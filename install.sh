#!/usr/bin/env bash
# Null Engine fresh installation. Run from a reviewed local checkout on a dedicated Debian 13 VM.
set -Eeuo pipefail
umask 022
[[ ${EUID} == 0 ]] || { echo 'Run: sudo bash install.sh' >&2; exit 1; }
[[ -t 0 ]] || { echo 'Interactive terminal required.' >&2; exit 1; }
SOURCE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ -f "$SOURCE/app/manage.py" && -f "$SOURCE/app/engine/migrations/0005_quest_evidence.py" && -f "$SOURCE/site/index.html" && -f "$SOURCE/manifest.sha256" ]] || { echo 'Incomplete checkout.' >&2; exit 1; }
(cd "$SOURCE" && sha256sum -c --quiet manifest.sha256)
# Refuse unexpected files in copied trees. The manifest is not a signature; review the checkout.
(cd "$SOURCE" && [[ -z $(find app site deploy -type l -print -quit) ]] && diff -u <(awk '{print $2}' manifest.sha256 | LC_ALL=C sort) <(find app site deploy -type f -print | LC_ALL=C sort)) || { echo 'Unexpected/unlisted source files or symlinks. Use a clean verified checkout.' >&2; exit 1; }
. /etc/os-release
[[ ${ID:-} == debian && ${VERSION_ID:-} == 13 ]] || { echo 'This release candidate targets Debian 13 only.' >&2; exit 1; }
[[ -d /run/systemd/system ]] || { echo 'A booted systemd host is required.' >&2; exit 1; }
[[ $(uname -m) == x86_64 || $(uname -m) == aarch64 ]] || { echo 'Use an amd64 or arm64 host.' >&2; exit 1; }
STATE=/var/lib/null-engine; CONFIG=/etc/null-engine; UNIT=/etc/systemd/system
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
ask(){ local var=$1 prompt=$2 default=${3:-} value; read -r -p "$prompt${default:+ [$default]}: " value; printf -v "$var" '%s' "${value:-$default}"; }
yesno(){ local value; read -r -p "$1 [y/N]: " value; [[ $value == [yY] || $value == [yY][eE][sS] ]]; }
# This installer is deliberately fresh-only and will never overwrite a deployed site.
for p in "$STATE" "$CONFIG" "$UNIT/null-engine.service" "$UNIT/null-engine-events.service" "$UNIT/null-engine-events.timer" /etc/caddy/Caddyfile; do [[ ! -e "$p" && ! -L "$p" ]] || fail "Existing $p; use a clean VM. No upgrade or overwrite performed."; done
if getent passwd nullengine >/dev/null || getent group nullengine >/dev/null; then fail 'Existing nullengine account/group.'; fi
if command -v caddy >/dev/null; then fail 'Existing Caddy installation; this wizard is for a clean dedicated VM.'; fi
if command -v ss >/dev/null && ss -H -ltn '( sport = :80 or sport = :443 or sport = :8000 or sport = :8080 )' | grep -q .; then fail 'A required web port is already in use.'; fi
printf '\nNull Engine %s — fresh installation\n\n' "$(cat "$SOURCE/VERSION")"
ask SITE_NAME '1/7 Public site name' 'Null Engine'
[[ ${#SITE_NAME} -le 100 && "$SITE_NAME" != *$'\r'* ]] || fail 'Site name must be 1–100 characters.'
ask DOMAIN '2/7 Public DNS hostname (no https:// or path)' ''
[[ "$DOMAIN" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ && "$DOMAIN" == *.* && "$DOMAIN" != *..* && ${#DOMAIN} -le 253 ]] || fail 'A valid fully qualified DNS hostname is required.'
DOMAIN=${DOMAIN,,}; IFS=. read -ra labels <<< "$DOMAIN"; for label in "${labels[@]}"; do [[ "$label" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || fail 'Invalid DNS label.'; done
[[ "${labels[-1]}" =~ [a-z] ]] || fail 'Use a DNS name, not an IP address.'
ask APP '3/7 Application target directory' '/opt/null-engine/app'
ask SITE '4/7 Public website target directory' '/srv/null-engine/site'
# Reject symlinks, overlapping trees, shell syntax and paths rooted in writable locations.
check_target(){ local p=$1 base parent mode uid; [[ "$p" =~ ^/(opt|srv|var/www)/[A-Za-z0-9_./-]+$ && "$p" != */ && "$p" != *//* ]] || fail 'Use a new absolute directory under /opt, /srv, or /var/www; no spaces.'; [[ "$p" == "$(realpath -m -- "$p")" ]] || fail "Noncanonical or symlink path: $p"; [[ ! -e "$p" && ! -L "$p" ]] || fail "Target already exists: $p"; parent=$(dirname "$p"); while [[ "$parent" != / ]]; do if [[ -e "$parent" ]]; then [[ -d "$parent" && ! -L "$parent" ]] || fail "Invalid parent: $parent"; read -r uid mode < <(stat -c '%u %a' "$parent"); [[ "$uid" == 0 ]] && (( (8#$mode & 0022) == 0 && (8#$mode & 0001) != 0 )) || fail "Parent must be root-owned, not group/world-writable, and traversable: $parent"; fi; parent=$(dirname "$parent"); done; [[ "$SOURCE" != "$p" && "$SOURCE" != "$p/"* && "$p" != "$SOURCE/"* ]] || fail 'Source and installed trees must be separate.'; }
check_target "$APP"; check_target "$SITE"; [[ "$APP" != "$SITE" && "$APP" != "$SITE/"* && "$SITE" != "$APP/"* ]] || fail 'Application and site directories must not overlap.'
ask MODE '5/7 HTTPS mode: direct (Caddy TLS) or tunnel (local HTTP origin)' 'direct'
[[ "$MODE" == direct || "$MODE" == tunnel ]] || fail 'Choose direct or tunnel.'
if [[ "$MODE" == direct ]]; then
  printf 'Direct mode requires DNS to this host and reachable TCP 80/443; Caddy obtains the certificate.\n'
  ask ACME_EMAIL 'ACME notification email (optional)' ''
  [[ -z "$ACME_EMAIL" || "$ACME_EMAIL" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]] || fail 'Invalid email.'
else
  ACME_EMAIL=''; printf 'Tunnel mode listens on 127.0.0.1:8080 only. Configure a SAME-HOST trusted HTTPS tunnel to that address; set the origin Host to %s and enforce public HTTPS. No tunnel provider is installed or configured.\n' "$DOMAIN"
fi
MAIL=0; SIGNUP=0; SMTP_HOST=localhost; SMTP_PORT=587; SMTP_USER=''; SMTP_PASSWORD=''; SMTP_TLS=1; SMTP_SSL=0; FROM_EMAIL="noreply@$DOMAIN"
if yesno '6/7 Configure SMTP for verification and password recovery?'; then
 MAIL=1; ask SMTP_HOST 'SMTP hostname' ''; [[ "$SMTP_HOST" =~ ^[A-Za-z0-9.-]+$ ]] || fail 'Invalid SMTP hostname.'
 ask SMTP_PORT 'SMTP port' 587; [[ "$SMTP_PORT" =~ ^[0-9]{1,5}$ ]] && ((10#$SMTP_PORT>0 && 10#$SMTP_PORT<=65535)) || fail 'Invalid SMTP port.'
 ask SMTP_SECURITY 'SMTP encryption (starttls or ssl)' starttls; case "$SMTP_SECURITY" in starttls) ;; ssl) SMTP_TLS=0; SMTP_SSL=1;; *) fail 'Use encrypted SMTP.';; esac
 ask SMTP_USER 'SMTP username (blank if not required)' ''; read -r -s -p 'SMTP password (hidden): ' SMTP_PASSWORD; echo
 ask FROM_EMAIL 'Verified sender email' "$FROM_EMAIL"; [[ "$FROM_EMAIL" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]] || fail 'Invalid sender email.'
 if yesno 'Enable public registration after successful test email?'; then SIGNUP=1; fi
 ask MAIL_TEST 'Email address to receive SMTP test' "$FROM_EMAIL"; [[ "$MAIL_TEST" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$ ]] || fail 'Invalid test email.'
fi
printf '\n7/7 Review installation:\n  Site: %s\n  HTTPS: https://%s (%s)\n  App: %s\n  Public files: %s\n  Runtime: %s\n  Config: %s\n  Database/service account: nullengine (local peer authentication)\n  SMTP: %s; signup requested: %s\n' "$SITE_NAME" "$DOMAIN" "$MODE" "$APP" "$SITE" "$STATE" "$CONFIG" "$MAIL" "$SIGNUP"
printf 'Will install Debian packages and Python dependencies, create new local PostgreSQL database, migrate, run isolated regression tests, create the owner interactively, then start services. No existing deployment will be replaced.\n'
yesno 'Proceed on this dedicated VM?' || { echo 'Cancelled. No changes made.'; exit 0; }
trap 'rc=$?; echo "Installation stopped (line $LINENO, exit $rc). Review output; no automatic destructive cleanup. Services are not enabled until runtime checks pass. See README recovery section." >&2; exit "$rc"' ERR
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y python3 python3-venv postgresql caddy curl ca-certificates git rsync openssl
systemctl disable --now caddy
systemctl enable --now postgresql
# Refuse any pre-existing database or role before creating resources.
[[ $(runuser -u postgres -- psql -XAt -d postgres -c "SELECT count(*) FROM pg_roles WHERE rolname='nullengine'") == 0 ]] || fail 'Database role already exists.'
[[ $(runuser -u postgres -- psql -XAt -d postgres -c "SELECT count(*) FROM pg_database WHERE datname='nullengine'") == 0 ]] || fail 'Database already exists.'
useradd --system --user-group --home-dir "$STATE" --shell /usr/sbin/nologin nullengine
install -d -m 0755 "$APP" "$SITE" "$STATE" "$STATE/static"
install -d -o root -g nullengine -m 0750 "$CONFIG"
# Fresh target trees contain only files in the verified source checkout.
# Copy only source app and public site from checkout. Never copy .git, credentials, or backups.
rsync -a --exclude='__pycache__/' --exclude='*.pyc' --exclude='.env' "$SOURCE/app/" "$APP/"
rsync -a "$SOURCE/site/" "$SITE/"
chown -R root:root "$APP" "$SITE" "$STATE"; chmod -R u=rwX,go=rX "$APP" "$SITE"
python3 -m venv "$STATE/venv"
"$STATE/venv/bin/pip" install --disable-pip-version-check -r "$APP/requirements.txt"
runuser -u postgres -- createuser --no-superuser --no-createdb --no-createrole nullengine
runuser -u postgres -- createdb --owner=nullengine nullengine
# Configuration stored as private JSON (not shell-evaluated). Password never appears in command arguments.
export SITE_NAME DOMAIN MAIL SMTP_HOST SMTP_PORT SMTP_USER SMTP_PASSWORD SMTP_TLS SMTP_SSL FROM_EMAIL
python3 - "$CONFIG/config.json" <<'PY'
import os,sys,json,secrets
from pathlib import Path
s=os.environ
config={'DJANGO_SECRET_KEY':secrets.token_urlsafe(64),'NULL_ENGINE_SITE_NAME':s['SITE_NAME'],'TNA_PUBLIC_ORIGIN':'https://'+s['DOMAIN'],'TNA_STATIC_ROOT':'/var/lib/null-engine/static','TNA_MAIL_ENABLED':s['MAIL'],'TNA_PUBLIC_SIGNUP':'0','TNA_SMTP_HOST':s['SMTP_HOST'],'TNA_SMTP_PORT':s['SMTP_PORT'],'TNA_SMTP_USER':s['SMTP_USER'],'TNA_SMTP_PASSWORD':s['SMTP_PASSWORD'],'TNA_SMTP_TLS':s['SMTP_TLS'],'TNA_SMTP_SSL':s['SMTP_SSL'],'TNA_FROM_EMAIL':s['FROM_EMAIL']}
p=Path(sys.argv[1]);fd=os.open(p,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o640)
with os.fdopen(fd,'w') as f: json.dump(config,f,indent=2);f.write('\n')
PY
unset SMTP_PASSWORD
chown root:nullengine "$CONFIG/config.json"; chmod 0640 "$CONFIG/config.json"
# Local management helper: root privileges only to switch user, then ordinary service account.
install -m 0755 "$SOURCE/deploy/manage-engine" "$APP/manage-engine.sh"
cd "$APP"
# Tests use disposable SQLite and memory email, not production PostgreSQL or SMTP.
runuser -u nullengine -- env PYTHONDONTWRITEBYTECODE=1 "$STATE/venv/bin/python" manage.py check --settings=engine.settings_test
runuser -u nullengine -- env PYTHONDONTWRITEBYTECODE=1 "$STATE/venv/bin/python" manage.py makemigrations --check --dry-run --settings=engine.settings_test
runuser -u nullengine -- env PYTHONDONTWRITEBYTECODE=1 "$STATE/venv/bin/python" manage.py test engine --settings=engine.settings_test --verbosity 1
bash manage-engine.sh check
bash manage-engine.sh migrate --noinput
bash manage-engine.sh migrate --check
# Collect static as root, read-only for service and Caddy. Settings config is root-readable.
"$STATE/venv/bin/python" manage.py collectstatic --noinput
printf '\nCreate the first owner account. Choose a strong unique password; no default credentials.\n'
bash manage-engine.sh createsuperuser
# Ensure one actual active owner and no seeded story content.
bash manage-engine.sh shell -c 'from django.contrib.auth import get_user_model; from engine.models import Campaign,Quest; assert get_user_model().objects.filter(is_superuser=True,is_active=True).count()==1; assert not Campaign.objects.exists() and not Quest.objects.exists(); print("Fresh database / owner verified")'
if (( MAIL )); then
 export MAIL_TEST
 if bash manage-engine.sh shell -c 'import os; from django.conf import settings; from django.core.mail import send_mail; assert send_mail("Null Engine SMTP test","Your server successfully connected to its configured SMTP provider.",settings.DEFAULT_FROM_EMAIL,[os.environ["MAIL_TEST"]],fail_silently=False)==1'; then
   echo 'SMTP provider accepted test email. Check actual delivery before enabling registration.'
   if (( SIGNUP )) && yesno 'Did the test email arrive? Enable signup now?'; then SIGNUP=1; else SIGNUP=0; fi
 else
   echo 'SMTP test failed; disabling mail and signup until repaired.' >&2; MAIL=0; SIGNUP=0
 fi
fi
export MAIL SIGNUP
python3 - "$CONFIG/config.json" "$SITE/index.html" <<'PY'
import os,json,html,sys
from pathlib import Path
p=Path(sys.argv[1]);d=json.loads(p.read_text());d['TNA_MAIL_ENABLED']=os.environ['MAIL'];d['TNA_PUBLIC_SIGNUP']=os.environ['SIGNUP'];p.write_text(json.dumps(d,indent=2)+'\n')
p=Path(sys.argv[2]);t=p.read_text();t=t.replace('<title>Null Engine</title>','<title>'+html.escape(d['NULL_ENGINE_SITE_NAME'])+'</title>').replace('NULL ENGINE / INTERACTIVE NARRATIVE PLATFORM',html.escape(d['NULL_ENGINE_SITE_NAME'].upper())+' / INTERACTIVE FICTION');t=t.replace('Enter terminal</a>','Enter terminal</a>'+(' <a href="/signup/">Create account</a>' if d['TNA_PUBLIC_SIGNUP']=='1' else ''));p.write_text(t)
PY
# Generate units and reverse proxy using validated paths/domain. No shell substitution of secrets.
export APP SITE DOMAIN MODE ACME_EMAIL
python3 "$SOURCE/deploy/render-deployment.py" "$UNIT" /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl daemon-reload
systemctl start null-engine.service
for i in {1..15}; do if curl -fsS --max-time 3 -H "Host: $DOMAIN" -H 'X-Forwarded-Proto: https' http://127.0.0.1:8000/login/ >/dev/null; then break; fi; sleep 1; done
curl -fsS --max-time 5 -H "Host: $DOMAIN" -H 'X-Forwarded-Proto: https' http://127.0.0.1:8000/login/ >/dev/null
systemctl start caddy
if [[ "$MODE" == tunnel ]]; then
  curl -fsS --max-time 5 -H "Host: $DOMAIN" http://127.0.0.1:8080/ >/dev/null
  curl -fsS --max-time 5 -H "Host: $DOMAIN" http://127.0.0.1:8080/login/ >/dev/null
  curl -fsS --max-time 5 -H "Host: $DOMAIN" http://127.0.0.1:8080/static/engine/experience49.css >/dev/null
else
  # Direct public TLS may require DNS/cert issuance. Do not falsely report it verified.
  echo 'Caddy started; verify public DNS and HTTPS from a client. Certificate issuance is external.'
fi
systemctl start null-engine-events.service
systemctl enable --now null-engine.service caddy null-engine-events.timer
systemctl is-active --quiet null-engine.service; systemctl is-active --quiet caddy; systemctl is-active --quiet null-engine-events.timer
trap - ERR
printf '\nInstallation completed locally.\nPublic site: https://%s/\nOwner: https://%s/accounts/control/\nManagement: %s/manage-engine.sh\nVerify public HTTPS, login, signup/mail (if enabled), and a test campaign before invitations.\n' "$DOMAIN" "$DOMAIN" "$APP"
