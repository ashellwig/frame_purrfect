#!/usr/bin/env bash
# Exercise the leaderboard migration against a throwaway Postgres.
#
# This deliberately does NOT use `supabase start`: it needs nothing but Docker,
# runs in about thirty seconds, and touches neither the local stack nor the
# hosted project. 01_stub.sql stands in for the handful of things Supabase
# provides (the auth schema, auth.uid(), the anon/authenticated roles), which is
# all the migration actually depends on.
#
# Usage: supabase/tests/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cp "$HERE/01_stub.sql" "$WORK/01_stub.sql"
cat "$HERE"/../migrations/*.sql > "$WORK/02_migration.sql"
cp "$HERE/02_test.sql" "$WORK/03_test.sql"

docker run --rm -e POSTGRES_PASSWORD=throwaway -v "$WORK":/sql:ro postgres:17 bash -c '
  docker-entrypoint.sh postgres >/tmp/pg.log 2>&1 &
  for _ in $(seq 1 60); do pg_isready -q -U postgres -h 127.0.0.1 && break; sleep 1; done
  psql -q -v ON_ERROR_STOP=1 -U postgres -h 127.0.0.1 -f /sql/01_stub.sql >/dev/null 2>&1 \
    || { echo "STUB FAILED"; exit 1; }
  psql -q -v ON_ERROR_STOP=1 -U postgres -h 127.0.0.1 -f /sql/02_migration.sql \
    && echo "MIGRATION OK" || { echo "MIGRATION FAILED"; exit 1; }
  psql -q -U postgres -h 127.0.0.1 -f /sql/03_test.sql 2>&1
' 2>&1 | grep -oE '(MIGRATION OK|MIGRATION FAILED|STUB FAILED|(pass|FAIL) .*)'

echo
echo "Any line above starting FAIL is a real failure; grep the output for it."
