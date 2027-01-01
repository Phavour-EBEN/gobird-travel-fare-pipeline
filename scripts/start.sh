#!/usr/bin/env bash
# Set up and start the whole pipeline with one command (ADR-029).
#
#   bash scripts/start.sh
#
# Before: start Docker, and put both supplier files in data/.
# Safe to run again: it never changes an existing .env and never deletes data.

set -euo pipefail
cd "$(dirname "$0")/.."

say()  { printf '\n==> %s\n' "$*"; }
stop() { printf '\nStopped: %s\n' "$*" >&2; exit 1; }

# Letters and digits only, because the password becomes part of a database address.
random_text() { head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n'; }
random_key()  { head -c 32 /dev/urandom | base64 | tr '+/' '-_'; }

# Ask the gobird database, or the one named second, and get plain text back.
ask() {
  docker compose exec -T postgres sh -c 'psql -v ON_ERROR_STOP=1 -tA -U "$POSTGRES_USER" -d "${2:-$POSTGRES_DB}" -c "$1"' sh "$@"
}

say "Checking Docker and the supplier files"
docker info >/dev/null 2>&1 || stop "Docker is not running. Start Docker Desktop, then run this again."
for supplier in a b; do
  compgen -G "data/fares_consolidator_$supplier*.csv" >/dev/null ||
    stop "no file from supplier $supplier. Put it in data/, with a name that starts with fares_consolidator_$supplier."
done

if [ -f .env ]; then
  say "Using the .env that is already here"
else
  # The database keeps the password it was created with, so a new one would not open it.
  volume=$(POSTGRES_PASSWORD=x AIRFLOW_ADMIN_PASSWORD=x AIRFLOW_FERNET_KEY=x AIRFLOW_JWT_SECRET=x \
    AIRFLOW_API_SECRET_KEY=x docker compose config | sed -n 's/^ *name: \(.*_pgdata\)\r*$/\1/p')
  if docker volume inspect "$volume" >/dev/null 2>&1; then
    stop "there is no .env, but a database from an earlier start exists ($volume). Put back the .env that it was made with."
  fi

  say "Creating .env with new random passwords"
  settings=$(tr -d '\r' < .env.example | sed \
    -e "s|^POSTGRES_PASSWORD=\$|&$(random_text)|" \
    -e "s|^AIRFLOW_ADMIN_PASSWORD=\$|&$(random_text)|" \
    -e "s|^AIRFLOW_FERNET_KEY=\$|&$(random_key)|" \
    -e "s|^AIRFLOW_JWT_SECRET=\$|&$(random_key)|" \
    -e "s|^AIRFLOW_API_SECRET_KEY=\$|&$(random_key)|")
  if [ "$(uname -s)" = Linux ]; then  # so the files that Airflow writes are yours
    settings=$(printf '%s\n' "$settings" | sed "s|^AIRFLOW_UID=.*|AIRFLOW_UID=$(id -u)|")
  fi
  (umask 077 && printf '%s\n' "$settings" > .env)
fi

say "Building the image (a few minutes the first time)"
docker compose build --quiet

say "Starting the database and creating our tables"
docker compose up -d --wait postgres
for file in sql/*.sql; do
  docker compose exec -T postgres sh -c 'psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < "$file"
done

say "Starting Airflow (two to five minutes)"
mkdir -p logs
# airflow-init is not named here: it runs first, finishes, and is not waited for as a service.
docker compose up -d --wait --wait-timeout 900 \
  mailpit airflow-apiserver airflow-scheduler airflow-dag-processor airflow-triggerer watchman

say "Switching the pipeline on and asking for a run"
run_id="start_$(date +%Y%m%dT%H%M%S)"
asked=no
for _ in $(seq 12); do  # Airflow may need a moment to find the pipeline
  if answer=$(docker compose exec -T airflow-scheduler airflow dags trigger gobird_fares --run-id "$run_id" 2>&1); then
    asked=yes
    break
  fi
  sleep 10
done
[ "$asked" = yes ] || stop "Airflow did not accept the run. Its last answer was:
$(printf '%s\n' "$answer" | tail -5)"
docker compose exec -T airflow-scheduler airflow dags unpause gobird_fares >/dev/null 2>&1 || true
[ "$(ask "select is_paused from dag where dag_id = 'gobird_fares'" airflow)" = f ] ||
  stop "the pipeline is still switched off. Switch on gobird_fares in Airflow."

say "Waiting for the figures (about three minutes)"
published=""
for _ in $(seq 180); do  # at most 30 minutes
  published=$(ask "select figures_published from ops.finished_runs where run_id = '$run_id'")
  [ -z "$published" ] || break
  printf '.'
  sleep 10
done
echo

airflow_url="http://localhost:$(docker compose port airflow-apiserver 8080 | sed 's/.*://')"
mail_url="http://localhost:$(docker compose port mailpit 8025 | sed 's/.*://')"
[ -n "$published" ] || stop "the run has not finished after 30 minutes. Look at $airflow_url"
[ "$published" = t ] || stop "the run finished, but the figures were not updated. The email at $mail_url says why."

say "The pipeline works, and now runs every hour"
ask "select 'Average fare:  ' || to_char(sum(total_fare) / sum(bookings_with_fare), 'FM999,999,990') || ' taka, from '
            || to_char(sum(bookings_with_fare), 'FM999,999,990') || ' bookings' from mart.airline_fares_by_day"
ask "select 'Top route:     ' || route || ', ' || to_char(bookings, 'FM999,999,990') || ' bookings'
     from mart.popular_routes where popularity_rank = 1"
cat <<EOF

Airflow:       $airflow_url   (the user and password are in .env, as AIRFLOW_ADMIN_...)
Alert emails:  $mail_url
To stop it:    docker compose down   (adding -v also deletes the database)
EOF
