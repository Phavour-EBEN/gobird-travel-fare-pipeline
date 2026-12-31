# ADR-022: Stop the figures when a file's fares are far from the usual

- **Status:** Accepted
- **Date:** 2026-12-31
- **Decision owner:** Phavour-EBEN, data engineer

## Context

In an incident drill we sent a file with the right columns, names and dates, but with fares in paisa instead of taka, so 100 times too big. It passed every check. The average fare rose from 54,812 to 67,652 taka (23%), the run was green, and no email was sent. Our checks proved that no booking was lost or counted twice, but none of them looked at the fares themselves.

## Decision

A dbt test, `file_fares_are_believable`, compares each file's fares with the usual fare for the same two cities and cabin. If the middle fare of a file is more than 5 times the usual, or less than a fifth of it, nothing new is published. Rafiq keeps the last good figures, and an email names the file.

For a file with fewer than 5 fares the limit is 10 times, or a tenth, because one unusual booking weighs more there.

The limits come from the bookings we have:

| Real bookings | Lowest | Highest |
|---|---:|---:|
| One fare, compared with the usual | 0.21 times | 7.53 times |
| Middle fare of 5 bookings in a row | 0.52 times | 2.85 times |
| Middle fare of 150 bookings in a row | 0.85 times | 1.19 times |

They include the holidays, when fares rise by about 80%.

## Alternatives considered

### Alternative A: Publish without that file's fares

- **How it would work:** the fares are left out of the averages, the bookings still count on their routes, and an email is sent.
- **Why it is attractive:** the other supplier's new bookings are not held back.
- **Why rejected:** averages would be published with a whole file missing, and Rafiq could miss that. We already chose late figures over wrong ones (ADR-013).

### Alternative B: Send a warning only

- **How it would work:** the figures are published and an email is sent.
- **Why it is attractive:** a mistaken alarm costs nothing.
- **Why rejected:** Rafiq could set prices from the wrong figures before anyone reads the email.

### Alternative C: A highest and lowest allowed fare

- **How it would work:** for example, stop when any fare is above 1,000,000 taka.
- **Why it is attractive:** it is one simple rule.
- **Why rejected:** a short economy trip in paisa can cost less than a real business fare in taka, so many wrong fares would pass.

## Consequences

- **What this buys:** a file in the wrong currency or unit does not reach Rafiq.
- **What this costs:** both suppliers' figures wait until the file is corrected or withdrawn. The runbook explains both.
- **What it costs the client if I am wrong:** a real price change of more than five times would stop the figures by mistake. The biggest seasonal change so far is less than two times.
- **What would make me revisit this:** a mistaken stop, or a wrong file that passes.

## What this survives

Tested in Airflow with a separate copy of the database:

- **150 fares in paisa:** stopped at 99 times the usual. The published figures did not change, and one email named the file.
- **Three fares in dollars:** stopped at 0.009 times the usual.
- **A corrected file:** it replaced the wrong fares, and the next run published new figures.
- **No corrected file:** the wrong file was taken out with `plugins/withdraw_file.py`, and the next run was green. The command refuses while the file is still in the data folder, because the next run would load it again.
- **The real data:** both files pass.

- **Not covered:** a file where fewer than half the fares are wrong, because the middle fare then looks normal. Also mistakes smaller than five times, such as fares that leave out the tax.
