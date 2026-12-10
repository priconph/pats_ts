#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# upgrade-laravel.sh: move a Laravel app up ONE major version.
# Supports Laravel 5.8 -> 6 -> 7 -> 8 -> 9 -> 10 (and on to 11 and 12).
#
# Run INSIDE the matching PHP container, from the project root:
#
#   docker compose exec -u www-data php74 bash     (PHP 7.4)
#     bash upgrade-laravel.sh 6      # 5.8 -> 6
#     bash upgrade-laravel.sh 7      # 6   -> 7
#     bash upgrade-laravel.sh 8      # 7   -> 8
#
#   docker compose exec -u www-data php82 bash     (PHP 8.2)
#     bash upgrade-laravel.sh 9      # 8   -> 9
#     bash upgrade-laravel.sh 10     # 9   -> 10
#
#   docker compose exec -u www-data php84 bash     (PHP 8.4)
#     bash upgrade-laravel.sh 11     # 10  -> 11
#     bash upgrade-laravel.sh 12     # 11  -> 12
#
# Options (after the version number):
#   --continue   resume after you fixed composer.json by hand (skips git check)
#   --no-rector  skip the Rector step
#
# What it does:
#   1. Checks the container's PHP version fits the target Laravel version
#   2. Bumps laravel/framework and common packages in composer.json
#   3. Removes or replaces packages that the new version no longer supports
#   4. Runs composer update -W
#   5. Applies known safe code fixes for that version
#   6. Runs Rector with that version's Laravel rules (installed outside your
#      project, so it never changes composer.json or blocks the update)
#   7. Prints a list of things you must still check by hand
#
# It does NOT commit. Review with `git diff`, test, then commit yourself.
# ---------------------------------------------------------------------------
set -euo pipefail

TARGET="${1:-}"
shift || true
CONTINUE=0; RECTOR=1
for a in "$@"; do
  case "$a" in
    --continue)  CONTINUE=1 ;;
    --no-rector) RECTOR=0 ;;
    *) echo "Unknown option: $a"; exit 1 ;;
  esac
done
case "$TARGET" in 6|7|8|9|10|11|12) ;; *)
  echo "Usage: bash upgrade-laravel.sh <6|7|8|9|10|11|12> [--continue] [--no-rector]"; exit 1 ;;
esac

[ -f artisan ] && [ -f composer.json ] || { echo "Run this from the Laravel project root."; exit 1; }

say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m  ! %s\033[0m\n' "$*"; }

if [ "$CONTINUE" = 0 ] && [ -d .git ] && [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  echo "Your git working tree has uncommitted changes. Commit or stash them first,"
  echo "so you can review (and undo) exactly what this script changes."
  echo "(If you are resuming after fixing composer.json, add --continue.)"
  exit 1
fi

# ---------------------------------------------------------------------------
# PHP version check: each Laravel version supports a range of PHP versions
# ---------------------------------------------------------------------------
PHPV=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
case "$TARGET" in
  6)  MIN=7.2; MAX=8.0; REC=7.4 ;;
  7)  MIN=7.2; MAX=8.0; REC=7.4 ;;
  8)  MIN=7.3; MAX=8.1; REC=7.4 ;;
  9)  MIN=8.0; MAX=8.2; REC=8.2 ;;
  10) MIN=8.1; MAX=8.3; REC=8.2 ;;
  11) MIN=8.2; MAX=8.4; REC=8.4 ;;
  12) MIN=8.2; MAX=8.4; REC=8.4 ;;
esac
ver_lt() { php -r "exit(version_compare('$1','$2','<')?0:1);"; }
if ver_lt "$PHPV" "$MIN" || ver_lt "$MAX" "$PHPV"; then
  echo
  warn "Laravel $TARGET needs PHP $MIN - $MAX, but this container runs PHP $PHPV."
  SVC=php${REC/./}
  echo "  Exit this container and open the PHP $REC one:"
  echo "    exit"
  echo "    docker compose exec -u www-data $SVC bash"
  echo "    bash upgrade-laravel.sh $TARGET"
  exit 1
fi

export COMPOSER_MEMORY_LIMIT=-1

