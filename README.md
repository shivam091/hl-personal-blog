# Personal Blog

Rails 8 backend for the blog: serves the blog's content API and pulls in
external data from Google's APIs for an admin dashboard. Full-stack app
(HAML views, Hotwire/Turbo + Stimulus, Tailwind CSS).

## Stack

- Ruby 4.0 ([.ruby-version](.ruby-version)), Rails 8.1
- **Mongoid / MongoDB Atlas** — the only datastore: the blog's one live
  database (credentials `mongodb.blog`), shared with the blog frontend.
  The copies of Mixpanel's, Google's, Bing's and Yandex's data each live on a
  database of their own, and Seznam's on one for smaller services
  (`mongodb.other_services`), so they don't use up the live one's storage. See
  [config/mongoid.yml](config/mongoid.yml). No Active Record, so no Active
  Storage, Action Cable, or Solid Queue/Cache/Cable.
- **Active Job** with the in-process `:async` adapter (see
  [Background jobs](#background-jobs))
- **HAML** instead of ERB (`haml-rails`)
- **Turbo + Stimulus** (Hotwire), importmap, Propshaft — no JS bundler
- **Tailwind CSS v4** via `tailwindcss-rails` (standalone CLI, no Node).
  Styles are utility classes in the views; the entry point is
  [app/assets/tailwind/application.css](app/assets/tailwind/application.css).
  `bin/dev` runs `tailwindcss:watch`, and `assets:precompile` builds it.
- **RSpec** for tests, against a local `mongod`, with DatabaseCleaner
  clearing Mongoid collections between examples

## One-time local setup

Tests need a local MongoDB. Install it with:

```bash
bash script/install_local_services.sh
```

That script needs `sudo` and will prompt for your password. It:
- installs MongoDB 8.0 from the official repo and starts `mongod`

Then:

```bash
bundle install
bin/dev                      # starts the Puma server (needs config/master.key)
```

Get `config/master.key` from the project owner; it's git-ignored and
decrypts the development credentials (see [Configuration](#configuration)).

Mongo collections are schemaless and created lazily on first write, so
there are no migrations. `bin/rails db:mongoid:create_indexes` creates the
indexes models declare; the Docker entrypoint runs it on every deploy.

## Login

Every page except `/up`, the installed app's `/manifest` and `/service-worker`,
and `/webhooks/brevo`, which checks its own token, requires signing in at
`/session/new` in two steps:

1. reCAPTCHA, then the `admin.username` and `admin.password` from the Rails
   credentials. Limited to 10 attempts per 3 minutes.
2. Within 5 minutes, the 6-digit code from an authenticator app
   (`admin.totp_secret`) at `/session/verify`, or, when the phone is lost, one
   of the one-time `admin.recovery_codes` at `/session/recovery`. Each
   page has a box per character and sends itself once the last is filled;
   a pasted code is spread across the boxes. Each code is accepted once.
   Limited to 5 attempts per 3 minutes per IP across both pages, and to 10
   wrong codes per 15 minutes overall, after which
   no code is accepted until the 15 minutes pass
   ([`AdminSecondFactor`](app/models/admin_second_factor.rb)).

Nobody can sign in while the username, password or TOTP secret is blank.
`bin/rails admin:totp_setup` generates a secret and recovery codes to paste in;
`bin/rails admin:recovery_codes` generates only new recovery codes, so the
authenticator app keeps working.
Sessions last 12 hours, and changing the username, password or TOTP secret
signs everyone out. See
[app/controllers/concerns/authentication.rb](app/controllers/concerns/authentication.rb).

## Sitemap pages

The blog's pages (`SitemapPage`, a backend-only collection keyed on URL),
holding only what the sitemap says: URL, last modified and when a page left
it. Each search engine's figures for a page live in its own database,
linked by page: Google's URL inspection and index request, Bing's URL
information and IndexNow's last answer. Pages come from the sitemap and
can't be added or edited; whether one is indexed follows its latest URL
inspection.
**Blog → Sitemap** lists the pages, and on its **Images** tab the images
listed under them (`SitemapImage`), each with its own search, sorting,
columns and CSV export. URL inspection shows every page with Google's
verdict, and lists the pages not inspected yet with an **Inspect URL now**
button.

### Site explorer

**Reports → Site explorer** shows the sitemap's pages as a tree of folders
by URL path, as Bing's Site Explorer does, but with the engines side by
side: a Google column with each page's latest verdict (an error when
Google's fetch failed), and a column each for Bing and Yandex. A folder
shows its URLs by Google status and its clicks and impressions on each
engine over the period. **Show** narrows to an issue, such as dead links, robots.txt, noindex, redirects or another canonical; Bing's
"guidelines issues" is left out, as no engine's API reports it. Bing
gives no index verdict per page, so a column of its own says whether Bing
has crawled each one, read off Bing's crawl date, since Bing answers 0 for
the HTTP code even of pages it has crawled. Two more filters set the engines
against each other: pages Google has indexed that Bing is known not to have
crawled, and pages Bing has crawled that Google hasn't indexed. A page Bing
hasn't been asked about, or refused to answer for, is in neither. Yandex's
column says whether each page is in its search, and two filters set it
against Google's verdict the same way. Picking a page shows what each engine knows of it, with buttons to inspect it again
in Google or Bing. **Export CSV** gives every matching page under the folder.

The tree works like a file explorer: folders open and shut in place, each
with a bar of how much of it Google has indexed and a dot per page for its
Google status. A search box finds a folder or page and opens the folders
above it, one button opens or shuts every folder, and the arrow keys, Home
and End move through it. What's open is remembered for the tab, so picking
a folder or page doesn't fold the tree back up.

### Sitemap sync

[`SitemapSyncService`](app/services/sitemap_sync_service.rb) reads the blog's
sitemap (`/sitemap.xml` at credentials `blog.url`, following a sitemap
index if there is one), creates a sitemap page for each new URL, and updates last modified on
known ones. It never deletes pages that dropped out of the sitemap: it
marks them removed, and clears that if they come back. An empty sitemap
marks nothing, so a broken deploy can't flag every page.

- **At 00:00 UTC daily:** the [daily workflows](#daily-workflows) run
  `bin/rails sitemap_pages:sync_sitemap`.
- **On demand:** **Sync sitemap** on Blog → Sitemap queues
  [`SyncSitemapJob`](app/jobs/sync_sitemap_job.rb) in the web process.

### IndexNow

[`IndexNowSubmitService`](app/services/index_now_submit_service.rb) sends
sitemap pages to [IndexNow](https://www.indexnow.org), which passes them on
to Bing, Yandex, Seznam, Naver and Yep. IndexNow's last answer for each
page (`Bing::IndexNowPage`) keeps when it last accepted the page, so one
changed after that, or refused, is sent again. A page
that left the sitemap is sent once too, as Bing asks to be told of removals
and finds the 404 when it fetches it. The key
is credentials `blog.index_now_key`, and the blog must serve it as
`/<key>.txt`; it's checked before every submission.

- **At 00:00 UTC daily:** after the sitemap sync, the
  [daily workflows](#daily-workflows) run `bin/rails index_now:submit`,
  sending pages new, changed or removed since last accepted.
  `bin/rails 'index_now:submit[2026-12-01]'` sends the pages changed or
  removed on or after a day, and `bin/rails 'index_now:submit[all]'` every
  page still in the sitemap.
- **On demand:** **Bing → IndexNow** lists every page with its status, and
  sends the waiting pages, those changed on or after a day, every page, or
  the ones ticked.

IndexNow asks for changed pages only, so every page is best kept for when
something went wrong.

## Bing Webmaster Tools

The **Bing** menu reads [Bing Webmaster Tools](https://www.bing.com/webmasters)
through its JSON API, with the key from Settings → API access (credentials
`bing.api_key`). The site is `blog.url` with its trailing slash, as Bing
names it, unless `bing.site_url` says otherwise.

### Search performance

**Bing → Search performance** reads like Search Console's: the site's
daily totals (Days), and pages and queries with their average position.
Bing counts pages and queries by the week, and its API gives no country or
device split (see below) and takes no range of days, so every sync copies all the days it
keeps and updates the ones it revised. A week's figures are dated the Friday
after it and cover the Friday before to that Thursday, so those tabs are
charted by week at the least, never by day.

Bing keeps pages and queries apart except for the site's top 10 queries and
pages by impressions over the last 90 days, which it answers one at a time.
For those, the **Queries** tab can be split **By page**, under its Query
column, to pair each query with the pages it brought up, and it charts each
query's clicks and impressions by day and lists its weekly search volume on
all of Bing (India, English). It also spreads the queries' impressions over
their average positions, as Search Console's does. Calls are spaced ten a minute and a run stops when Bing throttles.

- **At 02:47 UTC daily:** the [morning sync](#scheduled-syncs) runs
  `bin/rails bing:sync`, then `bin/rails bing:sync_query_details`.
- **Sundays at 04:37 UTC:** the [weekly sync](#scheduled-syncs) runs
  `bin/rails bing:sync_keywords`, as Bing counts keywords by the week.
- **On demand:** **Sync** on the report queues all three.

The **Countries** and **Devices** tabs are uploaded instead: the country and
device CSV files from Bing Webmaster Tools → Search Performance, either of
them on either tab. They're totals over the range picked before exporting,
with no dates in the file, so every upload is kept but only the last of its
kind is shown, with donuts for devices: export the same range every time. The
graph above them is the whole site's synced daily totals, as on Google's tabs,
and is all that follows the period.

Bing gives the site's days no position, so the graphs on **Days**,
**Countries** and **Devices** take a weekly one from its queries, weighted by
impressions. Every day of a week shows its week's figure. Bing names only some countries and puts the rest under `ww`, kept
as `ZZ` like every other section's and shown as **Other countries**; it counts
in the totals but can't be placed on a map, so the tab has none.

### Crawl and indexing

**Bing → Crawl and indexing** shows Bing's crawl requests, crawl errors,
indexed pages and inbound links day by day, with the pages by Bing's last
response and the ones it couldn't fetch. Each sync adds the new days and
updates the ones Bing still gives, and days Bing has dropped stay here.
Crawl requests and errors add up over the days; indexed pages, inbound
links and the response counts are counts of pages, read off the latest day.

A day's crawl errors link to the addresses that failed. Bing only counts them,
so they come from the blog, whose Cloudflare Worker records each 4xx and 5xx it
gives Bingbot in the Bing database's `bing_crawl_failures`, from the day that
was deployed. The Worker needs that database's `MONGODB_BING_URI` and
`MONGODB_BING_DB`, the same as `mongodb.bing` in the credentials here. Days are
Pacific, as Bing's are. DNS errors, timeouts and anything Cloudflare blocks
before the Worker aren't recorded, so the list can differ from Bing's count.

- **At 02:47 UTC daily:** the [morning sync](#scheduled-syncs) runs
  `bin/rails bing:sync_crawl`.
- **On demand:** **Sync crawl stats** on the page.

### Crawl issues

**Bing → Crawl issues** lists the pages Bing had trouble crawling, with
their HTTP code, Bing's issue flags and inbound links, the URLs blocked
from Bing's results, and the crawl settings. Bing answers all of these only
as they stand now, so each sync keeps a copy dated that day, adding to it if
run again the same day, and the days before stay to show issues come and go.
The page lists what the last sync was given, so it empties once Bing clears a list.

- **At 02:47 UTC daily:** the [morning sync](#scheduled-syncs) runs
  `bin/rails bing:sync_crawl_issues`.
- **On demand:** **Sync** on the page.

### AI performance

**Bing → AI performance** shows how often the blog was cited as a source in
Microsoft Copilot, Bing's AI summaries and partner AI answers. Bing offers
no API for it, so its figures are uploaded: the CSV or Excel file from
AI Performance → Export. Microsoft publishes none of the exports' column
names, so the upload tells them apart by their header row:

- **Daily:** a row a day, with citations and cited pages. An upload
  adds its days and updates those already kept.
- **Pages** and **grounding queries:** totals over the range picked before
  exporting, with no dates in the file, so every upload is kept but only the
  last of its kind is shown: export the same range every time. Queries keep their
  intent, topic and citation share where the export has them.

A file that isn't one of these changes nothing and says why.

### URL inspection

**Bing → URL inspection** lists what Bing knows of each page in the
sitemap: the HTTP status it got, when it last crawled and first discovered
the page, and how many links point at it. Bing's API gives no indexing
verdict, so each page links to a `url:` search on Bing for that. A page
counts as crawled once Bing gives it a crawl date, whatever the HTTP
status: Bing answers 0 for the status of many pages it has crawled. A later
check Bing refuses keeps what it knew, so **Couldn't fetch** holds only
pages Bing has told nothing about.

Above the list, **Pages by state** charts how many pages are in each state, and
**Days to discovery** how long after publishing Bing discovered each entry.
The second counts only entries published since the blog moved to its address on
5 December 2026, as an older one's delay would be the move's.

- **At 00:30 UTC daily:** the [daily workflows](#daily-workflows) run
  `bin/rails bing:inspect_urls`, every page in the sitemap, never-checked
  ones first, then the stalest. A number asks for only that many:
  `bin/rails 'bing:inspect_urls[100]'`.
- **On demand:** **Check next 100**, or tick pages and **Check selected
  again**.

Lookups start at least six seconds apart, as Bing throttles faster runs
(`ThrottleHost`), so 100 pages take 10 minutes or more. A throttled lookup
is tried again after a minute, and a timeout or server error after 15 and
then 30 seconds, up to three tries in all. If Bing still throttles the page,
the run stops and leaves it, and the rest, for the next run. Three pages in
a row failing for any other reason also stop the run.

### URL submission

**Bing → URL submission** asks Bing to crawl pages soon through its own
URL Submission API. Its quota is small and daily, and Bing now prefers
IndexNow, so it's on demand only: paste URLs, or fill in the waiting pages
(changed since Bing last accepted them, or never sent), and only as many
as today's quota allows are sent. Every URL sent is listed with Bing's
answer. `bin/rails bing:submit_urls` sends the waiting pages from a shell.

### Sitemaps

**Bing → Sitemaps** lists each sitemap or feed as Bing last read it, with
its status, URL count and when it was last crawled.

- **At 02:47 UTC daily:** the [morning sync](#scheduled-syncs) runs
  `bin/rails bing:sync_sitemaps`.
- **On demand:** **Sync sitemaps** copies them again, and **Submit sitemap**
  (or `bin/rails bing:submit_sitemap`) adds the blog's sitemap. Bing reads a
  submitted sitemap again by itself, so it needs submitting only once.

### Bing insights

**Reports → Bing insights** reads Bing's figures the way Google insights
reads Google's, with the same cards: top and trending pages and queries,
clicks by day of the week, branded and non-branded searches, why people
searched, quick wins, pages to retitle, CTR by position, new and lost
queries, and queries by position. Bing splits nothing by country, so the
period is the only filter. Clicks and impressions are the site's daily
totals; everything about queries and pages, position included, comes from
Bing's weekly reports, so a period shorter than a week can hold none.

It adds what only Bing's figures, set beside the blog's others, can say:

- **Bing and Google:** Bing's share of the clicks both engines sent, and
  each page and query on both, with the queries one engine ranks 3+ places
  higher (10+ impressions on each).
- **Bing clicks and visits from Bing:** Bing's clicks against the Mixpanel
  visits it read as coming from Bing search, day by day and page by page.
- **AI answers and search:** citations from the AI Performance uploads
  beside Bing clicks and Copilot visits; the cited pages with Bing's clicks
  over the report's period; and the grounding queries with where Bing search
  ranks the blog for them.
- **Since Bing last crawled** and **Changed since Bing's last visit,** from
  URL inspection, with a button that sends the changed pages to IndexNow.

## Yandex Webmaster

The **Yandex** menu reads
[Yandex Webmaster](https://webmaster.yandex.com) through its API. The site is
the one in the Yandex account whose host matches `blog.url`, and it must be
verified there.

One-time setup, for each environment:

1. Register an app at [oauth.yandex.com](https://oauth.yandex.com) for web
   services, with the redirect URI
   `https://oauth.yandex.com/verification_code` and the permissions
   `webmaster:hostinfo` and `webmaster:verify`. One app serves every
   environment.
2. Put its ID and secret in credentials `yandex.client_id` and
   `yandex.client_secret`.
3. Run `bin/rails yandex:connect` (with `RAILS_ENV=production` for the live
   one) and open the address it prints, signed in to the account the site is
   verified in.
4. Within 10 minutes, run `bin/rails 'yandex:connect[code]'` with the code
   shown.

Yandex may also ask to verify the account with Gosuslugi. That's about the
app's standing with other people and isn't needed to read your own figures.

The token is kept in the database, encrypted with that environment's
`secret_key_base`, and the syncs renew it every three months.
`bin/copy-db-to-dev` empties the local database, so development has to be
connected again after it.

- **Yandex → Search performance** (`yandex:sync`) reads like Bing's: the
  site's daily totals (Days), the same by device, and pages and queries with
  their position, and for queries their demand. Yandex gives pages and queries for the last two
  weeks only. It takes a country or a page as a filter without naming it in
  its answer, so **Countries** covers those listed in
  [`PerformanceSyncService`](app/services/yandex/performance_sync_service.rb),
  and **Queries** split **By page** the 25 pages shown most.
  Queries, Countries and Devices are charted as on Search Console's report: by
  average position, on a map and as shares.
- **Yandex → Older data** (`yandex:sync_history`) reaches further back through
  Yandex's extended export, up to 550 days, a page at a time. Each sync collects
  the exports that are ready (Yandex takes minutes to hours) and asks for the
  days from 5 December 2026, when the domain went live, to the first day synced,
  for every page Yandex has shown. Other days and pages can be asked for on the
  page. Only the 100 free requests a day are used, one per page per day. The
  figures join **Pages** and **Queries**, never over a day the usual sync
  brought.
- **Yandex → URL status** (`yandex:sync_url_statuses`): Yandex can't be asked about one URL, so each sitemap page is looked up in its
  lists of pages in search, pages that came or went, and pages crawled. A
  page is in search, excluded (with Yandex's reason), crawled but not in
  search, or not found. Two charts count the pages in each state and the
  reasons for the excluded ones.
- **Yandex → Site health** (`yandex:sync_site_health`) shows pages in search,
  crawling by HTTP answer, the site quality index, the problems Yandex finds,
  the addresses that failed or redirected when last crawled (in the sitemap or not),
  and examples of broken links within the blog and of links from other sites. Excluded pages have no history at
  Yandex, so theirs builds up a day per sync. Problems and broken links Yandex no
  longer lists, and addresses it has since crawled fine, stay in the database but
  leave the page; links from other sites stay on it.
- **Yandex → Sitemaps** (`yandex:sync_sitemaps`) lists each sitemap as
  Yandex last read it, and says when the blog's has changed since. **Submit
  sitemap** (or `bin/rails yandex:submit_sitemap`) adds it, or asks for a
  priority re-crawl if Yandex already has it. Yandex allows ten of those a
  month and reads sitemaps again by itself, so it's on demand only.
- **Yandex → Re-crawl requests** (`yandex:sync_recrawls`) asks Yandex to crawl
  pages again and shows what came of each: paste URLs, or fill in the waiting
  pages (changed since Yandex last crawled them or was asked to, or never
  crawled), at most 100 at once. Only as many as the day's quota has left are
  sent. IndexNow already tells Yandex of every change, so sending is on
  demand only, there or with `bin/rails yandex:submit_recrawls`. A chart
  shows how many were asked for each day, by what came of them.

The dashboard has two cards from these copies: **Yandex search**, with the
period's figures and clicks, and **Yandex index**, with the sitemap pages in
search, why the rest are excluded, and the problems found, as of now. Yandex's
site totals can't be split by country, so the first is left out while a
country is picked. Each page view shows the page's own Yandex figures, top
queries and status.

### Yandex insights

**Reports → Yandex insights** reads Yandex's figures with the same cards as
[Bing insights](#bing-insights), Yandex against Google and against the visits
that arrived included. Mixpanel doesn't name Yandex as a search engine, so its
visits are known by the referring site. **Searched for, ranked low** is
Yandex's alone: the queries people search most there that the blog ranks past
the first page for. Clicks and impressions are the site's daily totals; pages
and queries go back only two weeks before the first sync, plus the pages and
days exported as older data, and the report says so when a period starts before
they do.

### Yandex syncs

Re-crawl requests sync at 16:17 UTC with the evening sync, as Yandex gets to
them during the day, and the other five at 02:47 UTC with the morning sync (see
[Scheduled syncs](#scheduled-syncs)). All six run on demand with **Sync** on each
page. A newly added site has no data until
Yandex has gathered it, and the syncs fail saying so until then.

## Seznam Webmaster

Seznam is a Czech search engine. Its
[Webmaster API](https://reporter.seznam.cz/wm/) is free but gives no clicks,
impressions or positions, only how it crawls and indexes the blog, so it sits
under **Other services** rather than beside the engines that do. The key
(credentials `seznam.api_key`) belongs to one site; making a new one on
Webmaster stops the old one working.

- **Seznam → Crawl and indexing** (`seznam:sync_indexing`) shows pages in the
  index, downloaded, redirecting and failing by day, and lists the addresses
  behind the last two along with any indexed page the sitemap leaves out.
  Seznam gives about a month of days and at most 1,000 addresses of each kind.
  Below them are the visits Mixpanel saw come from Seznam search and from its
  AI assistant (asistent.seznam.cz), the nearest there is to clicks.
- **Seznam → URL status** (`seznam:sync_url_statuses`) asks about each sitemap
  page: in the index, crawled but not in it, redirecting, failing or not
  found, with the title and description Seznam read. Seznam allows 100 calls
  a minute, so 500 pages take about six minutes.
- **Seznam → Reindex requests** asks Seznam to crawl pages again: paste URLs,
  or fill in the waiting pages (changed since Seznam last crawled them or was
  asked to, or never crawled), at most 100 at once and 500 a day. The key
  needs write access. Seznam doesn't say what came of a request, so it counts
  as done once URL status sees a later crawl. IndexNow already tells Seznam of
  every change, so sending is on demand only, there or with
  `bin/rails seznam:submit_reindex`.

The dashboard has two cards from these: **Seznam visits**, with the period's
visits from its search and its assistant, and **Seznam index**, with how the
sitemap pages stand as of now. The visits are left out while a country is
picked.

Indexing syncs with the [morning sync](#scheduled-syncs) and URL status once
a day with the [URL inspection](#daily-workflows), and both on demand with
**Sync** on each page. A newly added site has no data until Seznam has
gathered it, and both fail saying so until then.

## Feed entries

`/feed-entries` lists everything the blog's Atom feed publishes
(`FeedEntry`, keyed on the entry's URL), with its type, tags, and
categories. Tags (`Tag`) and categories (`Category`) are collections of
their own; entries refer to them by id. The list can be filtered by type,
title, URL, tag, category, and published/updated dates, sorted, paged, and
exported. Entries can't be added, edited, or deleted here: the feed owns
them.

Each feed `<entry>` maps to:

| Feed | Field |
|---|---|
| `<id>` | `_id` (the URL, also `url`) |
| `<title>` | `name` |
| `<content>` (or `<summary>`) | `description` |
| `<category scheme="urn:taxonomy:type">` | `type`: `post`, `tutorial`, `snippet`, `series`, `project`, or `goodie` |
| `<category scheme="urn:taxonomy:tag">` | `tags` |
| `<category scheme="urn:taxonomy:category">` | `categories` |
| `<published>` | `published_at` |
| `<updated>` | `last_modified_at` |

Exports put tags and categories comma-separated in one cell:

```csv
#,URL,Title,Description,Type,Published,Updated,Tags,Categories
1,https://harshal-ladhe.in/post/css/css-z-index-and-stacking-contexts,Mastering CSS z-index,Learn how…,post,2026-10-08T05:10:25.000Z,2026-10-08T05:10:25.000Z,"css, z-index",CSS
```

Syncing matches on URL: new URLs are added, changed entries
updated, and any tag or category not seen before is created. Entries that
drop out of the feed are kept.

```bash
bin/rails 'feed_entries:export[path/to/out.csv]'   # or no path for stdout
bin/rails feed_entries:sync_feed
```

### Feed sync

[`FeedSyncService`](app/services/feed_sync_service.rb) reads the feed at
`/atom.xml` on credentials `blog.url` (`https://harshal-ladhe.in`
in both development and production). An `ATOM_FEED_URL` environment
variable overrides it, to point at another feed without re-encrypting
credentials. **Sync feed** on the list queues
[`SyncFeedJob`](app/jobs/sync_feed_job.rb).

At 00:00 UTC daily, the [daily workflows](#daily-workflows) run
`bin/rails feed_entries:sync_feed`.

When **Sync feed** brings in a new entry, it also submits the sitemap to
Search Console, inspects new entries and marks recent ones on Mixpanel's
charts as annotations
([`Mixpanel::AnnotationService`](app/services/mixpanel/annotation_service.rb)),
skipping any already marked. The daily run doesn't mark them. For that, the service account needs the
Analyst role or above on the project. **Sync… → Mark recent posts** on any
Mixpanel page does the same by hand.

## Mixpanel

The blog sends its events to Mixpanel (from the reader's browser, once they
accept cookies or where none are needed). [`Mixpanel::SyncService`](app/services/mixpanel/sync_service.rb)
copies them back through the raw export API, one day a request, into
[`Mixpanel::Event`](app/models/mixpanel/event.rb). An event keeps its
page, session and view ids, visitor, country, device and consent answer,
and its own properties (reading time, scroll depth, form, search term…). A
Web Vitals reading keeps only its page, session, device, value and rating,
and Mixpanel's own bookkeeping and events nothing here reads aren't kept.
Only a page view keeps what the page is (title, type, content
group, category and tags), and only a page view or `session_started` keeps
where the visit came from and what it ran on (referrer, source and UTM tags,
city, browser, OS, screen, theme and system preferences), since only its
session reads them. Bots' events are kept but marked, so reports leave them
out; other hosts' aren't kept.

Bots that run a real browser and never say so are marked as likely bots
([`Mixpanel::LikelyBot`](app/models/mixpanel/likely_bot.rb)): a headless
browser's screen size, or under 10 seconds of reading from a town known for
its data centres. A visit with a second page or anything done is never one.
Reports leave them out and Overview counts them, with a link to the visits. Data
quality, Consent and the launch mail's Mixpanel share still count them, as the
blog's own views do. After a change to the rule, run
`bin/rails mixpanel:rebuild_sessions`.

- **No duplicates.** An event's Mixpanel insert id is its document id, so
  syncing a day again updates rather than adds. Events gone from Mixpanel
  stay here.
- **Retries.** A timeout, a dropped connection, a stream cut off mid-line,
  or a 408, 429 or 5xx is asked again after 2, 4, 8 and 16 seconds
  ([`Mixpanel::Client`](app/services/mixpanel/client.rb)). A refusal (401,
  403, 429 after the retries) stops the run, since the days after it would be
  refused too.
- **Sessions.** Each sync rebuilds the sessions it touched into
  [`Mixpanel::Session`](app/models/mixpanel/session.rb), by the session id
  the blog sends: landing and exit page, source, every page in order with
  its reading time, scroll depth and the last heading reached, goals
  reached, and trouble met (rage and dead clicks, script errors, poor Web
  Vitals). `bin/rails mixpanel:rebuild_sessions` rebuilds them all.

**Mixpanel** in the nav opens Overview, with a tab each for Explore, Pages,
Acquisition, Conversions, Retention, Interactions, Search, Web Vitals, Issues,
Sessions (each opening onto its pages, and each page onto its events),
Visitors and Events. **Monitoring → Mixpanel** has Quota (API calls against
Mixpanel's hourly limits) and Usage (the
month's events and replays against the plan's allowance, counted from each
day's whole export, since Mixpanel has no API for its billing). The dashboard, page view scorecards, country, consent and
content reports read the same events.

```bash
bin/rails 'mixpanel:sync[7]'          # the last 7 days (default 3, at most 45)
bin/rails mixpanel:rebuild_sessions   # after a change to how sessions are built
```

Each day synced is one of the project's 60 export queries an hour; the
**Mixpanel quota** page counts them from the external calls recorded, and a
sync keeps within 48 of them (see [Mixpanel sync](#mixpanel-sync)).

## Engaged views

The blog counts a view as engaged when it stayed open for five seconds while a
mouse, touch or keyboard was used. Bots that pass for readers rarely get that
far, so views rising without these are most likely bots.

They're counted per page and day since 7 December 2026, and shown on the
dashboard (its tile, **Audience** and **Top pages**), **Page views** and each
page's own view, the content report and the data quality report. Days before
that show a dash rather than zero, and a change is shown only when both periods
were counted throughout. The blog counts them without a country, so the
dashboard and reports leave them out while a country is picked.

## Domain move

The blog moved from harshal-ladhe.vercel.app on 5 December 2026. Views and
Search Console figures from before then are kept with the rest, under the new
address, so pick a period from that day on to see the new domain alone. Google
keeps finding the old address for a while, but only the new one is synced.

## Request logs

Every request (except `/up` and assets) is saved as a
[`RequestLog`](app/models/request_log.rb) by the
[`RequestLogger`](app/middlewares/request_logger.rb) middleware, after the
response has been sent. It looks up the client's IP through
[`IpInfoService`](app/services/ip_info_service.rb) (cached per IP for a day;
local and private IPs are skipped). Each log is
keyed by its request id (`X-Request-Id`, also tagged on production log
lines).

`/request-logs` lists them, searchable by URL, time, IP, method, and user
agent, with tabs by status class, sortable, paginated, and exportable as CSV.
Each log's page shows the timing, the client's location and network, the
params, the headers (cookies and credentials are never stored), and any
exception.

Logs share the blog's live database and its storage quota, so they're
[cleared every Monday](#monitoring-review-and-clear). To clear some sooner, use
**Clear logs…** on the list: pick a start and end date (whole days, IST) and
[`ClearRequestLogsJob`](app/jobs/clear_request_logs_job.rb) deletes them in
the [background](#background-jobs).

## Background jobs

Jobs run on Active Job's `:async` adapter: a thread pool inside the Puma web
process, in every environment. There's no Redis, queue database, or separate
worker service to run or pay for on Render. The trade-off is that a job
queued in memory is lost if the process stops before it starts, e.g. on a
deploy or restart. That's acceptable for the jobs here: clearing logs is a
single `deleteMany` that MongoDB finishes even if the app goes away, and an
unstarted sync can simply be requested again. Emailing subscribers notes
everyone it's meant for before the job starts, and takes each off once mailed,
so whoever a restart leaves out is listed on the entry's page, with
**Send again** once nothing has gone out for 15 minutes. If jobs ever need to
survive restarts, move to a persistent adapter and a Render background worker.

Scheduled work doesn't go through the web process at all: each sync's rake task
runs it in its own process ([`SyncTask`](lib/sync_task.rb)), since a queued job
would be lost when the task exits. A run that brings nothing in and has errors
exits non-zero, so it shows as failed; the logs list each error.

## Scheduled syncs

Render's free web service sleeps when idle and its Cron Jobs aren't free,
so the syncs run as scheduled GitHub Actions workflows against the
production database. Each source is synced when it has something new, going by
what the sync requests of late December 2026 brought in:

| Workflow | When (UTC) | IST | Why then |
|---|---|---|---|
| [Scheduled Search Console sync](.github/workflows/scheduled-search-console-sync.yml) | 00:17, 08:17, 16:17 | 05:47, 13:47, 21:47 | Google revises its figures through the day |
| [Scheduled morning sync](.github/workflows/scheduled-morning-sync.yml) | 02:47 | 08:17 | Bing's new day is in by about 02:45 UTC; the others here change once a day at most |
| [Scheduled evening sync](.github/workflows/scheduled-evening-sync.yml) | 16:17 | 21:47 | reCAPTCHA's new day and Yandex's re-crawl results arrive during the day |
| [Scheduled weekly sync](.github/workflows/scheduled-weekly-sync.yml) | Sunday 04:37 | Sunday 10:07 | These rarely bring anything new |
| [Scheduled Mixpanel sync](.github/workflows/scheduled-mixpanel-sync.yml) | Every two hours, 05:23 to 17:23 | 10:53 to 22:53 | See [Mixpanel sync](#mixpanel-sync) |

All but Mixpanel's run [`bin/scheduled-sync`](bin/scheduled-sync) with their
group, which runs these rake tasks, each even if one before it failed (Bing's
need credentials `bing.api_key`, Yandex's `yandex` and
Seznam's `seznam.api_key`):

| Group | Task | Covers |
|---|---|---|
| Search Console | `google:search_console:sync` | Search Console stats, from the first day not yet final |
| Morning | `google:search_console:sync_sitemaps` | How Search Console last read each sitemap |
| Morning | `bing:sync` | Bing search performance, every day Bing keeps |
| Morning | `bing:sync_sitemaps` | Bing sitemaps |
| Morning | `bing:sync_crawl` | Bing crawl and indexing, the days Bing keeps now |
| Morning | `bing:sync_crawl_issues` | Today's copy of Bing's crawl issues, blocked URLs and crawl settings |
| Morning | `bing:sync_query_details` | Daily traffic and query-page figures of the top 10 Bing queries and pages |
| Morning | `yandex:sync` | Yandex daily totals, last 28 days, and pages, queries and countries, last two weeks |
| Morning | `yandex:sync_url_statuses` | Whether each sitemap page is in Yandex search |
| Morning | `yandex:sync_site_health` | Pages in Yandex search, its crawling and what failed in it, problems, broken links and backlinks |
| Morning | `yandex:sync_sitemaps` | Sitemaps as Yandex last read them |
| Morning | `yandex:sync_history` | Yandex's extended exports for the days before the first sync |
| Morning | `seznam:sync_indexing` | Pages Seznam has indexed, downloaded, redirecting and failing, by day |
| Morning | `mixpanel:sync[7]` | Mixpanel events and sessions, last 7 days |
| Evening | `yandex:sync_recrawls` | What came of the pages Yandex was asked to crawl again |
| Evening | `google:recaptcha:sync` | reCAPTCHA scores, every day Google still holds |
| Weekly | `bing:sync_keywords` | Weekly Bing search volume of the top 10 Bing queries |
| Weekly | `google:safe_browsing:sync` | Every outbound link readers have clicked, against Google Safe Browsing (credentials `google.api_key`) |

The same script runs by hand, against development unless told otherwise:

```bash
bin/scheduled-sync                                # every group, development database
bin/scheduled-sync morning                        # one group: search-console, morning, evening or weekly
RAILS_ENV=production bin/scheduled-sync morning   # live database
DAYS=45 bin/scheduled-sync morning                # a longer window for Mixpanel (at most 45)
```

Every run is listed under **Sync requests**, started by "rake". GitHub
can start a scheduled run hours late, or skip it, most of all on the hour, so
the times above are the earliest a run starts.

One-time setup:

1. Add an Actions secret `RAILS_MASTER_KEY` with the contents of
   `config/credentials/production.key` (repo → Settings → Secrets and
   variables → Actions).
2. Let GitHub's runners reach MongoDB: their addresses change, so Atlas →
   Network Access must allow `0.0.0.0/0`.
3. Add an Actions secret `ADMIN_URL` with this app's address, for the links
   in the mails the scheduled workflows send.
4. Try it from the Actions tab: **Scheduled morning sync** → **Run workflow**.

GitHub only schedules workflows from the default branch, and in a public
repository pauses them after 60 days without a commit.

### Daily workflows

More workflows run once a day, each on its own so one failing doesn't mark
another failed. They need the same one-time setup as the scheduled syncs,
and each can be started by hand from the Actions tab.

| Workflow | When (UTC) | Task | Covers |
|---|---|---|---|
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `sitemap_pages:sync_sitemap` | The blog's sitemap |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `feed_entries:sync_feed` | The blog's Atom feed |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `google:search_console:submit_sitemap` | Submitting the sitemap to Search Console (the service account must be an Owner or Full user) |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `index_now:submit` | Sending pages new or changed since IndexNow last accepted them (credentials `blog.index_now_key`) |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `google:search_console:inspect_new_entries` | URL Inspection of entries from the last 30 days not yet indexed |
| [Scheduled URL inspection](.github/workflows/scheduled-url-inspection.yml) | 00:30 | `google:search_console:inspect_urls` | URL Inspection of every page in the sitemap |
| [Scheduled URL inspection](.github/workflows/scheduled-url-inspection.yml) | 00:30 | `bing:inspect_urls` | What Bing knows of every page in the sitemap (credentials `bing.api_key`) |
| [Scheduled URL inspection](.github/workflows/scheduled-url-inspection.yml) | 00:30 | `seznam:sync_url_statuses` | Whether each page in the sitemap is in Seznam's index (credentials `seznam.api_key`) |
| [Scheduled PageSpeed](.github/workflows/scheduled-page-speed.yml) | 02:00 | `google:page_speed:sync` | PageSpeed Insights on every page, least recently tested first (credentials `google.api_key`) |

A workflow listed with several tasks runs them in the order shown, each
even if one before it failed.

### Mixpanel sync

[Scheduled Mixpanel sync](.github/workflows/scheduled-mixpanel-sync.yml)
runs `mixpanel:sync[2]` (today and yesterday) every two hours from 05:23 to
17:23 UTC (10:53 to 22:53 IST), which takes in the hours the blog is read most.
The morning sync sweeps the last seven days before that, for events sent late.
None is scheduled through India's night, which the morning sync catches up.
Mixpanel's days are UTC and it refuses one it hasn't reached, so a sync between
midnight and 05:30 IST ends at the day before, which holds what has happened
since midnight. Each run takes 2 of the
project's 60 export queries an hour, and the morning's 7. A run by hand from the
Actions tab can ask for up to 45 days.

Every Mixpanel sync, whoever starts it, first counts the export queries
recorded in the last hour (as the **Mixpanel quota** page does) and spends
at most 48 of the 60. When fewer are left than days asked, it syncs only
the newest days and records the rest as an error (status partial). With
none left, it syncs nothing and records a failure. The days skipped come
round again in the next seven-day sweep.

The URL inspection asks about every page in the sitemap. A number in
brackets, as in `bin/rails 'google:search_console:inspect_urls[500]'`, asks
for only that many. Google allows 2,000 a day per property; if the blog
outgrows that, the run stops there and the rest go first the next day.

It runs half an hour after the blog sync, so a page the sitemap adds is
inspected the same day, and so it doesn't hold the lock the blog sync needs
to inspect new entries.

PageSpeed tests every page in the sitemap or feed on mobile and desktop,
about half a minute a page, so 500 pages take over 4 hours. GitHub stops a
job after 6, and pages not reached go first the next day. A number asks for
only that many: `bin/rails 'google:page_speed:sync[100]'`. **Test pages**
tests 100.

### Sync digest

[Scheduled sync digest](.github/workflows/scheduled-sync-digest.yml) runs
`sync_requests:digest` at 03:30 UTC (09:00 IST) and mails one summary of the
last 24 hours of syncs: how many ran and how each ended, every failed,
partial or stalled one with its first errors, and when each kind last
synced. A day with no syncs at all is flagged too, since it means the
schedule itself stopped.

It goes to `mailer.notify_to` in the production credentials, sent through
Brevo like the newsletter:

```yaml
mailer:
  from: Name <verified-sender@example.com>
  notify_to: you@example.com
```

Without that address the task fails, so the workflow run shows as failed
rather than quietly sending nothing. Run it by hand with
`RAILS_ENV=production bin/rails sync_requests:digest`.

### Launch reports and alerts

[Scheduled mail](.github/workflows/scheduled-mail.yml) runs
[`bin/scheduled-mail`](bin/scheduled-mail) at 03:45 UTC (09:15 IST), after
the morning's syncs and the digest so its figures are already in. It runs
two rake tasks, the second even if the first failed:

| Task | Mails |
|---|---|
| `admin_mail:launch_reports` | Each entry's report on its 7th and 30th day: how it did against the typical entry at the same age. A report missed by a failed run is still sent up to 3 days late |
| `admin_mail:attention` | The dashboard's **Needs attention** items, only on days there are any |

Both go to `mailer.notify_to` too, and fail without it. Run them by hand
with `RAILS_ENV=production bin/scheduled-mail`.

### Monitoring review and clear

Request logs, external calls and sync requests aren't deleted by anything
else, so two workflows keep them from filling the database:

| Workflow | When (UTC) | Task | Covers |
|---|---|---|---|
| [Scheduled monitoring review](.github/workflows/scheduled-monitoring-review.yml) | Saturday 04:00 | `admin_mail:monitoring_review` | Mails `mailer.notify_to` a reminder to review the week's logs, with the counts of server errors, failed calls and failed syncs |
| [Scheduled monitoring clear](.github/workflows/scheduled-monitoring-clear.yml) | Monday 00:00 | `monitoring:clear` | Deletes every request log and external call from before today (IST), so all of Sunday goes, and sync requests from before yesterday |

Sunday's sync requests stay a week longer, as Monday's digest still reports
them. Each sync also keeps its last completed run and any after it, which
"Last synced" and the alert for a sync that keeps failing are read from. The
Sync health report only goes back as far as the last clear.

A key or token in a URL (`key`, `token`, `access_token`, `secret`,
`api_key`, `apikey`) is stored as `[FILTERED]`, in the URL an external call was made
to and in any URL its error or a sync's errors name. Records stored before
errors were masked are fixed with `bin/rails monitoring:redact`.

## Dates and times

Shown as `12 Mar, 2026`, and times as `12 Mar, 2026 12:00 IST`
([config/locales/en.rb](config/locales/en.rb)). The app's time zone is IST
(`config.time_zone`), so anything picked or grouped by day counts IST
days; MongoDB still stores UTC. CSV exports keep ISO 8601 UTC timestamps so
spreadsheets read them unambiguously.

## Navigation

The top nav is defined in [config/navigation.yml](config/navigation.yml):
plain links, or dropdowns grouped by where the data comes from. Adding a
page means adding its named route there.

## List pages

Index pages build their lists from independent, server-side pieces in
[lib/](lib/), each with a view helper:

| Piece | Reads params | View helper |
|---|---|---|
| [`Filtering`](lib/filtering.rb) — search fields ([`Contains`](lib/filtering/contains.rb), [`DateRange`](lib/filtering/date_range.rb), [`Select`](lib/filtering/select.rb)) and [`Tabs`](lib/filtering/tabs.rb) | per field, e.g. `q`, `modified_from` | `search_panel`, `filter_tabs` |
| [`Sorting`](lib/sorting.rb) — whitelisted columns | `sort`, `direction` | `sort_header` |
| [`Pagination`](lib/pagination.rb) — page and page size | `page`, `per_page` | `pagination_nav` |

```ruby
# controller
@filtering = Filtering.new(params, fields: [ Filtering::Contains.new(:q, field: :title, label: "Title contains") ])
@sorting = Sorting.new(params, columns: { "title" => "asc", "created_at" => "desc" })
@pagination = Pagination.new(@sorting.apply(@filtering.apply(Post.all)), params, per_page_options: [ 25, 50 ])
```

```haml
-# view: `keep:` lists the other pieces whose params each control's links preserve
= search_panel @filtering, keep: [ @sorting, @pagination ]
= sort_header @sorting, "Title", "title", keep: [ @filtering, @pagination ]
= pagination_nav @pagination, keep: [ @filtering, @sorting ]
```

Most list pages also answer `.csv` with all matching rows (not just the
current page), linked as **Export CSV** via
`list_url(@filtering, @sorting, format: :csv)` and built by the model's
`to_csv`.

See [app/controllers/feed_entries_controller.rb](app/controllers/feed_entries_controller.rb)
for a full example.

## Configuration

Secrets live in encrypted Rails credentials, one file per environment:

| Environment | Encrypted file (committed) | Key (git-ignored) |
|---|---|---|
| development (and test) | `config/credentials.yml.enc` | `config/master.key` |
| production | `config/credentials/production.yml.enc` | `config/credentials/production.key` |

Edit them with `bin/rails credentials:edit` (development) or
`bin/rails credentials:edit --environment production`. Both use this layout:

```yaml
secret_key_base: ...

mongodb:
  # The blog's live database, shared with the frontend.
  blog:
    uri: mongodb+srv://user:password@cluster.mongodb.net/?appName=my-app
    database: personal-blog
    # auth_source: admin       # optional, defaults shown
    # max_pool_size: 10
  # Each source's copies, on a database of their own such as on a second free
  # cluster. Same optional keys as blog; the database defaults to the name
  # here (personal-blog-<name>-dev in development). bin/copy-db-to-dev,
  # bin/dump-db and bin/restore-db follow them.
  mixpanel:
    uri: mongodb+srv://user:password@other-cluster.mongodb.net/?appName=my-app
  google:
    uri: mongodb+srv://user:password@cluster.mongodb.net
  bing:
    uri: mongodb+srv://user:password@cluster.mongodb.net
  # Its OAuth token too.
  yandex:
    uri: mongodb+srv://user:password@cluster.mongodb.net
  # Shared by services too small for a database of their own: Seznam so far.
  other_services:
    uri: mongodb+srv://user:password@cluster.mongodb.net

admin:
  username: ...
  password: ...
  totp_secret: ...
  recovery_codes:
    - ...

# Request log IP lookups. Each endpoint's JSON is merged in order; %{ip} is
# replaced with the client IP. Swap in richer endpoints on a paid plan.
ipinfo:
  token: ...
  endpoints:
    - https://ipinfo.io/%{ip}/json
    - https://api.ipinfo.io/lite/%{ip}

# The blog's address. Its sitemap, Atom feed and logo, and the links to it
# in mail and on pages here, are all taken from it. ATOM_FEED_URL still
# overrides the feed.
blog:
  url: https://harshal-ladhe.in
  # IndexNow's key, public by design: the blog serves it back as /<key>.txt.
  index_now_key: ...

# Bing Webmaster Tools (Settings → API access → API Key).
bing:
  api_key: ...
  # site_url: https://harshal-ladhe.in/   # optional, as Webmaster Tools names the site

# Yandex's OAuth app; see Yandex Webmaster above for registering it.
yandex:
  client_id: ...
  client_secret: ...

# Seznam Webmaster (its "Klíč k API" page), with write access for reindexing.
seznam:
  api_key: ...

# Mixpanel's raw export and app APIs, through a service account
# (Organization settings → Service accounts) with access to the project.
mixpanel:
  project_id: "4088180"
  service_account_username: name.mp-service-account
  service_account_secret: ...
  data_host: data.mixpanel.com   # data-eu.mixpanel.com or data-in.mixpanel.com for those residencies
  monthly_events: 1000000        # the plan's allowance, for Monitoring → Mixpanel → Usage (Free plan if left out)
  monthly_replays: 10000

# A service account with access to the Search Console property, and an API
# key for PageSpeed and Safe Browsing.
google:
  client_email: ...
  private_key: ...
  search_console_site: ...
  api_key: ...
  recaptcha_project_id: ...

recaptcha:
  site_key: ...
  secret_key: ...
  # min_score: ...             # optional

mailer:
  from: ...
  notify_to: ...
  unsubscribe_secret: ...

# Sends the mail, and reports back on it through its webhook.
brevo:
  smtp_login: ...
  smtp_key: ...
  webhook_token: ...

# The key pair push notifications are signed with.
web_push:
  public_key: ...
  private_key: ...
```

On Render, set the `RAILS_MASTER_KEY` environment variable to the contents of
`config/credentials/production.key`; no other secret env vars are needed.
Tests don't need a key: they use a local mongod and stub the admin login
and the blog's address.

Where a service's setup isn't covered above, look for it in the comments of
its API client, such as
[`Mixpanel::Client`](app/services/mixpanel/client.rb).

## Tests

```bash
bundle exec rspec
```

## Conventions

- Every `.rb` file starts with `# encoding: UTF-8`.
- Collections come in two kinds:
  - **Frontend-shared** (ones the blog frontend also reads or writes, e.g.
    `page_views`): the frontend owns their schema, so models alias its
    camelCase field names and declare **no indexes** (each model's spec
    checks this). A model the backend never writes to is read-only
    (`include ReadOnly`).
  - **Backend-owned** (anything new that only the backend reads and writes):
    ordinary Mongoid models with snake_case fields, `Mongoid::Timestamps`,
    and whatever `index`es they need.
- Models are Mongoid documents (`include Mongoid::Document`), with no
  `ApplicationRecord` or `database.yml`.
- Icons come from one sprite, [app/assets/images/icons.svg](app/assets/images/icons.svg),
  drawn with `icon("name")` ([IconHelper](app/helpers/icon_helper.rb)); no
  inline SVGs. To add one, add a `<symbol id="name" viewBox="0 0 24 24">`
  with just its paths (the helper sets the stroke). Buttons and links
  elsewhere pair an icon with text; inside tables, controls and yes/no
  indicators are icon-only and get `label:` (or an `aria-label` on the
  link) so screen readers still name them. `spec/requests/icons_spec.rb`
  fails if a page uses an icon the sprite lacks.
