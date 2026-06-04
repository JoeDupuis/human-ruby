# MTurk HIT description

Worker-facing copy for the Amazon Mechanical Turk task posting (read **before**
accepting). The "what / why" lives here; the in-workbook Overview sheet goes
straight to how to work. Direction: **Warm Host** (chosen from the copy
competition). Keep every factual promise — pay fairness and "paid even on a
snag" are the trust anchors.

This copy is wired into the live generator: [lib/mturk_hit.rb](../lib/mturk_hit.rb)
(`MTurkHit.content`) renders it as the `crowd-form` posted to MTurk. Edit the
prose there — this doc mirrors it for reference.

Replace `REPLACE_INTRO` with the real YouTube overview video before posting
(`MTurkHit::VIDEO_URL` in [lib/mturk_hit.rb](../lib/mturk_hit.rb)). It is the
same clip the workbook's Overview sheet links as "watch this first".

---

Hi, I'm Joé. This is for a conference talk where I have real people run a
computer program by hand — you're standing in for the computer. No coding, no
special skills, and I worked hard to keep the steps simple.

▶ Watch the short overview video first — it shows exactly how the task works:
https://www.youtube.com/watch?v=REPLACE_INTRO

How it works:
1. Accept the HIT, then open the spreadsheet.
2. Work the steps one at a time. The Overview page shows you the loop — the
   short video above walks you through it.
3. When the sheet says you're done, come back here and submit.

I've priced these to respect your time: a first-timer watching the video and
going slow still clears minimum wage. Go faster or do a repeat and you'll earn
a good bit more.

At the end there's a quick form: did you reach the finish, or did you hit a
snag? Either way, you get paid — a snag is on me, not you. If something broke, a
one-line note helps me fix it.
