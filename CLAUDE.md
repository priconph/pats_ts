# CLAUDE.md

Guidance for Claude (and people) working in this repository during the
**Laravel 5.8 → 12 / PHP 7.4 → 8.4.27 upgrade** of `pats_ts`.

## Goal

- Production target: **Laravel 12 on PHP 8.4.27** (plain Linux server, Apache, MySQL, no Docker).
- Path: 5.8 → 6 → 7 → 8 → 9 → 10 → 11 → 12, **one major version per step**, tested and committed after each step.
- Laravel 6–10 are stepping stones only. They have known security advisories: **never deploy an intermediate version**.
- Frontend: Vue + Laravel Mix today. Switch to Vite **after** the backend reaches Laravel 10 (`mix-to-vite.sh`), as a separate commit.

## Current status

Update this line after every step:

- [x] Docker environment built (php74 / php82 / php84 / db)
- [x] Laravel 6  (php74)   ← in progress
- [x] Laravel 7  (php74)
- [ ] Laravel 8  (php74)
- [ ] Laravel 9  (php82)
- [ ] Laravel 10 (php82)
- [ ] Mix → Vite (`mix-to-vite.sh`)
- [ ] Laravel 11 (php84)
- [ ] Laravel 12 (php84)
- [ ] Deployed to the PHP 8.4.27 server

## Environment

Two-layer Docker images. Base images first, project images on top.

| File | Purpose |
|---|---|
| `Dockerfile.php-base` | Base: PHP + extensions + Composer + Node 22. Built per PHP version by `build-php-bases.sh` |
| `Dockerfile` | Project: `FROM ${BASE_IMAGE}`, Apache docroot `public/`, `docker/php/laravel.ini`, UID/GID mapping |
| `docker-compose.yml` | Containers `php74`, `php82`, `php84`, `db`; all mount the same project folder |
| `build-php-bases.sh` | Builds base images `php-7-4`, `php-8-2`, `php-8-4-27` |
| `docker/php/laravel.ini` | PHP settings (1G memory, Asia/Manila, deprecations hidden) |
| `upgrade-laravel.sh` | Upgrades ONE Laravel major version (6–12) |
| `mix-to-vite.sh` | Converts Laravel Mix to Vite (needs Laravel ≥ 9.19) |

| Container | PHP | URL | Use for Laravel |
|---|---|---|---|
| `php74` | 7.4 | http://localhost:8074 | 5.8 → 6 → 7 → 8 |
| `php82` | 8.2 | http://localhost:8082 | 8 → 9 → 10 |
| `php84` | 8.4.27 | http://localhost:8084 | 10 → 11 → 12 (matches production) |
| `db` | MySQL 8.0 | localhost:3307 (host), `db:3306` (containers) | shared |

`.env` database settings for Docker: `DB_HOST=db`, `DB_PORT=3306`, `DB_DATABASE=laravel`, `DB_USERNAME=laravel`, `DB_PASSWORD=secret`.

## Commands

```bash
# build / start (host, project root)
sudo bash build-php-bases.sh            # all bases; or: sudo bash build-php-bases.sh 7.4
sudo docker compose up -d --build
sudo docker compose ps

# shell in the right container: ALWAYS as www-data, never root
sudo docker compose exec -u www-data php74 bash

# one upgrade step (inside the container)
bash upgrade-laravel.sh 6               # options: --continue  --no-rector

# test
php artisan test
php artisan optimize:clear
tail -f storage/logs/laravel.log
```

## Workflow per step (follow exactly)

1. Working tree clean (`git status`). Commit first if not.
2. Open the container for that step (table above). `php -v` must match.
3. `bash upgrade-laravel.sh <N>`.
4. If Composer fails: read the `Problem 1/2` lines, run `composer why-not laravel/framework ^<N>.0`, bump or remove the blocking package in `composer.json`, then `bash upgrade-laravel.sh <N> --continue`.
5. Read the yellow `!` "check by hand" list and fix each item.
6. `git diff` review, `php artisan test`, click through: login, OPHR details and user master DataTables, forms, modals, reports, Excel import/export.
7. Commit: `git add -A && git commit -m "Upgrade to Laravel <N>"`. Tick the status list above.

## Rules

