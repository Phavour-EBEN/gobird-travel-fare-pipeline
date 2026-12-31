# ADR-019: Email each problem once, and again only if it grows or comes back

- **Status:** Accepted
- **Date:** 2026-12-30
- **Decision owner:** Phavour-EBEN, data engineer

## Context

The brief asks for an email when a task fails, when a dbt test fails and when a source is stale. Each email must say what broke, for which file or run, and what to look at first.

The pipeline runs every hour (ADR-014). A rejected file stays in the folder until someone replaces it, so it fails again every hour. One bad file over a weekend would send about 60 identical emails, and people stop reading alerts that repeat.

A dbt warning does not fail its task, so Airflow's own failure emails would never mention it.

## Decision

1. **One task sends every alert.** `send_alerts` runs last, even when other tasks failed. It reads the loader's ledger, dbt's results files and the state of each task.
2. **Each problem is emailed once.** Open problems are kept in the table `ops.problems`. A problem is emailed again only if it affects more rows than before, or comes back after being fixed.
3. **Each rejected file gets its own email.** Test results from the same dbt stage and level share one, because they often have the same cause.
4. **A supplier is reported as quiet after 26 hours, and again after 50.** The files are nightly, so 26 hours means last night's file is missing and 50 means two are. After 50 hours the run is also marked as failed. The figures are still updated.
5. **If `send_alerts` itself fails,** Airflow sends a short email saying so.

## Alternatives considered

### Alternative A: An email from each task when it fails

- **How it would work:** Airflow's `on_failure_callback` is set on every task.
- **Why it is attractive:** it is built into Airflow, and needs almost no code.
- **Why rejected:** it repeats every hour, says nothing about dbt warnings, and can only name the task, not the file or the test.

### Alternative B: Email on every run until the problem is fixed

- **How it would work:** the same alerts task, without the table of open problems.
- **Why it is attractive:** nobody can forget an open problem, and there is no table to keep.
- **Why rejected:** 24 copies a day would hide the next new problem.

### Alternative C: One summary email per run

- **How it would work:** everything wrong in a run goes in one email.
- **Why it is attractive:** there is never more than one email an hour.
- **Why rejected:** a rejected file from B and an unknown city from A need different people and different actions. In one email, the second is easy to miss.

## Consequences

- **What this buys:** every email is news, and says what to do about it.
- **What this costs:** our own code (`plugins/fare_alerts.py`) and one more table to maintain.
- **What it costs the client if I am wrong:** an email that is missed is not sent again, so a problem could stay open unnoticed. The run stays red in Airflow for a failure, but a warning shows only in `ops.problems`.
- **What would make me revisit this:** a problem staying open for days because its one email was missed. A daily reminder of open problems would be the next step.
- **While files arrive hourly:** the limits become 3 and 6 hours, from the day the hourly files start until they are nightly again. One late file is normal, three in a row are not. Changing them earlier would mark every run as failed.

## What this survives

Tested in Airflow with a separate copy of the database:

- **A rejected file, an unknown city and a quiet supplier in one run:** three emails, and the good file's figures were published.
- **The same run again:** the same three problems, and no emails.
- **A corrected file:** the rejected file and the quiet supplier were closed.
- **A final figure broken on purpose:** one email naming the failed test. The figures Rafiq reads did not change.
- **The alerts task failing:** the short backup email arrived.

Tested in the alerts' own tests: a problem that grows, one that comes back, and results left over from an earlier run.

- **Secrets:** the problem emails from the first drill were compared with every password and key in `.env`. None appeared.
- **Not covered:** Airflow itself being down, or the mail server being down. No email can be sent in either case.
