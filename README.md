# SNPNCA membership website

Website for the Syndicat National du Personnel Navigant Commercial Algérien: a public home page with a contact form, a members-only area (News and a Q&A assistant over the union's PDFs), and an admin panel. Everything is available in French (default), English and Arabic (right to left) under `/fr/...`, `/en/...` and `/ar/...`.

## Stack and why

| Part | Choice | Why |
|---|---|---|
| Web framework | Django 5.2 (Python) | Built-in CSRF and XSS protection, ORM (no hand-written SQL from user input), Argon2 password hashing, gettext translation files and `/fr/` `/en/` URLs, migrations and a test runner. |
| Database | PostgreSQL 16 | Also provides the full-text search used to find relevant PDF passages. |
| PDF text | PyMuPDF for the text layer, Tesseract OCR (French, English, Arabic) for scanned pages | Both run on the server; nothing is sent to third parties during extraction. |
| Q&A answers | Claude API (`claude-opus-5-5` by default) | Called only from the server; the key never reaches the browser. |
| Hosting | One VPS with Docker Compose, Caddy for automatic HTTPS | OCR, a background worker and private file storage need a real server; Caddy handles certificates. A 2 vCPU / 4 GB VPS is enough to start. |

## How the Q&A stays inside the documents

1. When an admin uploads a PDF, the worker extracts each page's text (OCR when a page has no text layer), splits it into overlapping passages and indexes them three ways: French and English (stemmed, accent-insensitive) and language-neutral (Arabic, names, numbers).
2. For each question, Claude first lists search keywords in French, English and Arabic. That is what lets an English question find a French passage.
3. The best passages are sent to Claude with strict instructions to answer only from them, in the language of the question, and to list which passages it used.
4. The server enforces the rule, rather than trusting the prompt alone: if nothing matched, Claude is not asked at all; if Claude says the answer isn't there, or cites no valid passage, the member gets a fixed "not found in the documents" reply. Sources shown to the member (document title + page) come from the database, not from model text.

Code: `qa/assistant.py`, `qa/search.py`, `qa/llm.py`, `qa/processing.py`. Tests: `tests/test_qa.py`.

## Deploying on a VPS

Tested target: Hetzner Cloud CX23 (2 vCPU, 4 GB RAM, 40 GB disk), Ubuntu 24.04. The site with the translator uses about 2-3 GB of RAM and 6-8 GB of disk.

1. Point the domain's DNS at the server: an `A` record for `@` and one for `www`, both with the server's IPv4 address.
2. On the server, as root:
   ```bash
   git clone https://github.com/aithundersam-ui/snpnca.git /opt/snpnca && bash /opt/snpnca/deploy/install.sh
   ```
   It installs Docker, a firewall and 2 GB of swap, asks for the domain, Master Admin email and Brevo SMTP login, writes `.env` (random secret key and database password), starts everything with HTTPS, and sets up nightly backups.
3. On first start the **first Master Admin** is created from `MASTER_ADMIN_EMAIL` and a set-password link is emailed. If email isn't working yet, the installer prints the link instead.
4. To copy the content entered on the Mac preview: on the Mac run `~/SNPNCA/mac/export-data.sh`, copy `~/Desktop/snpnca-data.tar.gz` to the server (`scp ~/Desktop/snpnca-data.tar.gz root@SERVER:/root/`), then `bash /opt/snpnca/deploy/restore.sh /root/snpnca-data.tar.gz`. This replaces the server's data, accounts included.

Later: `bash /opt/snpnca/deploy/update.sh` pulls the latest code and restarts (after a backup). Backups (`deploy/backup.sh`, nightly at 03:15) go to `/root/snpnca-backups` and keep 14 days; also turn on the provider's server backups so a copy lives off the server. Data lives in the Docker volumes `pgdata` (database) and `media` (PDFs and images).

## Local preview on a Mac

Keep the project in your home folder, not on the Desktop or in Documents: when those sync with iCloud and the disk is nearly full, macOS moves the files to iCloud and the site becomes very slow.

```bash
git clone https://github.com/aithundersam-ui/SNPNCA.git ~/SNPNCA
# copy your .env into ~/SNPNCA (DATABASE_URL=postgres://snpnca:PASSWORD@127.0.0.1:5433/snpnca, same PASSWORD as POSTGRES_PASSWORD)
~/SNPNCA/mac/setup.sh     # once: Homebrew packages, .venv, a private PostgreSQL in .localdev (port 5433), the free translator, then starts the site
~/SNPNCA/mac/stop.sh      # stop
~/SNPNCA/mac/start.sh     # start again (http://localhost:8000)
```

To update later, keeping your data: `~/SNPNCA/mac/update.sh` (stops the site, pulls, updates packages, translations and the database, restarts).

## Local development

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt            # plus: apt install tesseract-ocr tesseract-ocr-fra tesseract-ocr-ara gettext
createdb snpnca                             # PostgreSQL 13+ required
export DJANGO_DEBUG=1 EMAIL_BACKEND=django.core.mail.backends.console.EmailBackend
export DATABASE_URL=postgres://USER:PASS@localhost:5432/snpnca MASTER_ADMIN_EMAIL=you@example.com MASTER_ADMIN_PASSWORD=choose-one
python manage.py migrate && python manage.py createcachetable && python manage.py seed_master_admin
python manage.py runserver                  # in another terminal: python manage.py process_documents
```

Run the tests (needs PostgreSQL; Tesseract for the OCR test):

```bash
DJANGO_DEBUG=1 DJANGO_TESTING=1 python manage.py test tests
```

## Translations

All interface text is in `locale/fr/LC_MESSAGES/django.po`, `locale/en/LC_MESSAGES/django.po` and `locale/ar/LC_MESSAGES/django.po` (source strings are English). The Arabic translation was machine-assisted and should be proofread by a native speaker. After changing text in code or templates:

```bash
python manage.py makemessages -l fr -l en --ignore=tests --ignore=staticfiles
# translate the new entries in the .po files
python manage.py compilemessages
```

Admin-written content (home page text, news, alerts, votes) has French, English and optional Arabic fields. An empty field falls back to French, then English. Arabic pages use the bundled Noto Sans Arabic font (`static/fonts`, SIL Open Font License).

## Automatic translation of admin content

Admins can write news, alerts, votes, home page text, key figures and destinations in one language. On save, every empty French, English or Arabic field is filled in; fields that already have text are never overwritten (`core/translation.py`).

- `TRANSLATION_ENGINE=argos` (default): [Argos Translate](https://github.com/argosopentech/argos-translate), free and offline on this server. Install with `pip install -r requirements-translate.txt` then `python manage.py install_translation_models` (the Docker image does both). French and Arabic are translated through English, so quality is modest, especially for Arabic.
- `TRANSLATION_ENGINE=claude`: the Claude API (needs `ANTHROPIC_API_KEY` with credit); better quality.
- `TRANSLATION_ENGINE=off`: no automatic translation.

If the translator is missing or fails, the form saves untranslated.

## Roles

| Action | Member | Admin | Master Admin |
|---|---|---|---|
| Home page | ✓ | ✓ | ✓ |
| News, Q&A | ✓ | ✓ | ✓ |
| Create / edit / delete members, CSV import | | ✓ | ✓ |
| Upload / delete PDFs, manage news, answer messages | | ✓ | ✓ |
| Create admins, change roles, edit/delete admins | | | ✓ |

Every rule is checked on the server (`accounts/permissions.py`). The last active Master Admin cannot be deleted, demoted or deactivated.

## CSV import

Columns `full_name,email` with optional `language` (`fr`/`en`) and `role` (`user`/`admin`/`master`, honoured only when the Master Admin imports). UTF-8 required. A preview with per-row errors is shown before anything is created. Rows whose email already exists are **skipped**; members missing from the file are **left untouched**. Each new account gets a set-password email. A template is downloadable from the import page.

## One-on-one meetings

Members book a WhatsApp call from **Meetings** and get an order number (`#12`). They see which number is being processed, how many people are before them and an estimated time. A Master Admin creates the meeting days (at most two per month) under Admin → Meetings. On the day, any admin opens the day's queue and presses **Start meeting**: the order is marked "in meeting", the previous one is closed, and WhatsApp opens on the admin's device with that member's chat (a `wa.me` link), where the admin taps the call button. WhatsApp has no link that starts a call directly. Each account has a WhatsApp number (required when an admin creates a member, optional `whatsapp` CSV column, and members confirm it when booking). Code: `meetings/`.

## Votes

Admin → Votes creates a question with 2 to 10 answers, an opening and a closing time. Each member votes once. Ballots are secret by design: the database stores who voted (to prevent double voting) and a counter per answer, never which answer a member picked. Admins see live results; members see them after closing if "show results" is ticked. Once someone has voted, the question and answers are locked.

## Urgent alerts

Admin → Alerts publishes a red banner for logged-in members and emails every active member in their language (through the normal email settings). WhatsApp has no free API for sending to many people, so the alert page has a "Share" button that opens WhatsApp with the message ready: pick the union's group, community or broadcast list and send. A per-member list of one-tap links is there for members outside the group.

## Security notes

- HTTPS enforced (Caddy + `SECURE_SSL_REDIRECT`, HSTS), secure HTTP-only session cookies, CSRF on every form, a strict Content-Security-Policy, no inline scripts.
- Passwords hashed with Argon2; new accounts never get an admin-chosen password.
- Login lockout after 5 failures for 15 minutes (per email, looser per IP); password-reset and contact form are rate-limited; contact form has a honeypot and a minimum fill time.
- PDFs and images are stored outside the web root and served only through views that require login.
- Admin actions (account changes, role changes, uploads, deletions, CSV imports, replies) are written to the audit log, visible in the panel.
- Personal data is limited to the fields in the spec; a privacy notice sits on the contact form.

## Settings reference

See `.env.example`. Notable: `CONTACT_NOTIFY_EMAIL` (where contact submissions go), `MAX_PDF_MB` (default 25), `OCR_LANGUAGES` (default `fra+eng+ara`), `CLAUDE_MODEL`, `QA_RATE_LIMIT` (questions per member per 10 minutes).
