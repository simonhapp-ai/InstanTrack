#!/bin/sh
# Xcode Cloud (builds straight from git): writes Config/Local.xcconfig from the workflow's
# environment variables, so the app talks to Supabase and is signed with the team – without
# these values living in git.
#
# Xcode Cloud → Workflow → Environment → Environment Variables:
#   SUPABASE_URL                  https://<project-ref>.supabase.co
#   SUPABASE_PUBLISHABLE_KEY      sb_publishable_… (mark as secret; NEVER the sb_secret_/service-role key)
#   INSTANTRACK_DEVELOPMENT_TEAM  your Apple team ID
# Without them the build still works and the app runs in local demo mode.
set -eu

cd "${CI_PRIMARY_REPOSITORY_PATH:-$(dirname "$0")/..}"

if [ -f Config/Local.xcconfig ]; then
  echo "Config/Local.xcconfig exists – kept."
  exit 0
fi

case "${SUPABASE_PUBLISHABLE_KEY:-}" in
  sb_secret_*)
    echo "error: SUPABASE_PUBLISHABLE_KEY holds a secret key – it would end up in the app. Use the publishable key." >&2
    exit 1
    ;;
esac

url="${SUPABASE_URL:-}"
# "//" starts a comment in xcconfig files – hence the $() trick (see Config/Local.xcconfig.example).
url_escaped=$(printf '%s' "$url" | sed 's#://#:/$()/#')

cat > Config/Local.xcconfig <<EOF
SUPABASE_URL = ${url_escaped}
SUPABASE_PUBLISHABLE_KEY = ${SUPABASE_PUBLISHABLE_KEY:-}
INSTANTRACK_DEVELOPMENT_TEAM = ${INSTANTRACK_DEVELOPMENT_TEAM:-}
EOF

if [ -n "$url" ] && [ -n "${SUPABASE_PUBLISHABLE_KEY:-}" ]; then
  echo "Config/Local.xcconfig written – Supabase configured."
else
  echo "Config/Local.xcconfig written – no Supabase values, the app runs in demo mode."
fi
[ -n "${INSTANTRACK_DEVELOPMENT_TEAM:-}" ] || echo "warning: INSTANTRACK_DEVELOPMENT_TEAM is empty – signing for an archive will fail."
