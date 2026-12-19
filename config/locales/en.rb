# encoding: UTF-8

# Ruby rather than YAML so long strings can be split across lines and
# commented, which YAML makes awkward.
{
  en: {
    # One format across the app, so dates read the same on every page; times
    # carry their zone so it's never a guess whether they're IST or UTC.
    date: {
      formats: {
        default: "%-d %b, %Y",
        short: "%-d %b, %Y",
        long: "%-d %b, %Y",
        # For a phone's narrow period bar, where a range writes its year once.
        compact: "%-d %b %Y",
        day_month: "%-d %b"
      }
    },
    time: {
      formats: {
        default: "%-d %b, %Y %H:%M %Z",
        short: "%-d %b, %Y %H:%M %Z",
        long: "%-d %b, %Y %H:%M %Z"
      }
    },
    activemodel: {
      attributes: {
        request_log_clearance: {
          from: "Start date",
          to: "End date",
          local_only: "Only local request logs"
        },
        "google/sync_range": {
          from: "Start date",
          to: "End date"
        },
        "google/search_console/hour_clearance": {
          from: "Start date",
          to: "End date"
        },
        "mixpanel/issue_clearance": {
          from: "Start date",
          to: "End date"
        }
      }
    },
    mongoid: {
      attributes: {
        feed_entry: {
          url: "URL",
          _id: "URL",
          name: "Title",
          description: "Description",
          type: "Type",
          published_at: "Published",
          last_modified_at: "Updated",
          tags: "Tags",
          categories: "Categories"
        },
        sitemap_page: {
          url: "URL",
          last_modified_at: "Last modified"
        },
        tag: {
          name: "Name"
        },
        category: {
          name: "Name"
        },
        page_view: {
          url: "URL",
          visitor_count: "Visitors",
          unique_visitor_count: "Unique visitors",
          engaged_count: "Engaged views",
          bot_count: "Bot hits",
          updated_at: "Last updated"
        },
        page_like: {
          url: "URL",
          like_count: "Likes",
          updated_at: "Last liked",
          created_at: "First liked"
        },
        newsletter_subscriber: {
          email: "Email",
          country: "Country",
          subscribed_at: "Subscribed"
        },
        message: {
          name: "Name",
          email: "Email",
          message: "Message",
          recaptcha_score: "reCAPTCHA score",
          country: "Country",
          created_at: "Sent"
        }
      }
    }
  }
}
