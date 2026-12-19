# encoding: UTF-8

module Reports
  module CountriesHelper
    # On the table rather than each cell, as thousands of empty cells repeating
    # their classes would be most of the page.
    PAGES_TABLE_CLASS = "border-separate border-spacing-0 #{ChartsHelper::HEAT_TABLE_CLASS} " \
      "[&_td]:min-w-12 [&_td]:p-0.5 [&_td]:text-center [&_td]:tabular-nums [&_td]:text-slate-300"
    # Opaque, or the cells would show through as they scroll beneath. The
    # shadows reach past the scroller's edges, since rounding at some zoom
    # levels leaves a gap there that the cells show through too.
    PAGES_CORNER_CLASS = "sticky top-0 left-0 z-20 border-b border-slate-200 bg-slate-50 " \
      "px-3 py-1.5 text-left font-medium " \
      "shadow-[-8px_0_var(--color-slate-50),0_-8px_var(--color-slate-50),-8px_-8px_var(--color-slate-50)]"
    PAGES_HEADING_CLASS = "sticky top-0 z-10 border-b border-slate-200 bg-slate-50 " \
      "px-1 py-1.5 text-center font-medium whitespace-nowrap shadow-[0_-8px_var(--color-slate-50)]"
    PAGES_NAME_CLASS = "sticky left-0 z-10 w-40 min-w-40 max-w-40 bg-white px-3 py-0.5 text-left " \
      "font-medium shadow-[-8px_0_var(--color-white)] sm:w-96 sm:min-w-96 sm:max-w-96"
    COUNTRY_TABLE_HEADINGS = {
      "country" => "Country",
      "views" => "Views",
      "likes" => "Likes",
      "like_rate" => "Like rate",
      "subscribers" => "Subs",
      "subscriber_rate" => "Subs / view",
      "messages" => "Messages"
    }.freeze
    NO_BANNER_TITLE = "No banner shown — only readers in the EEA, UK and Switzerland, or of unknown country, are asked"

    def country_table_headings(extras, banners, bots = nil)
      headings = COUNTRY_TABLE_HEADINGS.dup
      headings["search_clicks"] = "Google clicks" if extras.include?(:search_clicks)
      headings["search_impressions"] = "Google impressions" if extras.include?(:search_impressions)
      headings["yandex_clicks"] = "Yandex clicks" if extras.include?(:yandex_clicks)
      headings["yandex_impressions"] = "Yandex impressions" if extras.include?(:yandex_impressions)
      headings["mixpanel_views"] = "Mixpanel views" if extras.include?(:mixpanel_views)
      headings.merge!("banners" => "Banners", "accept_rate" => "Accept rate") if banners
      headings["bots"] = "Bot hits" if bots
      headings
    end

    def country_table_titles
      asked = "Only readers in the EEA, UK and Switzerland, or of unknown country, are asked, so other countries show —."
      {
        "banners" => "Times the consent banner was shown, once per browser session. #{asked}",
        "accept_rate" => "Accepted ÷ answered, once a country has #{CountryBanners::MIN_ANSWERS_FOR_RATE}+ answers. #{asked}",
        "bots" => "Kept out of the views. Counted by where the bot's server is, not who runs it."
      }
    end

    def country_figure(row, metric, previous)
      value = row.public_send(metric)
      parts = [number_with_delimiter(value)]
      if previous
        parts << row_change(value, previous[metric][row.country], DashboardHelper::HIGHER_IS_BETTER)
      end
      safe_join(parts.compact, " ")
    end

    def no_banner_dash
      tag.span("—", class: "text-slate-500", title: NO_BANNER_TITLE)
    end

    def page_country_cells(table, page)
      safe_join(table.countries.map do |code|
        cell = table[page, code]
        next tag.td("0") unless cell

        tip = chart_tip("#{page} · #{country_label(code)}", page_country_readings(cell))
        tag.td(heat_cell(
          compact_number(cell.views),
          cell.views,
          table.max,
          tip: tip,
          class: "scroll-mt-10 scroll-ml-44 sm:scroll-ml-100"
        ))
      end)
    end

    # A column a bot would make the table far too wide.
    def bot_country_cells(bots, page)
      safe_join(bots.countries.keys.map do |code|
        names = bots.names_for(page, code)
        next tag.td("0") if names.empty?

        hits = names.values.sum
        tip = chart_tip(
          "#{page} · #{country_label(code)}",
          ranked_counts(names).map do |name, count|
            {value: number_with_delimiter(count), name: name}
          end
        )
        tag.td(heat_cell(compact_number(hits), hits, bots.max, tip: tip, class: "scroll-mt-10 scroll-ml-44 sm:scroll-ml-100"))
      end)
    end

    def bot_countries(bots)
      bots.countries.transform_keys { |code| country_label(code) }
    end

    # Without it, figures lower than the bot hits shown elsewhere would look like a mistake.
    def unnamed_bots_note(bots)
      return unless bots.unnamed.positive?

      since = if bots.first_day
        "which began on #{l(bots.first_day)}"
      else
        "which begins with the next bot"
      end
      "#{pluralize(number_with_delimiter(bots.unnamed), "more hit")} came before names and countries were recorded, #{since}."
    end

    def page_country_readings(cell)
      others = {
        "Likes" => cell.likes,
        "Sign-ups" => cell.signups,
        "Mixpanel views" => cell.mixpanel_views,
        "Google clicks" => cell.clicks,
        "Google impressions" => cell.impressions,
        "Yandex clicks" => cell.yandex_clicks,
        "Yandex impressions" => cell.yandex_impressions
      }.compact.map do |name, count|
        {value: number_with_delimiter(count), name: name}
      end
      if cell.position
        position = number_with_precision(cell.position, precision: 1)
        others << {value: position, name: "Google position"}
      end

      cell_readings("Views", cell.views, cell.views_before, @period.previous.to_s) + others
    end
  end
end