# Newer Composer versions refuse to install package versions that have security
# advisories. Every Laravel 6-8 release (and Carbon 2) has some, so an upgrade
# through those versions is impossible with blocking on. Turn it off for this
# container only (global config in $COMPOSER_HOME), never in your composer.json.
# The final Laravel 11/12 versions you deploy are fully patched.
export COMPOSER_NO_SECURITY_BLOCKING=1
composer config --global --no-interaction policy.advisories.block false >/dev/null 2>&1 || true
composer config --global --no-interaction audit.block-insecure false   >/dev/null 2>&1 || true
NOBLOCK=""
if composer update --help 2>/dev/null | grep -q -- '--no-security-blocking'; then NOBLOCK="--no-security-blocking"; fi

# true if the package is in require or require-dev
has() {
  php -r '$j=json_decode(file_get_contents("composer.json"),true);
          exit(isset($j["require"][$argv[1]])||isset($j["require-dev"][$argv[1]])?0:1);' "$1"
}
is_dev() {
  php -r '$j=json_decode(file_get_contents("composer.json"),true);
          exit(isset($j["require-dev"][$argv[1]])?0:1);' "$1"
}
# bump only if present (keeps it in require or require-dev where it already is)
bump() {
  local pkg="$1" ver="$2"
  if has "$pkg"; then
    if is_dev "$pkg"; then composer require --dev --no-update --no-interaction "$pkg:$ver" -q
    else composer require --no-update --no-interaction "$pkg:$ver" -q; fi
    echo "  $pkg -> $ver"
  fi
}
drop()    { if has "$1"; then composer remove --no-update --no-interaction "$1" -q; echo "  removed $1"; fi; }
add()     { composer require --no-update --no-interaction "$1:$2" -q; echo "  $1 -> $2 (added)"; }
add_dev() { composer require --dev --no-update --no-interaction "$1:$2" -q; echo "  $1 -> $2 (added, dev)"; }
setphp()  { composer require --no-update --no-interaction "php:$1" -q; echo "  php -> $1"; }

CODE_DIRS="app config routes database tests"
# replace text in PHP files under app/ config/ routes/ database/ tests/
replace_all() {
  local from="$1" to="$2"
  # shellcheck disable=SC2086
  grep -rlF --include='*.php' -- "$from" $CODE_DIRS 2>/dev/null \
    | while read -r f; do
        FROM="$from" TO="$to" perl -0pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "$f"
        echo "  edited $f"
      done || true
}
# true if the regex appears in the code
# shellcheck disable=SC2086
found() { grep -rqE --include='*.php' -- "$1" $CODE_DIRS 2>/dev/null; }

# ---------------------------------------------------------------------------
say "Updating composer.json for Laravel $TARGET"
# ---------------------------------------------------------------------------
composer config --no-interaction --unset platform 2>/dev/null || true

# fzaninotto/faker is abandoned and has no PHP 8 version: from Laravel 8 on, swap it
# for fakerphp/faker (drop-in replacement, same Faker\ namespace). Runs every step,
# so it is fixed even if an earlier step was done with an older copy of this script.
if [ "$TARGET" -ge 8 ] && has fzaninotto/faker; then
  drop fzaninotto/faker
  has fakerphp/faker || add_dev fakerphp/faker "^1.23"
fi

