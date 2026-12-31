# Memo to Rafiq

**From:** Phavour-EBEN, data engineer
**Date:** 31 December 2026
**Subject:** Your morning fare figures are ready, and five things only you can confirm

Your three figures now come out the same way every time, from both consolidators together. They cover bookings up to 5 September 2026, the last day in the files we received. The average fare is **54,818 taka**. For the same route and cabin, fares around Eid and the winter holidays are about **80% higher** than on other days.

## What I found

1. **City names were hiding your best route.** The files write Dhaka as "Dhaka", "Dacca" or "DAC". Without matching them, Doha looks like your top route. In fact Riyadh leads, but by only 20 bookings, so treat the two as equal.
2. **Many dates can be read two ways.** 05/06 can be 5 June or 6 May. Always reading the day first would put more than 2,300 trips in the wrong month or day. We settle these dates from other details of the booking. 889 travel dates (1.4%) are still unknown, and we leave them out of the season figures.
3. **Some sales arrive twice.** 160 bookings came from both consolidators under different numbers. Counted twice, they would overstate your bookings by 4% on the days when both send files.

## What I built

| What you asked for | Status | Evidence |
|---|---|---|
| Three figures every morning, without a spreadsheet | Working on a test computer, not yet on GoBird's server | New files are picked up every hour, in three to four minutes |
| Show the trail from file to figure | Done | Every booking keeps its file and line number. Your analyst gets a page that explains each figure |
| Hear about a bad file from the system | Done, but emails go to a test inbox for now | We sent broken files on purpose. The checks we added stop them, and you keep the last good figures |
| Same input, same answer | Done | The same bookings, sent as 2 files or as 146, gave identical figures |

## What I recommend

- **Answer the five questions below.** The first two matter most.
- **Ask your IT team** to move this to GoBird's server and connect your real email address.
- **Before you use the figures, look at the "how up to date" table.** It tells you if they are old.

## What I could not stand behind

1. **Is a fare for one passenger, or for the whole booking?** It looks like one passenger. The averages use it as printed.
2. **Do foreign airlines really sell flights inside Bangladesh for you?** 31% of bookings say so, which is unusual. Without them, those nine airlines would average about 85,000 taka instead of 55,000.
3. **Are our holiday dates yours?** We took them from the days when fares were high. Moving one Eid by two days changed its average by 5%.
4. **What does a negative fare mean, and which dollar rate do you use?** We leave these 245 fares out. The effect is small.
5. **Why is this winter not more expensive?** The 475 trips booked so far are at normal prices. I cannot explain it, so please do not plan on it yet.
