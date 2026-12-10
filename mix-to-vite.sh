#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# mix-to-vite.sh: convert a Laravel project from Laravel Mix (webpack) to Vite.
#
# Run on YOUR COMPUTER (it needs Node 18+ and npm), from the project root:
#   bash mix-to-vite.sh              # normal run (git tree must be clean)
#   bash mix-to-vite.sh --continue   # skip the clean-git check
#
# Needs Laravel 9.19 or newer (the @vite Blade directive). Run it AFTER
# upgrade-laravel.sh has brought the app to Laravel 10.
#
# What it does:
#   1. Reads webpack.mix.js to find your entry files and output paths
#   2. Removes laravel-mix / webpack packages, installs Vite + the Vue plugin
#      (upgrades Vue 2.6 -> 2.7, which the Vite Vue 2 plugin needs)
#   3. Writes vite.config.mjs and new npm scripts (dev / build / watch / prod)
#   4. Converts require() to import in resources/js (.js and .vue files)
#   5. Renames MIX_ env variables to VITE_ (.env, .env.example, JS code)
#   6. Replaces the mix()/asset() <script>/<link> tags in Blade with @vite
#   7. Fixes Sass "~" imports and, if processCssUrls was false, url() paths
#   8. Deletes webpack.mix.js and the old compiled files in public/
#   9. Runs npm run build and writes vite-migration-report.txt
#
# It does NOT commit. Review with `git diff`, test, then commit yourself.
# ---------------------------------------------------------------------------
set -euo pipefail

CONTINUE="${1:-}"
say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m  ! %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mError: %s\033[0m\n' "$*"; exit 1; }

[ -f artisan ] && [ -f package.json ] || die "Run this from the Laravel project root (next to artisan and package.json)."
[ -f webpack.mix.js ] || die "webpack.mix.js not found. Is this project already on Vite?"
command -v node >/dev/null || die "Node.js is not installed. Install Node 20 LTS and try again."
command -v npm  >/dev/null || die "npm is not installed."
NODE_MAJOR=$(node -p 'process.versions.node.split(".")[0]')
[ "$NODE_MAJOR" -ge 18 ] || die "Node $NODE_MAJOR is too old. Vite needs Node 18 or newer (20 LTS recommended)."

if [ "$CONTINUE" != "--continue" ] && [ -d .git ] && [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  echo "Your git working tree has uncommitted changes. Commit or stash them first,"
  echo "so you can review (and undo) exactly what this script changes."
  exit 1
fi

if [ ! -f vendor/laravel/framework/src/Illuminate/Foundation/Vite.php ]; then
  warn "vendor/ has no Laravel Vite support (needs Laravel 9.19+)."
  warn "Run upgrade-laravel.sh up to Laravel 10 first, or the @vite directive will not work."
  read -r -p "  Continue anyway? [y/N] " ans; [ "${ans:-N}" = "y" ] || exit 1
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# ---------------------------------------------------------------------------
# Node helper: all file analysis and rewriting happens here
# ---------------------------------------------------------------------------
cat > "$TMP/helper.cjs" <<'NODE'
const fs = require('fs');
const path = require('path');
const mode = process.argv[2];
const root = process.cwd();
const rd = f => fs.readFileSync(f, 'utf8');
const exists = f => fs.existsSync(f);

function walk(dir, exts, out = []) {
  if (!exists(dir)) return out;
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) { if (e.name !== 'node_modules') walk(p, exts, out); }
    else if (exts.some(x => e.name.endsWith(x))) out.push(p);
  }
  return out;
}
const rel = p => path.relative(root, p).split(path.sep).join('/');
const stripComments = s => s.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:])\/\/.*$/gm, '$1');

