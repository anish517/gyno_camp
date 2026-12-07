# DevOps Runbook: Configuring Claude & Gemini OCR API Keys in Production

This guide explains how to configure Anthropic **Claude** (primary) and Google **Gemini** (automatic fallback) Vision OCR credentials on GynoCamp servers.

- **Production host:** `213.163.200.92` (`gynocamp-production` / branch `PRODUCTION`)
- **Development host:** `gynocamp.omwaytechnologies.com` (`omway-internal` / branch `main`)
- **Systemd unit:** `/etc/systemd/system/gynocamp-api.service`
- **Runtime environment file:** `/srv/gynocamp/gynocamp.env`

---

## 1. Security Rules (Read First)

1. **Server-only secrets:** `ANTHROPIC_API_KEY` and `GEMINI_API_KEY` must exist **only** in `/srv/gynocamp/gynocamp.env` on the server (`root:root`, `chmod 600`).
2. **Never commit or bake into frontend:** Do **not** commit real keys to Git, do **not** put `ANTHROPIC_API_KEY` in `.gitlab-ci.yml`, and do **not** pass them via Flutter `--dart-define` (Flutter Web assets are public to browsers).
3. **Persistence across deploys:** `provision.sh`, `install.sh`, and `ci-deploy.sh` never overwrite `/srv/gynocamp/gynocamp.env`. Once configured, keys survive all future GitLab CI deployments.
4. **Secret key format:** `ANTHROPIC_API_KEY` must be a callable secret key starting with `sk-ant-...` (from [console.anthropic.com](https://console.anthropic.com)), **not** an Anthropic Key ID (`apikey_...`).

---

## 2. Environment Variables to Add

Edit `/srv/gynocamp/gynocamp.env` on the server as `root` (keep all existing `PORT`, `HOST`, `PG*`, and `SMTP_*` entries untouched):

```bash
sudo nano /srv/gynocamp/gynocamp.env
```

Append or update the Cloud OCR section:

```ini
# --- Cloud OCR (Claude primary + Gemini automatic fallback) ---
OCR_PROVIDER=claude_then_gemini
ANTHROPIC_API_KEY=sk-ant-REPLACE_WITH_PRODUCTION_SECRET_KEY
CLAUDE_OCR_MODELS=claude-sonnet-5-5,claude-haiku-5-5
GEMINI_API_KEY=REPLACE_WITH_PRODUCTION_GEMINI_KEY
GEMINI_OCR_MODELS=gemini-4-hydrogen,gemini-3.8-flash,gemini-3.5-flash-lite,gemini-flash-latest
```

### Variable Reference

| Variable | Required | Recommended Production Value | Purpose |
| --- | --- | --- | --- |
| `OCR_PROVIDER` | Yes | `claude_then_gemini` | Uses Claude first; automatically falls back to Gemini if Claude hits rate limits, quota, overload (`429`/`529`), or timeout. Valid values: `gemini`, `claude`, `claude_then_gemini`. |
| `ANTHROPIC_API_KEY` | Yes (for Claude) | `sk-ant-...` | Anthropic Messages API secret key. |
| `CLAUDE_OCR_MODELS` | Optional | `claude-sonnet-5-5,claude-haiku-5-5` | Comma-separated failover order for Claude Vision OCR. Defaults to `claude-sonnet-5-5,claude-haiku-5-5`. |
| `CLAUDE_OCR_THINKING_BUDGET` | Optional | *(unset by default)* | Optional extended thinking budget (`>= 1024`, e.g. `2048`). Leave unset for fastest ~8–10 s scans. |
| `GEMINI_API_KEY` | Recommended | `AIza...` | Google Gemini API key used automatically whenever Claude fails or hits quota. |
| `GEMINI_OCR_MODELS` | Optional | `gemini-4-hydrogen,gemini-3.8-flash,gemini-3.5-flash-lite,gemini-flash-latest` | Comma-separated failover order for Gemini Vision OCR. |

---

## 3. Apply Permissions & Restart Service

```bash
sudo chown root:root /srv/gynocamp/gynocamp.env
sudo chmod 600 /srv/gynocamp/gynocamp.env
sudo systemctl restart gynocamp-api
```

---

## 4. Verification Checklist

1. **Check service startup logs:**
   ```bash
   sudo journalctl -u gynocamp-api -n 30 --no-pager
   ```
   Confirm the startup banner includes:
   ```text
   ✓ Central Cloud Sync API listening on http://127.0.0.1:8080
   ✓ OCR Provider: claudeThenGemini
   ```

2. **Check local health endpoint:**
   ```bash
   curl -fsS http://127.0.0.1:8080/health
   ```

3. **Verify outbound HTTPS access** (if firewall restricts egress):
   The server requires outbound HTTPS (`TCP 443`) to:
   - `https://api.anthropic.com` (Claude OCR)
   - `https://generativelanguage.googleapis.com` (Gemini OCR fallback)

4. **Confirm a real scan in logs:**
   After scanning a Yellow Form from the web app or Android tablet, run:
   ```bash
   sudo journalctl -u gynocamp-api -n 20 --no-pager | grep "\[ocr\]"
   ```
   Expected healthy log line:
   ```text
   ✓ [ocr] device=<deviceId> page=1 provider=claude model=claude-sonnet-5-5 mode=... ok in ...ms
   ```
   If Claude ever hits quota/overload, you will automatically see:
   ```text
   ! [ocr] Claude failed (...) — falling back to Gemini
   ✓ [ocr] device=<deviceId> page=1 provider=gemini model=gemini-4-hydrogen mode=highRes+thinking (fallback) ok in ...ms
   ```

---

## 5. Emergency Rollback / Switching Providers

No code redeploy is needed to switch OCR providers:

- **Force Gemini only:** Set `OCR_PROVIDER=gemini` in `/srv/gynocamp/gynocamp.env` and run `sudo systemctl restart gynocamp-api`.
- **Force Claude only (no Gemini fallback):** Set `OCR_PROVIDER=claude` and restart `gynocamp-api`.
- **Key rotation:** Replace `ANTHROPIC_API_KEY` or `GEMINI_API_KEY` in `/srv/gynocamp/gynocamp.env` and restart `gynocamp-api` (zero downtime beyond the ~1 s restart).

---

## 6. Nginx & Timeout Notes

`deploy/omway-internal/nginx-gynocamp.conf` already sets `client_max_body_size 20m`, `proxy_send_timeout 120s`, and `proxy_read_timeout 180s` for `/api/`. If production uses an older Nginx config, verify those three values are present in `/etc/nginx/sites-available/gynocamp` and run `sudo nginx -t && sudo systemctl reload nginx`.