case "$TARGET" in
  6)
    setphp "^7.2|^8.0"
    bump laravel/framework       "^6.20"
    bump fideloper/proxy         "^4.2"
    bump laravel/tinker          "^2.5"
    bump laravel/passport        "^9.0"
    bump laravel/sanctum         "^2.0"
    bump nunomaduro/collision    "^3.0"
    bump phpunit/phpunit         "^8.5.8"
    bump fzaninotto/faker        "^1.9.1"
    bump mockery/mockery         "^1.3.1"
    bump filp/whoops             "^2.7"
    bump guzzlehttp/guzzle       "^6.5|^7.0.1"
    bump maatwebsite/excel       "^3.1.30"
    bump yajra/laravel-datatables-oracle "^9.18"
    bump barryvdh/laravel-dompdf "^0.8.7"
    bump barryvdh/laravel-debugbar "^3.2.8"
    bump laravelcollective/html  "^6.0"
    bump doctrine/dbal           "^2.10"
    drop beyondcode/laravel-dump-server
    # str_*/array_* helpers were removed from the framework
    has laravel/helpers || add laravel/helpers "^1.4"
    # Auth::routes() and make:auth moved to laravel/ui
    if found 'Auth::routes\(' && ! has laravel/ui; then add laravel/ui "^1.0"; fi
    ;;
  7)
    setphp "^7.2.5|^8.0"
    bump laravel/framework       "^7.29"
    bump fideloper/proxy         "^4.4"
    bump laravel/tinker          "^2.5"
    bump laravel/ui              "^2.0"
    bump laravel/passport        "^9.0"
    bump laravel/sanctum         "^2.6"
    bump facade/ignition         "^2.0"
    bump nunomaduro/collision    "^4.1"
    bump phpunit/phpunit         "^8.5.8|^9.3.3"
    bump guzzlehttp/guzzle       "^6.5.5|^7.0.1"
    bump maatwebsite/excel       "^3.1.30"
    bump yajra/laravel-datatables-oracle "^9.18"
    bump barryvdh/laravel-dompdf "^0.8.7"
    bump barryvdh/laravel-debugbar "^3.3"
    bump laravelcollective/html  "^6.1"
    bump laravel/helpers         "^1.4"
    ;;
  8)
    setphp "^7.3|^8.0"
    bump laravel/framework       "^8.75"
    bump fideloper/proxy         "^4.4.1"
    bump laravel/tinker          "^2.5"
    bump laravel/ui              "^3.0"
    bump laravel/passport        "^10.0"
    bump laravel/sanctum         "^2.11"
    bump facade/ignition         "^2.5"
    bump nunomaduro/collision    "^5.10"
    bump phpunit/phpunit         "^9.5.10"
    bump guzzlehttp/guzzle       "^7.0.1"
    bump maatwebsite/excel       "^3.1.30"
    bump yajra/laravel-datatables-oracle "^9.18"
    bump barryvdh/laravel-dompdf "^0.9"
    bump barryvdh/laravel-debugbar "^3.5"
    bump laravelcollective/html  "^6.2"
    bump doctrine/dbal           "^2.13|^3.1"
    bump laravel/helpers         "^1.4"
    # old $factory->define() factories keep working through laravel/legacy-factories
    if grep -rqE '\$factory->(define|state)' database/factories 2>/dev/null && ! has laravel/legacy-factories; then
      add_dev laravel/legacy-factories "^1.1"
    fi
    ;;
  9)
    setphp "^8.0.2"
    bump laravel/framework       "^9.0"
    bump laravel/tinker          "^2.7"
    bump laravel/sanctum         "^2.14.1"
    bump laravel/passport        "^10.4"
    bump laravel/ui              "^3.4"
    bump laravel/helpers         "^1.5"
    bump laravel/legacy-factories "^1.3"
    bump guzzlehttp/guzzle       "^7.2"
    bump nunomaduro/collision    "^6.1"
    bump phpunit/phpunit         "^9.5.10"
    bump maatwebsite/excel       "^3.1.40"
    bump yajra/laravel-datatables-oracle "^9.21"
    bump barryvdh/laravel-dompdf "^2.0"
    bump barryvdh/laravel-debugbar "^3.7"
    bump laravelcollective/html  "^6.3"
    bump doctrine/dbal           "^3.0"
    bump league/flysystem-aws-s3-v3 "^3.0"
    if has facade/ignition; then drop facade/ignition; add_dev spatie/laravel-ignition "^1.0"; fi
    drop fruitcake/laravel-cors
    drop fideloper/proxy
    ;;
  10)
    setphp "^8.1"
    bump laravel/framework       "^10.0"
    bump laravel/tinker          "^2.8"
    bump laravel/sanctum         "^3.2"
    bump laravel/passport        "^11.0"
    bump laravel/ui              "^4.0"
    bump laravel/helpers         "^1.6"
    bump doctrine/dbal           "^3.0"
    bump nunomaduro/collision    "^7.0"
    bump spatie/laravel-ignition "^2.0"
    bump phpunit/phpunit         "^10.1"
    bump maatwebsite/excel       "^3.1.48"
    bump yajra/laravel-datatables-oracle "^10.3"
    bump yajra/laravel-datatables-buttons "^10.0"
    bump yajra/laravel-datatables-html    "^10.0"
    bump yajra/laravel-datatables         "^10.0"
    bump barryvdh/laravel-dompdf "^2.0"
    bump barryvdh/laravel-debugbar "^3.8"
    bump laravelcollective/html  "^6.4"
    composer config minimum-stability stable
    ;;
  11)
    setphp "^8.2"
    bump laravel/framework       "^11.0"
    bump laravel/tinker          "^2.9"
    bump laravel/sanctum         "^4.0"
    bump laravel/passport        "^12.0"
    bump laravel/ui              "^4.5"
    bump laravel/helpers         "^1.7"
    bump nunomaduro/collision    "^8.1"
    bump spatie/laravel-ignition "^2.4"
    bump phpunit/phpunit         "^11.0"
    bump maatwebsite/excel       "^3.1.55"
    bump yajra/laravel-datatables-oracle "^11.0"
    bump yajra/laravel-datatables-buttons "^11.0"
    bump yajra/laravel-datatables-html    "^11.0"
    bump yajra/laravel-datatables         "^11.0"
    bump barryvdh/laravel-dompdf "^2.2"
    bump barryvdh/laravel-debugbar "^3.13"
    drop doctrine/dbal
    if has laravelcollective/html; then warn "laravelcollective/html is abandoned and has no Laravel 11 version. Replace it with spatie/laravel-html."; fi
    ;;
  12)
    setphp "^8.2"
    bump laravel/framework       "^12.0"
    bump laravel/tinker          "^2.10.1"
    bump laravel/sanctum         "^4.0"
    bump laravel/passport        "^12.0"
    bump laravel/ui              "^4.6"
    bump laravel/helpers         "^1.7"
    bump nunomaduro/collision    "^8.6"
    bump spatie/laravel-ignition "^2.9"
    bump phpunit/phpunit         "^11.5"
    bump maatwebsite/excel       "^3.1.64"
    bump yajra/laravel-datatables-oracle "^12.0"
    bump yajra/laravel-datatables-buttons "^12.0"
    bump yajra/laravel-datatables-html    "^12.0"
    bump yajra/laravel-datatables         "^12.0"
    bump barryvdh/laravel-dompdf "^3.1"
    bump barryvdh/laravel-debugbar "^3.15"
    ;;
