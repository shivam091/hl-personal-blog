# Personal Blog

Rails 8 backend for the blog: serves the blog's content API and pulls in
external data from Google's APIs for an admin dashboard. Full-stack app
(HAML views, Hotwire/Turbo + Stimulus, Tailwind CSS).

## Stack

- Ruby 4.0.6, Rails 8.1.3
- **Mongoid / MongoDB Atlas** — the only datastore: the blog's one live
  database (credentials `mongodb.blog`), shared with the blog frontend.
  Mixpanel's events and sessions can live on a database of their own
  (credentials `mongodb.mixpanel`), so they don't use up the live one's
  storage. See [config/mongoid.yml](config/mongoid.yml). No Active Record, so no
  Active Storage, Action Cable, or Solid Queue/Cache/Cable.
- **Active Job** with the in-process `:async` adapter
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

Background jobs use Active Job's `:async` in-process adapter in every
environment, so there's no separate worker.

Mongo collections are schemaless and created lazily on first write, so
there are no migrations. `bin/rails db:mongoid:create_indexes` creates the
indexes models declare; the Docker entrypoint runs it on every deploy.

## Login

Every page except `/up` requires signing in at `/session/new` in two steps:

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

## Crawled pages

The blog's pages and whether Google has indexed them (`CrawledPage`, a
backend-only collection keyed on URL). Pages come from the sitemap and
can't be added or edited; their indexed status follows each URL inspection.
There's no list of its own: URL inspection shows every page with Google's
verdict, and lists the pages not inspected yet with an **Inspect URL now**
button.

### Sitemap sync

[`SitemapSyncService`](app/services/sitemap_sync_service.rb) reads the blog's
sitemap (`/sitemap.xml` at credentials `blog.url`, following a sitemap
index if there is one), creates a crawled page for each new URL, and updates last modified on
known ones. It never changes indexed status (only Google's crawl report
knows that) and never deletes pages that dropped out of the sitemap: it
marks them removed, and clears that if they come back. An empty sitemap
marks nothing, so a broken deploy can't flag every page.

