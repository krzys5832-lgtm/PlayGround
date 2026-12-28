#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
if [[ ! "$PORT" =~ ^[0-9]+$ ]] || (( PORT < 1 || PORT > 65535 )); then
  echo "PORT must be an integer from 1 to 65535." >&2
  exit 1
fi
DIST_DIR="$PROJECT_DIR/dist"

# Install only when this project declares dependencies; this static game has none.
if [[ -f "$PROJECT_DIR/package.json" ]]; then
  needs_install="$(/usr/bin/time -p node -e 'const p=require(process.argv[1]); process.stdout.write(String(Object.keys({...p.dependencies,...p.devDependencies,...p.optionalDependencies}).length>0))' "$PROJECT_DIR/package.json")"
  if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
    /usr/bin/time -p npm ci --no-audit --no-fund
  elif [[ "$needs_install" == true ]]; then
    /usr/bin/time -p npm install --no-audit --no-fund
  fi
  has_build="$(/usr/bin/time -p node -e 'const p=require(process.argv[1]); process.stdout.write(String(Boolean(p.scripts?.build)))' "$PROJECT_DIR/package.json")"
else
  has_build=false
fi

if [[ "$has_build" == true ]]; then
  /usr/bin/time -p npm run build
fi

# Use a project's generated static build when available; otherwise stage its static entry and assets.
if [[ "$has_build" == true && -f "$PROJECT_DIR/dist/index.html" ]]; then
  :
else
  /usr/bin/time -p mkdir -p "$DIST_DIR"
  /usr/bin/time -p cp "$PROJECT_DIR/index.html" "$DIST_DIR/index.html"
  if [[ -d "$PROJECT_DIR/app" ]]; then
    /usr/bin/time -p mkdir -p "$DIST_DIR/app"
    /usr/bin/time -p cp -a "$PROJECT_DIR/app/." "$DIST_DIR/app/"
  fi
fi

if [[ ! -f "$DIST_DIR/index.html" ]]; then
  echo "Static build output is missing index.html: $DIST_DIR" >&2
  exit 1
fi

WEB_META_DIR="${OPENCODE_WEB_DIR:-${RUNNER_TEMP:-/home/runner/work/_temp}/omgithub-web}"
/usr/bin/time -p mkdir -p "$WEB_META_DIR"
/usr/bin/time -p node -e 'const fs=require("node:fs"); const path=require("node:path"); const [meta,project,directory]=process.argv.slice(1); fs.writeFileSync(path.join(meta,"deployment-output.json"),JSON.stringify({project,directory},null,2)+"\n")' "$WEB_META_DIR" "$PROJECT_DIR" "$DIST_DIR"

# Keep the server in the foreground so the controller can supervise it.
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$DIST_DIR"
