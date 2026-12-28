# encoding: UTF-8

module AdminMailerHelper
  # Green and red only past the typical band, so ordinary scatter stays grey.
  LAUNCH_VERDICT_COLORS = {
    above: "#047857",
    below: "#b91c1c",
    typical: "#64748b"
  }.freeze

  # Flags name the admin page by its path helper, as the dashboard links
  # them; a mail needs the absolute URL.
  def flag_url(flag)
    route, params = flag.path
    public_send(route.to_s.sub(/_path\z/, "_url"), **params)
  end

  def launch_verdict_color(measure)
    LAUNCH_VERDICT_COLORS.fetch(measure.verdict, "#0f172a")
  end

  def launch_percent(ratio)
    number_to_percentage(ratio * 100, precision: 0)
  end

  def mixpanel_share_label(report)
    share = report.mixpanel_share
    share ? launch_percent(share) : "—"
  end

  # The home page's path is "/", which chomping the slash would leave empty.
  def launch_page_url(report)
    page_view_url(report.path.chomp("/").presence || "/")
  end
end