esac

# ---------------------------------------------------------------------------
say "Running composer update -W (this can take a few minutes)"
# ---------------------------------------------------------------------------
# --no-scripts: package:discover runs later, after the code fixes below
# shellcheck disable=SC2086
if ! composer update -W --no-interaction --no-scripts $NOBLOCK; then
  echo
  warn "Composer could not resolve the dependencies. Read the 'Problem 1, Problem 2...' lines above."
  echo "  Also useful:  composer why-not laravel/framework ^$TARGET.0"
  echo "  Bump or remove the blocking packages in composer.json, then resume with:"
  echo "    bash upgrade-laravel.sh $TARGET --continue"
  echo "  (Undo everything with: git checkout composer.json composer.lock)"
  exit 1
fi

# ---------------------------------------------------------------------------
say "Applying automatic code fixes"
# ---------------------------------------------------------------------------
case "$TARGET" in
  6)
    # The Input facade was removed: use Request instead
    replace_all 'use Illuminate\Support\Facades\Input;' 'use Illuminate\Support\Facades\Request;'
    replace_all '\Illuminate\Support\Facades\Input::' '\Illuminate\Support\Facades\Request::'
    replace_all 'Input::get(' 'Request::input('
    for m in all has only except file hasFile; do replace_all "Input::$m(" "Request::$m("; done
    if [ -f config/app.php ] && grep -q "'Input'" config/app.php; then
      perl -ni -e "print unless /^\s*'Input'\s*=>/" config/app.php
      echo "  edited config/app.php (removed the Input alias)"
    fi
    replace_all 'Lang::getFromJson(' 'Lang::get('
    ;;
  7)
    # Symfony 5: the exception handler receives Throwable instead of Exception
    H=app/Exceptions/Handler.php
    if [ -f "$H" ] && grep -qE 'function (report|render|shouldReport|renderForConsole)\(.*Exception \$' "$H"; then
      perl -0pi -e 's/(function\s+(?:report|render|shouldReport|renderForConsole)\s*\([^)]*?)\\?\bException(\s+\$)/$1Throwable$2/g' "$H"
      if ! grep -q '^use Throwable;' "$H"; then
        if grep -q '^use Exception;' "$H"; then perl -pi -e 's/^use Exception;$/use Exception;\nuse Throwable;/' "$H"
        else perl -0pi -e 's/(namespace App\\Exceptions;\n)/$1\nuse Throwable;/' "$H"; fi
      fi
      echo "  edited $H (Exception -> Throwable)"
    fi
    ;;
  8)
    # Laravel 8 paginator defaults to Tailwind; keep Bootstrap-styled pagination links
    P=app/Providers/AppServiceProvider.php
    if [ -f "$P" ] && ! grep -q 'useBootstrap' "$P" && grep -rqi 'bootstrap' package.json resources/views 2>/dev/null; then
      perl -0pi -e 's/(public\s+function\s+boot\s*\(\s*\)\s*(?::\s*void\s*)?\{)/$1\n        \\Illuminate\\Pagination\\Paginator::useBootstrap();\n/' "$P"
      echo "  edited $P (Paginator::useBootstrap)"
    fi
    replace_all 'public function retryAfter(' 'public function backoff('
    replace_all 'public $retryAfter' 'public $backoff'
    replace_all 'public function timeoutAt(' 'public function retryUntil('
    ;;
  9)
    replace_all '\Fruitcake\Cors\HandleCors::class' '\Illuminate\Http\Middleware\HandleCors::class'
    replace_all 'use Fideloper\Proxy\TrustProxies as Middleware;' 'use Illuminate\Http\Middleware\TrustProxies as Middleware;'
    replace_all 'Request::HEADER_X_FORWARDED_ALL' \