- Run `composer`, `php` and `artisan` **inside the container**, never on the host.
- Always `-u www-data`. If files became root-owned: `sudo chown -R $USER:$USER .`
- Do not run `npm update` or `composer update` without `-W` outside the script. Do not mix package upgrades into a Laravel step.
- Do not edit `vendor/`. Deprecation notices from `vendor/` on newer PHP are expected until the final versions.
- Do not add Rector to `composer.json`; the script installs it in `/tmp` per PHP version.
- Do not put `policy.advisories.block false` (or similar) in the project `composer.json`. The script disables advisory blocking only in the container's global Composer config.
- Keep `upgrade-laravel.sh` / `mix-to-vite.sh` / Docker files committed so the steps are reproducible.

## Known issues and fixes

| Symptom | Cause | Fix |
|---|---|---|
| `php -v` shows the wrong version | Wrong container, or old `app` service / old image | Use the container from the table; `docker compose down --remove-orphans && up -d --build` |
| Build: `apt-get ... exit code 100`, `404 Not Found .../debian-security/pool/...` | PHP 7.4 image = Debian 11 (EOL); security repo files removed | `Dockerfile.php-base` uses bullseye **main** only, falls back to archive.debian.org |
| Docker build error `unknown instruction: cat` | A `cat > file <<'EOF'` shell block was pasted into the file | Remove the `cat ...` first line and `EOF` last line |
| Composer: "not loaded, because they are affected by security advisories" | Composer blocks old Laravel/Carbon versions | Handled by the script (`COMPOSER_NO_SECURITY_BLOCKING`, global config). Manual: `composer config --global policy.advisories.block false` |
| Composer: `facade/ignition` blocks Laravel 9 | Laravel 8 error page package | Script swaps to `spatie/laravel-ignition` |
| Composer: `yajra/laravel-datatables-oracle ~9.0` blocks Laravel 10 | DataTables v9 supports ≤ Laravel 9 | `^10.3` for L10, `^11` for L11, `^12` for L12 (script does this) |
| `Class 'Input' not found` | Input facade removed in Laravel 6 | Use `Request`; remove `'Input'` alias from `config/app.php` (script does this) |
| `str_slug()` / `array_get()` undefined | Helpers removed in Laravel 6 | `laravel/helpers` (script adds it); convert to `Str::`/`Arr::` later |
| Handler signature error after Laravel 7 | Symfony 5 uses `Throwable` | `report(Throwable $e)`, `render($request, Throwable $e)` (script does this) |
| Dates in JSON look different after Laravel 7 | ISO-8601 UTC serialization | Add `serializeDate()` to models if Vue/DataTables expects the old format |
| Pagination unstyled after Laravel 8 | Tailwind default | `Paginator::useBootstrap()` in `AppServiceProvider` (script does this) |
| Old `$factory->define` factories fail on Laravel 8 | Class-based factories | `laravel/legacy-factories` (script adds it) |
| `$dates` ignored on Laravel 10 | Property removed | Move to `$casts` as `'datetime'` |
| Laravel 11: date math wrong | Carbon 3 `diffIn*` returns float / negative | Review the script's "check by hand" list |

## Frontend (Mix → Vite)

- Run `mix-to-vite.sh` only after Laravel 10, on a clean tree, as its own commit.
- Run npm inside a container (Node 22) or on the host; `npm run dev` (Vite dev server) works best on the host.
- Vite bundles load as `type="module"` and run **after** inline `<script>` tags: wrap inline jQuery/axios code in `document.addEventListener('DOMContentLoaded', ...)`.
- `MIX_*` env vars become `VITE_*`; `process.env.MIX_X` becomes `import.meta.env.VITE_X`.
- Built assets go to `public/build` (git-ignored). Production: `npm ci && npm run build`.

## Production deploy (only after Laravel 12 on php84 passes all tests)

Server needs PHP 8.4 with `pdo_mysql mbstring xml curl zip gd bcmath intl fileinfo openssl tokenizer ctype` (+ `redis` if used), Composer 2, Apache docroot `public/` with `mod_rewrite`, MySQL.

```bash
git pull
composer install --no-dev --optimize-autoloader
npm ci && npm run build        # or upload public/build
php artisan migrate --force
php artisan optimize:clear
php artisan config:cache && php artisan route:cache && php artisan view:cache
chown -R www-data:www-data storage bootstrap/cache
```

Advisory blocking stays ON in production. `composer install` there must succeed without disabling it.
