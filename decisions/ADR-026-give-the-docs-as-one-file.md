# ADR-026: Give the analyst the documentation as one file

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

Rafiq's analyst must be able to look up what each table and column means, and follow each figure back to the suppliers' files. dbt can build this as a web page from our project. The pipeline runs on one computer, and the analyst works on another.

## Decision

We give the analyst one HTML file, made with `scripts/make_docs.sh`. It opens in any browser, without a login or an internet connection. We make a new one whenever the dbt project changes, and its name shows the day it was made.

The script makes no page if a table or column has no description, or if the page holds a password or key.

## Alternatives considered

### Alternative A: A web page that is always on

- **How it would work:** one more service shows the page on this computer, and each pipeline run refreshes it.
- **Why it is attractive:** it is never out of date.
- **Why rejected:** the analyst cannot open it from another computer, and it is one more service to keep running. The page changes only when we change the project, not every hour.

### Alternative B: Descriptions written by hand

- **How it would work:** a document lists the tables and explains the figures.
- **Why it is attractive:** we could write exactly what the analyst needs.
- **Why rejected:** nobody would notice when it no longer matches the pipeline. dbt builds the map from the code itself.

## Consequences

- **What this buys:** the analyst can answer "where does this figure come from?" without asking us.
- **What this costs:** somebody must make and send a new file after a change. The file is not kept in Git, because it can always be made again.
- **What it costs the client if I am wrong:** the analyst could read an old copy and misunderstand a changed column. The figures themselves are not affected.
- **What would make me revisit this:** several readers, or a server that they can all reach. A page that is always on would then be better.

## What this survives

- **The path from file to figure:** every final table leads back to both suppliers' files.
- **A missing description:** the script stopped and named the column.
- **A password in the page:** the script stopped and named the setting, without printing the password.
- **No internet connection:** the page loads nothing from outside.

- **Not covered:** the page shows our code and the name of the database user, so it is meant for Rafiq's team, not for the public. The script cannot tell whether a description is still true.
