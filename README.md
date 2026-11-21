# Personal Blog

Rails 8 backend for the blog: serves the blog's content API and pulls in
external data from Google's APIs for an admin dashboard. Full-stack app
(HAML views, Hotwire/Turbo + Stimulus, Tailwind CSS).

## Stack

- Ruby 4.0 ([.ruby-version](.ruby-version)), Rails 8.1
- **Mongoid / MongoDB Atlas** — the only datastore: the blog's one live
  database (credentials `mongodb.blog`), shared with the blog frontend.
  The copies of Mixpanel's and Google's data each live on a database of their
  own, so they don't use up the live one's storage. See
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

Every page except `/up` and the installed app's `/manifest` and
`/service-worker` requires signing in at `/session/new` in two steps:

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
it. Google's figures for a page live in its own database, linked by page:
its URL inspection and index request. Pages come from the sitemap and
can't be added or edited; whether one is indexed follows its latest URL
inspection.
**Blog → Sitemap** lists the pages, and on its **Images** tab the images
listed under them (`SitemapImage`), each with its own search, sorting,
columns and CSV export. URL inspection shows every page with Google's
verdict, and lists the pages not inspected yet with an **Inspect URL now**
button.

### Sitemap sync

[`SitemapSyncService`](app/services/sitemap_sync_service.rb) reads the blog's
sitemap (`/sitemap.xml` at credentials `blog.url`, following a sitemap
index if there is one), creates a sitemap page for each new URL, and updates last modified on
known ones. It never deletes pages that dropped out of the sitemap: it
marks them removed, and clears that if they come back. An empty sitemap
marks nothing, so a broken deploy can't flag every page.

`bin/rails sitemap_pages:sync_sitemap` runs the sync in its own process,
not through Active Job, because the process exits when it's done. **Sync
sitemap** on Blog → Sitemap queues
[`SyncSitemapJob`](app/jobs/sync_sitemap_job.rb) in the web process.

A run with no pages synced and errors exits non-zero, so it shows as failed;
the logs list each skipped URL.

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

`bin/rails feed_entries:sync_feed` runs the sync in its own process rather than through
Active Job, because the process exits when it's done. A run with no entries
synced and errors exits non-zero, so it shows as failed; the logs list each
skipped entry.

When **Sync feed** brings in a new entry, it also submits the sitemap to
Search Console, inspects new entries and marks recent ones on Mixpanel's
charts as annotations
([`Mixpanel::AnnotationService`](app/services/mixpanel/annotation_service.rb)),
skipping any already marked. For that, the service account needs the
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
Reports leave them out and Overview counts them, with a link to the visits.
After a change to the rule, run `bin/rails mixpanel:rebuild_sessions`.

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
day's whole export, since Mixpanel has no API for its billing).

```bash
bin/rails 'mixpanel:sync[7]'          # the last 7 days (default 3, at most 45)
bin/rails mixpanel:rebuild_sessions   # after a change to how sessions are built
```

Each day synced is one of the project's 60 export queries an hour; the
**Mixpanel quota** page counts them from the external calls recorded, and a
sync keeps within 48 of them.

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
unstarted sync can simply be requested again. Emailing subscribers notes
everyone it's meant for before the job starts, and takes each off once mailed,
so whoever a restart leaves out is listed on the entry's page, with
**Send again** once nothing has gone out for 15 minutes. If jobs ever need to
survive restarts, move to a persistent adapter and a Render background worker.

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

# Mixpanel's raw export and app APIs, through a service account
# (Organization settings → Service accounts) with access to the project.
mixpanel:
  project_id: "4088180"
  service_account_username: name.mp-service-account
  service_account_secret: ...
  data_host: data.mixpanel.com   # data-eu.mixpanel.com or data-in.mixpanel.com for those residencies
  monthly_events: 1000000        # the plan's allowance, for Monitoring → Mixpanel → Usage (Free plan if left out)
  monthly_replays: 10000

# A service account with access to the Search Console property.
google:
  client_email: ...
  private_key: ...
  search_console_site: ...
  recaptcha_project_id: ...

recaptcha:
  site_key: ...
  secret_key: ...
  # min_score: ...             # optional

mailer:
  from: ...
  unsubscribe_secret: ...

# Sends the mail.
brevo:
  smtp_login: ...
  smtp_key: ...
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
