---
name: daily-digest
description: Summarize what's new in the feeds the person follows in Reader, their RSS and feed reader app. Use when they mention Reader, their feeds, subscriptions or followed sites and ask to catch up, for a digest, for what's new or unread, or to summarize recent content about a topic, feed or person. Not for general news questions that don't involve their feeds.
---

# Daily Digest

Reader collects content (posts, news, videos and podcast episodes) from the feeds the person follows. A digest summarizes recent content so they can decide what to read.

## Gathering content

1. Use **Get Recent Content** to fetch what was published recently.
   - For a calendar period, set Since instead of Hours: "today" or "this morning" is midnight today, "since yesterday" is midnight yesterday, and "this week" is the start of the current week. Since can go back at most 31 days.
   - For a rolling period ("the last few hours", "lately"), use Hours. With no period given, use the default of 24 hours.
   - When they name a topic, company or person ("about Apple"), pass it as the keyword. Keywords match the start of words in titles, authors, summaries and transcripts.
   - Pass the keyword in the language the content is likely written in. If it could appear in more than one language or script (Apple and アップル), run Get Recent Content once for each and merge the results.
   - When they name a feed or site, pass it as the feed.
   - Turn on Unread Only for "catch me up" or "what haven't I read", and whenever they don't ask to include content they've already read.
2. If a keyword returns nothing, try **Search Content** with the same keyword before saying nothing was found, and say that those results may be older.
3. To find themes when the person doesn't give a topic, use **Get Topics & People** and group content by the top results.
4. For the two or three items that matter most, use **Get Content Text** to read the full text instead of relying on the title and summary alone.

## Writing the digest

- Lead with the overall picture in one or two sentences, then group items by theme.
- For each item give the title, the feed it came from, and a one-sentence summary. Never invent details that aren't in the content.
- Keep it short: about 5 to 8 items unless the person asks for more.
- Say "content" or name the kind of item (post, video, episode). Don't call everything an article.
- Answer in the language the person is using, even if the content is in another language.

## Follow-ups

- "Open that one": use **Open Content** with the item.
- "Save that for later" or "bookmark it": use **Add to Bookmarks**.
- Use **Refresh Feeds** only when they ask to refresh or check for new content, then fetch again. If nothing recent comes back, say so and offer to refresh rather than refreshing on your own.

## Example

Request: "Summarize today's content about Apple."

1. Get Recent Content with keyword "Apple", Since set to midnight today and Unread Only on.
2. Get Content Text for the most substantial two or three results.
3. Reply with a two-sentence overview, then a short list: title, feed, one-line summary.
