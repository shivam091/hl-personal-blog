# encoding: UTF-8

class NewsletterMailer < ApplicationMailer
  TYPE_EMOJIS = {
    "tutorial" => "📘",
    "snippet" => "✂️",
    "series" => "📚",
    "project" => "🛠️",
    "goodie" => "🎁"
  }.freeze
  # A goodie is a tool to use and a project work to look over, so asking
  # the reader to read one would promise the wrong thing.
  TYPE_ACTIONS = {"project" => "See", "goodie" => "Try"}.freeze
  # Without these a mail client's click reaches the blog with no referrer,
  # and reads as a direct visit.
  CAMPAIGN = {
    utm_source: "newsletter",
    utm_medium: "email",
    utm_campaign: "new_entry"
  }.freeze

  helper_method :campaign_url, :published_on

  # One mail per subscriber rather than one to all, so no one sees the
  # others' addresses.
  def new_entry(entry, subscriber)
    deliver_with_logging(__method__) do
      @entry = entry
      @type = entry.type.presence_in(FeedEntry::TYPES) || "post"
      @action = TYPE_ACTIONS.fetch(@type, "Read")
      @campaign = campaign_for(entry)
      @home_url = campaign_url(blog_url, "header")
      add_unsubscribe_links(subscriber)
      # Brevo hands the tag back on every event it posts for the mail, so
      # an open or click can be put down to the entry it announced.
      headers["X-Mailin-Tag"] = entry.url

      mail(to: [subscriber.email], subject: "New #{@type}: #{entry.name}")
    end
  end

  private

  # utm_id tells one entry's mail from another's, which utm_campaign can't
  # as every mail shares it; utm_term is the entry's type, so it can be told
  # how posts, tutorials and snippets draw readers.
  def campaign_for(entry)
    CAMPAIGN.merge(utm_id: URI.parse(entry.url).path.delete_prefix("/").parameterize, utm_term: @type)
  rescue URI::InvalidURIError
    # Without an id the mail is still tagged by the rest, rather than failing the send.
    CAMPAIGN.merge(utm_term: @type)
  end

  # Shared by the mail's HTML and text parts, so both date the entry alike.
  def published_on(entry)
    entry.published_at.in_time_zone.strftime("%B %-d, %Y")
  end

  # utm_content names the link, so the title, the button and the footer
  # can be told apart.
  def campaign_url(url, content)
    return url if url.blank?

    uri = URI.parse(url)
    uri.query = URI.encode_www_form(URI.decode_www_form(uri.query.to_s) + @campaign.merge(utm_content: content).to_a)
    uri.to_s
  rescue URI::InvalidURIError
    # An unparseable URL is linked untagged rather than failing the whole send.
    url
  end

  # On the blog rather than here, as the blog is always up, while this app
  # may be asleep when the link is clicked. Left out when the blog's address
  # isn't known, rather than linking somewhere that doesn't exist.
  def add_unsubscribe_links(subscriber)
    return unless blog_url

    token = subscriber.unsubscribe_token
    @unsubscribe_url = "#{blog_url}/unsubscribe/#{token}"
    # Gmail and Yahoo require one-click unsubscribe (RFC 8058) of bulk
    # senders, and post to this from their own unsubscribe button, which
    # can't show the confirm page.
    headers["List-Unsubscribe"] = "<#{blog_url}/api/unsubscribe/#{token}>"
    headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
  end
end
