# encoding: UTF-8

# Every choice is drawn with the page, so picking another needs no request.
module InPlaceHelper
  # Each bucket has a readout of its own, so days over a longer period would
  # weigh more than the rest of the page; those are asked for when picked.
  LONGEST_SENT = 100

  # Drawn once for what's shown and what's sent, so a choice reads the same
  # whether the server or the browser puts it on the page.
  def in_place(param, choices, picked:, usual:, part: nil)
    drawn = [picked, *choices].uniq.index_with do |choice|
      own_chart_marks([param, *part]) { capture { yield choice } }
    end
    shown = tag.div(drawn.fetch(picked))
    choices.empty? ? shown : safe_join([shown, in_place_choices(param, usual, drawn.slice(*choices))])
  end

  # The part tells apart the charts one picker switches, where they can't all
  # be drawn as one.
  def in_place_buckets(granularity, period: @period, part: nil)
    choices = ChartGranularity.options(period).map(&:last)
    sent = choices.select { |by| period.days.fdiv(ChartGranularity::LENGTHS.fetch(by)) <= LONGEST_SENT }
    in_place(granularity.param, sent, picked: granularity.by, usual: granularity.default, part: part) { |by| yield granularity.on(by) }
  end

  # Beside its text rather than in a script, which would be read as part of
  # the heading it's in.
  def in_place_title(granularity)
    titles = ChartGranularity::BUCKETS.keys.index_with { |by| yield by }
    tag.span(titles.fetch(granularity.by), data: {in_place_title: granularity.param, titles: titles})
  end

  # As data, since hidden markup would repeat ids and be found by whatever
  # looks for the one on show. It has to follow the element it redraws.
  # Only what could end the script is escaped, as escaping every quote's
  # ampersand doubles the size.
  def in_place_choices(param, usual, drawn)
    json = JSON.generate(drawn.transform_values(&:to_str), script_safe: true).gsub("<!--", '\\u003c!--')
    tag.script(json.html_safe, type: "application/json", data: {in_place: param, usual: usual})
  end
end