'Request::HEADER_X_FORWARDED_FOR |
        Request::HEADER_X_FORWARDED_HOST |
        Request::HEADER_X_FORWARDED_PORT |
        Request::HEADER_X_FORWARDED_PROTO |
        Request::HEADER_X_FORWARDED_AWS_ELB'
    replace_all '->withSwiftMessage(' '->withSymfonyMessage('
    ;;
  10)
    replace_all 'dispatchNow(' 'dispatchSync('
    replace_all 'dispatch_now(' 'dispatch_sync('
    replace_all 'protected $routeMiddleware' 'protected $middlewareAliases'
    if [ -f phpunit.xml ]; then vendor/bin/phpunit --migrate-configuration || true; fi
    ;;
  11|12)
    if [ -f phpunit.xml ]; then vendor/bin/phpunit --migrate-configuration || true; fi
    ;;
esac

say "Rebuilding autoload and package discovery"
composer dump-autoload --no-interaction \
  || warn "package:discover failed. Read the error above (often a service provider or config file), fix it, then run: composer dump-autoload"

# ---------------------------------------------------------------------------
# Rector: installed in /tmp so it never touches your composer.json
# ---------------------------------------------------------------------------
if [ "$RECTOR" = 1 ]; then
  SET="LARAVEL_${TARGET}0"
  say "Running Rector ($SET rules)"
  RT=/tmp/rector-tools-php$PHPV
  if [ ! -x "$RT/vendor/bin/rector" ]; then
    mkdir -p "$RT"
    [ -f "$RT/composer.json" ] || echo '{}' > "$RT/composer.json"
    composer --working-dir="$RT" require --no-interaction -q rector/rector driftingly/rector-laravel \
      || { warn "Could not install Rector for PHP $PHPV; skipping it. The manual checks below still apply."; RECTOR=0; }
  fi
  if [ "$RECTOR" = 1 ]; then
    cat > /tmp/rector-step.php <<PHP
<?php
use Rector\Config\RectorConfig;
use RectorLaravel\Set\LaravelSetList;
return RectorConfig::configure()
    ->withPaths(array_values(array_filter([
        getcwd().'/app', getcwd().'/config', getcwd().'/database',
        getcwd().'/routes', getcwd().'/tests',
    ], 'is_dir')))
    ->withSets([LaravelSetList::$SET]);
PHP
    "$RT/vendor/bin/rector" process --config=/tmp/rector-step.php --autoload-file=vendor/autoload.php --no-progress-bar \
      || warn "Rector reported problems. Check the output above; rerun with --no-rector to skip it."
  fi
fi

say "Clearing caches"
php artisan optimize:clear || warn "artisan failed, read the error above (often a config or provider change)."