- **At 00:00 UTC daily:** the [daily workflows](#daily-workflows) run
  `bin/rails crawled_pages:sync_sitemap`. The task runs the sync in its own
  process, not through Active Job, because the process exits when it's done.
- **On demand:** **Sync sitemap** on URL inspection queues
  [`SyncSitemapJob`](app/jobs/sync_sitemap_job.rb) in the web process.

A run with no pages synced and errors exits non-zero, so it shows as failed;
the logs list each skipped URL.

### IndexNow

[`IndexNowSubmitService`](app/services/index_now_submit_service.rb) sends
crawled pages to [IndexNow](https://www.indexnow.org), which passes them on
to Bing, Yandex, Seznam, Naver and Yep. Each page keeps when IndexNow last
accepted it, so one changed after that, or refused, is sent again. A page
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
| `<category scheme="urn:taxonomy:type">` | `type`: `post`, `tutorial`, or `snippet` |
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
`bin/rails feed_entries:sync_feed`, in its own process rather than through
Active Job, because the process exits when it's done. A run with no entries
synced and errors exits non-zero, so it shows as failed; the logs list each
skipped entry.

Each sync then marks its new entries on Mixpanel's charts as annotations
([`Mixpanel::AnnotationService`](app/services/mixpanel/annotation_service.rb)),
skipping any already marked. For that, the service account needs the
Analyst role or above on the project. **Sync… → Mark recent posts** on any
Mixpanel page does the same by hand.

## Mixpanel

The blog sends its events to Mixpanel (from the reader's browser, once they
accept cookies or where none are needed). [`Mixpanel::SyncService`](app/services/mixpanel/sync_service.rb)
copies them back through the raw export API, one day a request, into
[`Mixpanel::Event`](app/models/mixpanel/event.rb). Every event keeps its
page, session and view ids, visitor, country, device and consent answer,
and its own properties (reading time, scroll depth, form, search term, Web
Vital…). Only a page view keeps what the page is (title, type, content
group, category and tags), and only a page view or `session_started` keeps
where the visit came from and what it ran on (referrer, source and UTM tags,
city, browser, OS, screen, theme and system preferences), since only its
session reads them. Bots and other hosts' events are kept but marked, so
reports leave them out.

- **No duplicates.** An event's Mixpanel insert id is its document id, so
  syncing a day again updates rather than adds, and a day's events gone
  from Mixpanel are deleted.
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

Every page is under **Mixpanel** in the nav: Overview, Pages, Acquisition,
Conversions, Retention, Interactions, Search, Web Vitals, Issues, Sessions
(each opening onto its pages, and each page onto its events), Visitors,
Events, Quota (API calls against Mixpanel's hourly limits) and Usage (the
month's events and replays against the plan's allowance, counted from each
day's whole export, since Mixpanel has no API for its billing). The dashboard, page view scorecards, country, consent and
content reports read the same events.

```bash
bin/rails 'mixpanel:sync[7]'          # the last 7 days (default 3, at most 45)
bin/rails mixpanel:rebuild_sessions   # after a change to how sessions are built
```

Each day synced is one of the project's 60 export queries an hour; the
**Mixpanel quota** page counts them from the external calls recorded, and a
sync keeps within 48 of them (see [Hourly Mixpanel sync](#hourly-mixpanel-sync)).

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

Logs are never deleted automatically. They share the blog's live database
and its storage quota, so clear old ones from **Clear logs…** on the list:
pick a start and end date (whole days, IST) and
[`ClearRequestLogsJob`](app/jobs/clear_request_logs_job.rb) deletes them in
the background through Active Job's `:async` adapter, inside the web process
(see [Background jobs](#background-jobs)).

## Background jobs

Jobs run on Active Job's `:async` adapter: a thread pool inside the Puma web
process, in every environment. There's no Redis, queue database, or separate
worker service to run or pay for on Render. The trade-off is that a job
queued in memory is lost if the process stops before it starts, e.g. on a
deploy or restart. That's acceptable for the jobs here: clearing logs is a
single `deleteMany` that MongoDB finishes even if the app goes away, and an
unstarted one can simply be requested again. If jobs ever need to survive
restarts, move to a persistent adapter and a Render background worker.
Scheduled work doesn't go through the web process at all; see below.

## Scheduled sync

Render's free web service sleeps when idle and its Cron Jobs aren't free,
so the syncs run as a scheduled GitHub Actions workflow,
[.github/workflows/scheduled-sync.yml](.github/workflows/scheduled-sync.yml),
at 00:00, 08:00 and 16:00 UTC (05:30, 13:30 and 21:30 IST). It runs
[`bin/scheduled-sync`](bin/scheduled-sync) against the production database,
which runs these rake tasks, each even if one before it failed:

| Task | Covers |
|---|---|
| `google:search_console:sync` | Search Console stats, from the first day not yet final |
| `mixpanel:sync[7]` | Mixpanel events and sessions, last 7 days |
| `google:recaptcha:sync` | reCAPTCHA scores, every day Google still holds |
| `google:safe_browsing:sync` | Every outbound link readers have clicked, against Google Safe Browsing (credentials `google.api_key`) |

The same script runs by hand, against development unless told otherwise:

```bash
bin/scheduled-sync                        # development database
RAILS_ENV=production bin/scheduled-sync   # live database
DAYS=45 bin/scheduled-sync                # a longer window for Mixpanel (at most 45)
```

Every run is listed under **Sync requests**, started by "rake". GitHub
can start a scheduled run some minutes late, most of all on the hour.

One-time setup:

1. Add an Actions secret `RAILS_MASTER_KEY` with the contents of
   `config/credentials/production.key` (repo → Settings → Secrets and
   variables → Actions).
2. Let GitHub's runners reach MongoDB: their addresses change, so Atlas →
   Network Access must allow `0.0.0.0/0`.
3. Try it from the Actions tab: **Scheduled sync** → **Run workflow**.

GitHub only schedules workflows from the default branch, and in a public
repository pauses them after 60 days without a commit.

### Daily workflows

More workflows run once a day, each on its own so one failing doesn't mark
another failed. They need the same one-time setup as the scheduled sync,
and each can be started by hand from the Actions tab.

| Workflow | When (UTC) | Task | Covers |
|---|---|---|---|
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `crawled_pages:sync_sitemap` | The blog's sitemap |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `feed_entries:sync_feed` | The blog's Atom feed |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `google:search_console:submit_sitemap` | Submitting the sitemap to Search Console (the service account must be an Owner or Full user) |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `index_now:submit` | Sending pages new or changed since IndexNow last accepted them (credentials `blog.index_now_key`) |
| [Scheduled blog sync](.github/workflows/scheduled-blog-sync.yml) | 00:00 | `google:search_console:inspect_new_entries` | URL Inspection of entries from the last 30 days not yet indexed |
| [Scheduled URL inspection](.github/workflows/scheduled-url-inspection.yml) | 00:00 | `google:search_console:inspect_urls[2000]` | URL Inspection of every crawled page |
| [Scheduled PageSpeed](.github/workflows/scheduled-page-speed.yml) | 02:00 | `google:page_speed:sync` | PageSpeed Insights on the 30 least recently tested pages (credentials `google.api_key`) |

A workflow listed with several tasks runs them in the order shown, each
even if one before it failed.

### Hourly Mixpanel sync

[Scheduled Mixpanel sync](.github/workflows/scheduled-mixpanel-sync.yml)
runs `mixpanel:sync[2]` (today and yesterday) at 23 minutes past every hour
except 00, 08 and 16 UTC, when the scheduled sync already sweeps the last
seven days. Mixpanel's numbers are then at most about an hour old. That is
2 of the project's 60 export queries an hour, plus 7 in the three hours
with the full sweep. A run by hand from the Actions tab can ask for up to
45 days.

Every Mixpanel sync, whoever starts it, first counts the export queries
recorded in the last hour (as the **Mixpanel quota** page does) and spends
at most 48 of the 60. When fewer are left than days asked, it syncs only
the newest days and records the rest as an error (status partial). With
none left, it syncs nothing and records a failure. The days skipped come
round again in the next seven-day sweep.

The URL inspection's limit is Google's daily quota per property, so every
page is inspected while the blog has fewer pages than that. It runs at the
same time as the sitemap sync, so a page the sitemap adds is first inspected
the next day.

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
| [`Pagination`](lib/pagination.rb) — page and page size | `page`, `per` | `pagination_nav` |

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

Every list page also answers `.csv` with all matching rows (not just the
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
  # Mixpanel's events and sessions, on a database of their own such as a
  # second free cluster. Same optional keys as blog; the database defaults to
  # mixpanel (personal-blog-mixpanel-dev in development).
  # bin/copy-db-to-dev, bin/dump-db and bin/restore-db follow it.
  mixpanel:
    uri: mongodb+srv://user:password@other-cluster.mongodb.net/?appName=my-app
    database: mixpanel

admin:
  username: ...
  password: ...
  # From bin/rails admin:totp_setup.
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

# Mixpanel's raw export and app APIs, through a service account
# (Organization settings → Service accounts) with access to the project.
mixpanel:
  project_id: "4088180"
  service_account_username: name.mp-service-account
  service_account_secret: ...
  data_host: data.mixpanel.com   # data-eu.mixpanel.com or data-in.mixpanel.com for those residencies
  monthly_events: 1000000        # the plan's allowance, for Mixpanel → Usage (Free plan if left out)
  monthly_replays: 10000
```

On Render, set the `RAILS_MASTER_KEY` environment variable to the contents of
`config/credentials/production.key`; no other secret env vars are needed.
Tests don't need a key: they use a local mongod and stub the admin login
and the blog's address.

| Concern | Where it's configured |
|---|---|
| MongoDB Atlas | [config/mongoid.yml](config/mongoid.yml) |

Each service class has setup instructions (what credential to generate,
where to grant access) in its file header.

## Tests

```bash
bundle exec rspec
```

## Conventions

- Every `.rb` file starts with `# encoding: UTF-8`.
- Collections come in two kinds, both in the one live database:
  - **Frontend-shared** (ones the blog frontend also reads or writes, e.g.
    `page_views`): the frontend owns their schema, so models alias its
    camelCase field names and declare **no indexes** (each model's spec
    checks this). A model the backend never writes to is read-only
    (`include ReadOnly`).
  - **Backend-owned** (anything new that only the backend reads and writes):
    ordinary Mongoid models with snake_case fields, `Mongoid::Timestamps`,
    and whatever `index`es they need.
- Models are Mongoid documents (`include Mongoid::Document`). Active Record
  isn't loaded at all — there's no `ApplicationRecord`, `database.yml`, or
  migrations.
- Icons come from one sprite, [app/assets/images/icons.svg](app/assets/images/icons.svg),
  drawn with `icon("name")` ([IconHelper](app/helpers/icon_helper.rb)); no
  inline SVGs. To add one, add a `<symbol id="name" viewBox="0 0 24 24">`
  with just its paths (the helper sets the stroke). Buttons and links
  elsewhere pair an icon with text; inside tables, controls and yes/no
  indicators are icon-only and get `label:` (or an `aria-label` on the
  link) so screen readers still name them. `spec/requests/icons_spec.rb`
  fails if a page uses an icon the sprite lacks.
