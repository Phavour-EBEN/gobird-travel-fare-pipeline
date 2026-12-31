#!/usr/bin/env bash
# Make one web page that explains every table, column and figure, to give to
# Rafiq's analyst (ADR-026). It opens in any browser, without Docker.
#
#   bash scripts/make_docs.sh
#
# Make a new one whenever the dbt project changes. Airflow must be running.

set -euo pipefail
cd "$(dirname "$0")/.."

docker compose exec -T airflow-scheduler bash -c \
  'cd /opt/airflow/dbt && dbt --quiet docs generate --static --target-path target/docs --no-use-colors'

# The page leaves this computer, so stop if it holds a secret or has gaps.
docker compose exec -T airflow-scheduler python - <<'EOF'
import json
import os
import sys
from pathlib import Path

docs = Path("/opt/airflow/dbt/target/docs")
page = (docs / "static_index.html").read_text(encoding="utf-8")
manifest = json.loads((docs / "manifest.json").read_text(encoding="utf-8"))
catalog = json.loads((docs / "catalog.json").read_text(encoding="utf-8"))
described = {**manifest["nodes"], **manifest["sources"]}
problems = []

for name, value in os.environ.items():
    is_secret = any(word in name.upper() for word in ("PASSWORD", "SECRET", "KEY", "TOKEN", "CONN"))
    if is_secret and len(value) >= 4 and value in page:
        problems.append(f"the page holds the value of {name}")

for table_id, table in {**catalog["nodes"], **catalog["sources"]}.items():
    node = described[table_id]
    explained = {name.lower() for name, column in node["columns"].items() if column["description"]}
    if not node["description"]:
        problems.append(f"{node['schema']}.{node['name']} has no description")
    problems += [f"{node['schema']}.{node['name']}.{column} has no description"
                 for column in table["columns"] if column.lower() not in explained]

if problems:
    sys.exit("No page was made:\n  " + "\n  ".join(problems))
EOF

mkdir -p docs
page="docs/gobird_docs_$(date +%F).html"
cp dbt/target/docs/static_index.html "$page"
echo "Made $page"