# ---------------------------------------------------------------------------
say "Check these by hand (search results from your code)"
# ---------------------------------------------------------------------------
check() { local label="$1"; shift; local hits
  # shellcheck disable=SC2086
  hits=$(grep -rnE --include='*.php' "$@" $CODE_DIRS 2>/dev/null || true)
  if [ -n "$hits" ]; then warn "$label"; echo "$hits" | head -20 | sed 's/^/      /'; fi; }

case "$TARGET" in
  6)
    check "str_*/array_* helpers still work through laravel/helpers; switch to Str::/Arr:: when convenient" '\b(str_(contains|slug|random|limit|replace_first|start|finish|plural|singular|snake|camel|is)|array_(get|has|only|except|pluck|first|last|where|wrap|sort|add|forget|pull))\('
    check "Input facade still used (replace with Request)" '\bInput::'
    check "String primary keys now need: protected \$keyType = 'string';" 'public \$incrementing *= *false'
    check "Redis: Laravel 6 defaults to phpredis. If you use predis, set REDIS_CLIENT=predis in .env" "'client' *=>"
    ;;
  7)
    check "Exception handler: confirm report()/render() now take Throwable" 'function (report|render)\(.*Exception \$'
    check "Dates in JSON output are now ISO-8601 UTC (2019-12-02T20:01:00.283041Z). Add serializeDate() to models if your JS expects the old format" 'response\(\)->json|->toJson\('
    check "Mail config: MAIL_DRIVER became MAIL_MAILER. The old config still works" "env\('MAIL_DRIVER'"
    ;;
  8)
    check "Old-style factories run through laravel/legacy-factories; convert to class factories later" '\$factory->define'
    check "Queue jobs: retryAfter/timeoutAt were renamed to backoff/retryUntil" 'retryAfter|timeoutAt'
    ;;
  9)
    check "SwiftMailer code (now Symfony Mailer; method signatures changed)" 'Swift_|withSymfonyMessage'
    check "Flysystem: Storage calls no longer throw on failure by default"   "'throw' =>|Storage::.*->(put|write)\("
    check "Custom Flysystem adapters/drivers need rewriting for Flysystem 3" 'League\\Flysystem\\(Adapter|AdapterInterface)'
    check "Lang folder moved: resources/lang -> lang (optional)" 'resource_path\(.lang'
    ;;
  10)
    check "\$dates property removed: move to \$casts as 'datetime'" 'protected \$dates'
    check "DB::raw() can no longer be cast to string"              '\(string\) *DB::raw|DB::raw\([^)]*\) *\.'
    check "Redirect::home() removed"                               'Redirect::home'
    check "MocksApplicationServices removed (use Event::fake / Bus::fake)" 'expectsEvents|expectsJobs|MocksApplicationServices'
    ;;
  11)
    check "Carbon 3: diffIn* methods now return float and can be negative" 'diffIn(Days|Hours|Minutes|Seconds|Months|Years)'
    check "Doctrine DBAL removed: ->change() must repeat all column modifiers" '->change\(\)'
    check "Doctrine schema methods removed (getDoctrineSchemaManager etc.)"    'getDoctrine'
    ;;
  12)
    if grep -q '"nesbot/carbon": *"[^"]*2' composer.json; then warn "Carbon 2 is no longer supported: remove or bump nesbot/carbon in composer.json"; fi
    ;;
esac

say "Done: Laravel $TARGET packages installed."
php artisan --version || true
NEXT=$((TARGET+1))
NOTE=""
case "$NEXT" in
  9)  NOTE="     Laravel 9 needs PHP 8.2: exit, then run it in:  docker compose exec -u www-data php82 bash" ;;
  11) NOTE="     Laravel 11 needs PHP 8.4: exit, then run it in:  docker compose exec -u www-data php84 bash" ;;
esac
cat <<TXT

Next:
  1. git diff                       # review every change
  2. php artisan test               # or vendor/bin/phpunit
  3. open the app (php74: :8074, php82: :8082, php84: :8084 on localhost) and click through login, forms, reports, Excel exports, DataTables
  4. git add -A && git commit -m "Upgrade to Laravel $TARGET"
  5. then run: bash upgrade-laravel.sh $NEXT
$NOTE
Official guide for this step: https://laravel.com/docs/$TARGET.x/upgrade
TXT
