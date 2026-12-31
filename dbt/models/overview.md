{% docs __overview__ %}

# GoBird Travel: where each figure comes from

This page explains every table and column behind the fare figures, and shows how each figure is built from the two suppliers' files. It holds descriptions and our code, but no bookings.

## Start here

Search for a table by name at the top of the page.

| Question | Table |
|---|---|
| Can I use the figures right now? | `how_up_to_date` |
| What is the average fare for each airline? | `average_fare_by_airline` |
| Which routes are the most popular? | `popular_routes` |
| How do fares change with holidays and months? | `fares_by_season` |
| What was an airline's fare on a certain day? | `airline_fares_by_day` |

## See where a figure comes from

1. Open one of the tables above.
2. Click the round button in the bottom right corner. A small map opens, and the button in its corner makes it bigger.
3. Follow the arrows to the left. They end at the suppliers' files, `fares_consolidator_a` and `fares_consolidator_b`.

## The steps in between

| Step | What it holds |
|---|---|
| `raw` | The suppliers' files, exactly as they arrived |
| `staging` | The same rows, with both suppliers' columns in one shape |
| `intermediate` | Repeated bookings, unclear dates and missing values settled |
| `mart` | The final figures |
| `reference` | Our own lists: airlines, airports, city spellings and holiday dates |
| `history` | Earlier versions of those lists |

## Good to know

- **Consolidator A and B** are the two suppliers. B is FlyAsia.
- **Fares are in taka.** Fares in dollars and negative fares are left out of the averages.
- **A booking that both suppliers sent counts once** when they are added together.
- **An empty value means that we do not know.** We never guess.
- **This file is a copy.** Its name shows the day it was made.

{% enddocs %}
