# Improvement beyond the brief: a table that says whether the figures are up to date

## The problem it solves

When something stops the pipeline, Rafiq keeps the last good figures. That is what we want, but old figures look exactly like new ones. Nothing about them says "these are from yesterday".

We noticed this in a drill. We stopped the pipeline by force, and every figure stayed correct, but nobody looking at them could have known that they were getting old.

The alert emails do not solve this. They say what broke when it breaks. Somebody who opens the figures later may not have seen the email.

## What I built

One small table, `mart.how_up_to_date`, with one row for each consolidator. This is what it really showed just after midnight in Dhaka on 1 January 2027, when no new file had arrived for two days:

| supplier | status | figures updated at | last file received at | last booking date |
|---|---|---|---|---|
| consolidator_a | NO NEW FILE from this supplier for 50 hours | 1 Jan, 00:29 | 29 Dec, 22:35 | 5 Sep 2026 |
| consolidator_b | NO NEW FILE from this supplier for 50 hours | 1 Jan, 00:29 | 29 Dec, 22:35 | 5 Sep 2026 |

The status is one of these:

| Status | What Rafiq can do |
|---|---|
| Up to date | Use the figures |
| NO NEW FILE from this supplier for … hours | Use them, but this consolidator's newest bookings are missing |
| OLD: the figures were last updated … hours ago | Ask before setting prices |

- **It works even when the pipeline is off.** The age is worked out when somebody opens the table. A status saved by the pipeline would keep saying "Up to date" after the pipeline stopped.
- **A rejected file does not count as a new file,** and a run that was stopped by a check does not count as an update. Otherwise a problem would make old figures look fresh. Both cases have an automatic test.
- **Times are in Dhaka time.**

The code is in `dbt/models/marts/how_up_to_date.sql`, and the reasons are in ADR-023.

## What it is worth to Rafiq

Rafiq stopped trusting the numbers after two analysts got two different answers. One morning of old figures that look new could lose that trust again. Now one look answers "are these from today?", without calling anyone.

It also saves time when something is wrong. The table separates "a consolidator sent nothing" from "our pipeline has stopped", and each needs a call to somebody else.

I have not put a value in taka on this, because GoBird has not told us what a wrong price costs.

## What it cost

- **To build:** one query of 59 lines, and two tests. No new service or program.
- **To run:** it stores no data of its own, and opens in about 2 milliseconds.
- **To look after:** the limit for a quiet consolidator is 26 hours, which suits nightly files. It must be changed to 3 while files arrive hourly, and back afterwards.

**What it does not do:**

- Somebody has to look at it. It would be better to show it at the top of whatever screen Rafiq uses.
- It says that the figures are old, but not why. The alert email does that.
- "Up to date" does not mean "correct". Other checks look after that. In a later drill, figures from a file with unreadable dates were still shown as "Up to date", so we added a check that stops such files (ADR-024).