// ---------- analyse webpack.mix.js ----------
function analyse() {
  const raw = rd('webpack.mix.js');
  const src = stripComments(raw);
  const entries = [];
  const re = /\.(js|ts|vue|react|sass|scss|less|css|postCss|styl|stylus)\(\s*(['"`])([^'"`]+)\2\s*,\s*(['"`])([^'"`]+)\4/g;
  let m;
  while ((m = re.exec(src))) {
    const method = m[1], input = m[3], dest = m[5];
    const isCss = !['js', 'ts', 'vue', 'react'].includes(method);
    let out = dest.replace(/\/+$/, '');
    if (!path.extname(out)) out += '/' + path.basename(input).replace(/\.[^.]+$/, isCss ? '.css' : '.js');
    entries.push({ method, input: input.replace(/^\.\//, ''), output: out, url: out.replace(/^public\//, ''), isCss });
  }
  const unsupported = [];
  const known = /\bmix\s*\.\s*(copy|copyDirectory|styles|scripts|combine|babel|minify|extract|autoload|webpackConfig|alias|browserSync|setPublicPath|setResourceRoot|override|purgeCss|react|ts)\b|\.(copy|copyDirectory|styles|scripts|combine|babel|minify|extract|autoload|webpackConfig|alias|browserSync|setPublicPath|setResourceRoot|override)\s*\(/g;
  while ((m = known.exec(src))) unsupported.push((m[1] || m[2]));
  // Vue version
  let vueVersion = null;
  try { vueVersion = JSON.parse(rd('node_modules/vue/package.json')).version; } catch {}
  if (!vueVersion) {
    const pkg = JSON.parse(rd('package.json'));
    const r = (pkg.dependencies || {}).vue || (pkg.devDependencies || {}).vue;
    if (r) vueVersion = r.replace(/^[^\d]*/, '');
  }
  const usesVue = /\.vue\s*\(/.test(src) || !!vueVersion;
  const info = {
    entries,
    processCssUrlsFalse: /processCssUrls\s*:\s*false/.test(src),
    unsupported: [...new Set(unsupported)],
    usesVue,
    vueVersion,
    vueMajor: vueVersion ? parseInt(vueVersion, 10) : null,
  };
  fs.writeFileSync(process.argv[3], JSON.stringify(info, null, 2));
  console.log(JSON.stringify(info, null, 2));
}

// ---------- JS: require() -> import ----------
function identFor(spec, used) {
  let base = spec.split('/').filter(Boolean).pop().replace(/\.(vue|js|mjs|cjs|ts)$/, '');
  base = base.replace(/[^A-Za-z0-9_$]+(.)?/g, (_, c) => (c ? c.toUpperCase() : ''));
  if (!/^[A-Za-z_$]/.test(base)) base = '_' + base;
  if (!spec.endsWith('.vue')) base = '__' + base;
  let name = base, i = 2;
  while (used.has(name)) name = base + i++;
  used.add(name);
  return name;
}

function convertJs(code, report, file) {
  const used = new Set(code.replace(/require\(\s*(['"])[^'"]+\1\s*\)/g, '').match(/[A-Za-z_$][\w$]*/g) || []);
  const hoisted = [];
  const byKey = new Map();
  const lines = code.split('\n');
  let changed = false;
  let inBlock = false;
  for (let i = 0; i < lines.length; i++) {
    let line = lines[i];
    const t = line.trim();
    if (inBlock) { if (t.includes('*/')) inBlock = false; continue; }
    if (t.startsWith('/*')) { if (!t.includes('*/')) inBlock = true; continue; }
    if (t.startsWith('//') || t.startsWith('*')) continue;

    // side-effect require on its own line:  require('./bootstrap');
    const side = line.match(/^(\s*)require\(\s*(['"])([^'"]+)\2\s*\)\s*;?\s*$/);
    if (side) {
      hoisted.push(`import '${side[3]}';`);
      lines[i] = side[1] + `// moved to the top as: import '${side[3]}';`;
      changed = true;
      continue;
    }
    // any other require('x') / require('x').default inside an expression
    const re = /require\(\s*(['"])([^'"]+)\1\s*\)(\.default)?/g;
    if (re.test(line)) {
      line = line.replace(re, (_, q, spec) => {
        if (!byKey.has(spec)) {
          const id = identFor(spec, used);
          byKey.set(spec, id);
          hoisted.push(`import ${id} from '${spec}';`);
        }
        return byKey.get(spec);
      });
      lines[i] = line;
      changed = true;
    }
    if (/require\.context\s*\(/.test(line)) report.manual.push(`${file}: require.context() is webpack-only. Replace with import.meta.glob('./components/**/*.vue', { eager: true }) (see report notes).`);
    if (/\bmodule\.exports\b/.test(line)) report.manual.push(`${file}: uses module.exports. Change to "export default ...".`);
  }
  let out = lines.join('\n');
  if (/process\.env\.MIX_/.test(out)) { out = out.replace(/process\.env\.MIX_/g, 'import.meta.env.VITE_'); changed = true; }
  if (/process\.env\.(?!NODE_ENV)/.test(out)) report.manual.push(`${file}: uses process.env.* (not available in Vite). Use import.meta.env.VITE_*.`);
  if (hoisted.length) {
    const uniq = [...new Set(hoisted)];
    const ls = out.split('\n');
    let at = 0;
    for (let i = 0; i < ls.length; i++) if (/^import\s/.test(ls[i])) at = i + 1;
    if (at === 0 && ls[0].trim() === '') at = 1;   // keep the line break after <script>
    ls.splice(at, 0, ...uniq, ...(at <= 1 ? [''] : []));
    out = ls.join('\n');
  }
  return { out, changed };
}

function convertJsFiles(report) {
  for (const f of walk('resources/js', ['.js', '.vue', '.mjs'])) {
    const code = rd(f);
    let res;
    if (f.endsWith('.vue')) {
      let changed = false;
      const out = code.replace(/(<script\b[^>]*>)([\s\S]*?)(<\/script>)/g, (all, open, body, close) => {
        if (/\blang=["']ts["']/.test(open) && !/require\(/.test(body)) return all;
        const r = convertJs(body, report, rel(f));
        if (r.changed) changed = true;
        return open + r.out + close;
      });
      res = { out, changed };
    } else {
      res = convertJs(code, report, rel(f));
    }
    if (res.changed) { fs.writeFileSync(f, res.out); report.changed.push(rel(f)); }
    if (/window\.(\$|jQuery)\s*=/.test(code)) report.jquery = true;
  }
}

// ---------- Sass/CSS ----------
// Mix with processCssUrls:false left url() untouched, so paths were relative to
// the compiled CSS in public/<cssDir>. Make them absolute so Vite serves them from public/.
function fixUrls(code, cssDir) {
  return code.replace(/url\(\s*(['"]?)([^'")]+)\1\s*\)/g, (all, q, u) => {
    if (/^(\/|data:|https?:|#|\$|~)|#\{|var\(/.test(u.trim())) return all;
    return `url(${q}${path.posix.normalize('/' + cssDir + '/' + u.trim())}${q})`;
  });
}
function convertStyles(info, report) {
  const cssEntry = info.entries.find(e => e.isCss);
  const cssDir = cssEntry ? path.posix.dirname(cssEntry.url) : 'css';
  for (const f of walk('resources', ['.scss', '.sass', '.css', '.less'])) {
    if (f.startsWith(path.join('resources', 'views'))) continue;
    let code = rd(f), orig = code;
    code = code.replace(/(@import|@use|@forward)(\s+)(['"])~/g, '$1$2$3');
    if (/url\(\s*['"]?~/.test(code)) report.manual.push(`${rel(f)}: url('~...') is webpack-only. Point it to /node_modules path or copy the file into public/.`);
    if (info.processCssUrlsFalse) code = fixUrls(code, cssDir);
    if (code !== orig) { fs.writeFileSync(f, code); report.changed.push(rel(f)); }
  }
  // <style> blocks inside .vue files
  if (info.processCssUrlsFalse) for (const f of walk('resources/js', ['.vue'])) {
    const code = rd(f);
    const out = code.replace(/(<style\b[^>]*>)([\s\S]*?)(<\/style>)/g, (a, o, b, c) => o + fixUrls(b, cssDir) + c);
    if (out !== code) { fs.writeFileSync(f, out); report.changed.push(rel(f)); }
  }
}

// ---------- Blade ----------
const esc = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
function convertBlade(info, report) {
  for (const f of walk('resources/views', ['.blade.php', '.php'])) {
    let code = rd(f), orig = code;
    for (const e of info.entries) {
      const u = esc(e.url);
      const ref = `(?:\\{\\{\\s*(?:mix|asset|url|secure_asset)\\(\\s*['"]\\/?${u}(?:\\?[^'"]*)?['"]\\s*\\)\\s*\\}\\}|\\/?${u}(?:\\?[^'"\\s>]*)?)`;
      const tag = e.isCss
        ? new RegExp(`<link\\b[^>]*?["']${ref}["'][^>]*>`, 'g')
        : new RegExp(`<script\\b[^>]*?["']${ref}["'][^>]*>\\s*<\\/script>`, 'g');
      code = code.replace(tag, `@vite('${e.input}')`);
    }
    if (code !== orig) { fs.writeFileSync(f, code); report.changed.push(rel(f)); report.bladeWithVite.push(rel(f)); }
    if (/\bmix\(/.test(code)) report.manual.push(`${rel(f)}: still calls mix(). Replace with @vite('resources/...') or Vite::asset('resources/...').`);
    // inline scripts that run before the (deferred) module bundle
    for (const sm of code.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/g)) {
      if (/\bsrc\s*=|type\s*=\s*["'](module|text\/x-template)/.test(sm[1])) continue;
      if (/\$\(|\$\.|\bjQuery\b|\baxios\b|\bVue\b/.test(sm[2])) { report.inlineScripts.push(rel(f)); break; }
    }
  }
  for (const f of walk('app', ['.php']).concat(walk('config', ['.php']))) {
    if (/\bmix\(\s*['"]/.test(rd(f))) report.manual.push(`${rel(f)}: calls mix(). Replace with Vite::asset('resources/...').`);
  }
}

// ---------- env ----------
function convertEnv(report) {
  for (const f of ['.env', '.env.example', '.env.testing', '.env.production']) {
    if (!exists(f)) continue;
    const code = rd(f);
    const out = code.replace(/^MIX_/gm, 'VITE_').replace(/\$\{MIX_/g, '${VITE_');
    if (out !== code) { fs.writeFileSync(f, out); report.changed.push(f); }
  }
}

// ---------- vite.config.mjs + package.json ----------
function writeConfig(info) {
  const inputs = info.entries.filter(e => ['js', 'ts', 'vue', 'react', 'sass', 'scss', 'less', 'css', 'postCss'].includes(e.method)).map(e => e.input);
  const v2 = info.usesVue && info.vueMajor === 2;
  const v3 = info.usesVue && info.vueMajor !== 2;
  const lines = [
    "import { defineConfig } from 'vite';",
    "import laravel from 'laravel-vite-plugin';",
    v2 ? "import vue from '@vitejs/plugin-vue2';" : v3 ? "import vue from '@vitejs/plugin-vue';" : null,
    "import path from 'node:path';",
    '',
    '// Generated by mix-to-vite.sh from webpack.mix.js',
    'export default defineConfig({',
    '    plugins: [',
    '        laravel({',
    `            input: ${JSON.stringify(inputs, null, 4).replace(/\n/g, '\n            ').replace(/"/g, "'")},`,
    '            refresh: true,',
    '        }),',
    info.usesVue ? [
      '        vue({',
      '            template: {',
      "                // leave absolute paths like <img src=\"/images/logo.png\"> alone (served from public/)",
      v2 ? '                transformAssetUrlsOptions: { includeAbsolute: false },'
         : '                transformAssetUrls: { base: null, includeAbsolute: false },',
      '            },',
      '        }),'].join('\n') : null,
    '    ],',
    '    resolve: {',
    '        alias: {',
    v2 ? "            vue: 'vue/dist/vue.esm.js',            // full build: allows Vue templates inside Blade" : null,
    v3 ? "            vue: 'vue/dist/vue.esm-bundler.js',    // full build: allows Vue templates inside Blade" : null,
    "            '@': path.resolve('resources/js'),",
    '        },',
    "        // Mix let you import './Foo' without the .vue extension; keep that working",
    "        extensions: ['.mjs', '.js', '.ts', '.jsx', '.tsx', '.json', '.vue'],",
    '    },',
    '    css: {',
    '        preprocessorOptions: {',
    '            scss: {',
    '                quietDeps: true,',
    "                silenceDeprecations: ['import', 'global-builtin', 'color-functions'],",
    '            },',
    '        },',
    '    },',
    '});',
    '',
  ].filter(l => l !== null);
  fs.writeFileSync('vite.config.mjs', lines.join('\n'));

  const pkg = JSON.parse(rd('package.json'));
  pkg.scripts = Object.assign({}, pkg.scripts, {
    dev: 'vite',
    build: 'vite build',
    watch: 'vite build --watch',
    prod: 'vite build',
    production: 'vite build',
  });
  for (const k of ['development', 'hot', 'watch-poll']) delete pkg.scripts[k];
  fs.writeFileSync('package.json', JSON.stringify(pkg, null, 2) + '\n');
}

function cleanup(info, report) {
  for (const e of info.entries) {
    if (exists(e.output)) { fs.unlinkSync(e.output); report.deleted.push(e.output); }
    if (exists(e.output + '.map')) fs.unlinkSync(e.output + '.map');
    if (!e.isCss && exists(e.output + '.LICENSE.txt')) fs.unlinkSync(e.output + '.LICENSE.txt');
  }
  for (const f of ['public/mix-manifest.json', 'public/hot', 'webpack.mix.js']) if (exists(f)) { fs.unlinkSync(f); report.deleted.push(f); }
  let gi = exists('.gitignore') ? rd('.gitignore') : '';
  const add = ['/public/build', '/public/hot'].filter(l => !gi.split(/\r?\n/).includes(l));
  if (add.length) { fs.writeFileSync('.gitignore', gi.replace(/\n?$/, '\n') + add.join('\n') + '\n'); report.changed.push('.gitignore'); }
}

function transform() {
  const info = JSON.parse(rd(process.argv[3]));
  const report = { changed: [], deleted: [], manual: [], inlineScripts: [], bladeWithVite: [], jquery: false };
  writeConfig(info);
  convertJsFiles(report);
  convertStyles(info, report);
  convertBlade(info, report);
  convertEnv(report);
  cleanup(info, report);
  if (info.unsupported.length) report.manual.unshift(`webpack.mix.js used: ${info.unsupported.join(', ')}. Vite has no direct equivalent; see notes below.`);
  if (!report.bladeWithVite.length) report.manual.unshift('No <script>/<link> tags for your Mix files were found in resources/views. Add @vite([...inputs]) to your layout <head> yourself.');

  const notes = [];
  notes.push('NOTES');
  notes.push('-----');
  if (info.unsupported.includes('copy') || info.unsupported.includes('copyDirectory'))
    notes.push('* mix.copy()/copyDirectory(): the files Mix copied are already in public/. Keep them there (commit them), or reference resources/ files with Vite::asset().');
  if (info.unsupported.includes('autoload'))
    notes.push("* mix.autoload(): jQuery is no longer injected into every module. Use \"import $ from 'jquery'\" in files that need it, or set window.$ / window.jQuery in bootstrap.js.");
  if (info.unsupported.includes('extract'))
    notes.push('* mix.extract(): Vite splits vendor code automatically. Remove the manifest.js / vendor.js tags from Blade.');
  if (info.unsupported.some(u => ['styles', 'scripts', 'combine', 'babel', 'minify'].includes(u)))
    notes.push('* mix.styles()/scripts()/combine(): import those files from app.js / app.scss instead, or add them to the input list in vite.config.mjs.');
  if (report.jquery)
    notes.push("* jQuery: imports are hoisted to the top of the file, so window.$ is set AFTER all imports run. If an old jQuery plugin needs window.jQuery while loading, move \"window.$ = window.jQuery = $\" into its own file (e.g. resources/js/jquery.js) and import that file first.");
  if (report.manual.some(m => m.includes('require.context')))
    notes.push("* require.context replacement:\n    Object.entries(import.meta.glob('./components/**/*.vue', { eager: true })).forEach(([p, m]) => {\n        Vue.component(p.split('/').pop().replace(/\\.\\w+$/, ''), m.default);   // Vue 3: app.component(...)\n    });");
  if (report.inlineScripts.length)
    notes.push('* Vite loads app.js as type="module", which runs AFTER normal inline <script> tags. Inline scripts that use $, jQuery, axios or Vue directly will fail with "$ is not defined". Wrap their code in:\n    document.addEventListener(\'DOMContentLoaded\', () => { ... });\n  Files to check are listed above.');
  notes.push('* Build warnings like "/images/x.png referenced in ... didn\'t resolve at build time" are expected: those files are served from public/ as before.');
  notes.push('* Dev: run "npm run dev" on your computer and open the app at http://localhost:8080 (APP_URL in .env should match). Pages reload when you edit files.');
  notes.push('* Production: run "npm run build" and deploy the public/build folder (or build on the server).');

  const out = [];
  out.push('MIX -> VITE MIGRATION REPORT', '============================', '');
  out.push(`Vue: ${info.usesVue ? 'v' + (info.vueMajor || '?') : 'not used'}`);
  out.push('Entries: ' + info.entries.map(e => `${e.input} (was ${e.output})`).join(', '), '');
  out.push(`Changed files (${report.changed.length}):`, ...[...new Set(report.changed)].map(f => '  ' + f), '');
  out.push(`Deleted (${report.deleted.length}):`, ...report.deleted.map(f => '  ' + f), '');
  out.push(`CHECK BY HAND (${report.manual.length}):`, ...[...new Set(report.manual)].map(f => '  - ' + f), '');
  out.push(`Blade files with inline scripts that may run too early (${report.inlineScripts.length}):`, ...report.inlineScripts.slice(0, 40).map(f => '  - ' + f), report.inlineScripts.length > 40 ? `  ...and ${report.inlineScripts.length - 40} more` : '', '');
  out.push(...notes, '');
  fs.writeFileSync('vite-migration-report.txt', out.join('\n'));
}

if (mode === 'analyse') analyse();
else if (mode === 'transform') transform();
NODE

# ---------------------------------------------------------------------------
say "Reading webpack.mix.js"
node "$TMP/helper.cjs" analyse "$TMP/info.json"
INFO="$TMP/info.json"
q() { node -p "const i=require('$INFO'); $1"; }

[ "$(q 'i.entries.length')" -gt 0 ] || die "No mix.js()/mix.sass() entries found in webpack.mix.js."
USES_VUE=$(q 'i.usesVue')
VUE_MAJOR=$(q 'i.vueMajor||0')
VUE_VERSION=$(q 'i.vueVersion||""')

# ---------------------------------------------------------------------------
say "Removing Laravel Mix / webpack packages"
# ---------------------------------------------------------------------------
REMOVE=$(node -p "
  const p=require('./package.json'); const all={...p.dependencies,...p.devDependencies};
  ['laravel-mix','sass-loader','resolve-url-loader','vue-loader','vue-template-compiler','webpack','webpack-cli','laravel-mix-vue3','cross-env','browser-sync','browser-sync-webpack-plugin','vue-style-loader','css-loader','style-loader','file-loader','url-loader','babel-loader','postcss-loader']
    .filter(n=>all[n]).join(' ')")
if [ -n "$REMOVE" ]; then echo "  $REMOVE"; npm uninstall $REMOVE --no-audit --no-fund; else echo "  (none found)"; fi

# ---------------------------------------------------------------------------
say "Installing Vite"
# ---------------------------------------------------------------------------
PKGS="vite@^6 laravel-vite-plugin@^1.2 sass@^1.80"
if [ "$USES_VUE" = "true" ]; then
  if [ "$VUE_MAJOR" = "2" ]; then
    PKGS="$PKGS @vitejs/plugin-vue2@^2.3"
    if node -e "const [a,b]='$VUE_VERSION'.split('.').map(Number); process.exit(a===2&&b<7?0:1)"; then
      warn "Vue $VUE_VERSION -> 2.7 (required by the Vite Vue 2 plugin; 2.7 is backward compatible)"
      npm install vue@^2.7.16 --save --no-audit --no-fund
    fi
  else
    PKGS="$PKGS @vitejs/plugin-vue@^5.2"
    if node -e "const [a,b,c]='$VUE_VERSION'.split('.').map(Number); process.exit(a===3&&(b<2||(b===2&&c<25))?0:1)"; then
      npm install vue@^3.4 --save --no-audit --no-fund
    fi
  fi
fi
echo "  $PKGS"
# shellcheck disable=SC2086
npm install -D $PKGS --no-audit --no-fund || {
  warn "npm reported a dependency conflict; retrying with --legacy-peer-deps"
  npm install -D $PKGS --no-audit --no-fund --legacy-peer-deps
}

# ---------------------------------------------------------------------------
say "Rewriting config, JS, Sass, Blade and .env files"
# ---------------------------------------------------------------------------
node "$TMP/helper.cjs" transform "$INFO"

# ---------------------------------------------------------------------------
say "Test build: npm run build"
# ---------------------------------------------------------------------------
if npm run build; then
  BUILD_OK=1
else
  BUILD_OK=0
fi

say "Report (also saved to vite-migration-report.txt)"
sed -n '/CHECK BY HAND/,$p' vite-migration-report.txt

if [ "$BUILD_OK" = 1 ]; then
  say "Done: the project now builds with Vite (output in public/build)."
else
  warn "The Vite build FAILED. Read the error above; the usual causes are listed in the report."
  warn "Fix it, then run: npm run build"
fi
cat <<TXT

Next:
  1. git diff                        # review every change
  2. npm run dev                     # keep it running, then open http://localhost:8080
     (if the page loads without CSS/JS, check APP_URL in .env and that npm run dev is running)
  3. test every page with Vue components, DataTables, forms and modals
  4. npm run build                   # production build, then test again without npm run dev
  5. git add -A && git commit -m "Switch from Laravel Mix to Vite"
  To undo everything:  git checkout . && git clean -fd && npm install
TXT
