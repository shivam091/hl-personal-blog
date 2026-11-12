# encoding: UTF-8

require "rails_helper"

RSpec.describe Period do
  let(:today) { Date.new(2026, 10, 12) }

  def period(params = {}, **options)
    described_class.new(
      ActionController::Parameters.new(params),
      today: today,
      **options
    )
  end

  it "covers the most recent full days when no dates are given, with no params in the URL" do
    expect([period.from, period.to, period.days]).to eq([Date.new(2026, 9, 14), Date.new(2026, 10, 11), 28])
    expect(period.query).to eq({})
    expect(period.preset?(28)).to be_truthy
  end

  it "leaves another page's defaults out of a link there, rather than this page's own" do
    weekly = described_class.new(
      {},
      default_preset: 7,
      default_compare: "week",
      default_exclude: "today",
      today: today
    )

    expect(weekly.query).to eq({})
    expect(weekly.query_for).to eq(from: "2026-10-05", to: "2026-10-11", exclude: "today", compare: "week")
    expect(period({}).query_for(default_preset: 7, default_exclude: "today")).to eq(from: "2026-09-14", to: "2026-10-11", exclude: "none")
    expect(weekly.query).to eq({})
  end

  it "has an all time span from the day the blog began to yesterday" do
    all = period(period.preset_query(:all_time))

    expect([all.from, all.to]).to eq([Date.new(2026, 6, 1), Date.new(2026, 10, 11)])
    expect(all.preset).to eq(:all_time)
    expect(all.custom?).to be(false)
    expect(described_class.preset_label(all.preset)).to eq("All time")
  end

  it "reads dates from the URL, swapping them when typed the wrong way round" do
    custom = period({from: "2026-10-10", to: "2026-10-01"})

    expect([custom.from, custom.to]).to eq([Date.new(2026, 10, 1), Date.new(2026, 10, 10)])
    expect(custom.query).to eq(from: "2026-10-01", to: "2026-10-10")
  end

  it "ignores dates it can't read" do
    expect(period({from: "garbage", to: "2026-13-40"}).to).to eq(Date.new(2026, 10, 11))
  end

  it "offers the same number of days just before for comparison" do
    previous = period({from: "2026-10-01", to: "2026-10-10"}).previous

    expect([previous.from, previous.to]).to eq([Date.new(2026, 9, 21), Date.new(2026, 9, 30)])
  end

  it "compares a whole calendar month or year with the one before, however many days each has" do
    march = period({from: "2026-03-01", to: "2026-03-31"}).previous
    year = period({from: "2025-01-01", to: "2025-12-31"}).previous

    expect([march.from, march.to]).to eq([Date.new(2026, 2, 1), Date.new(2026, 2, 28)])
    expect([year.from, year.to]).to eq([Date.new(2024, 1, 1), Date.new(2024, 12, 31)])
  end

  it "links presets ending yesterday, leaving the default one out of the URL" do
    expect(period.preset_query(7)).to eq(from: "2026-10-05", to: "2026-10-11")
    expect(period.preset_query(28)).to eq({})
    expect(period(default_days: 90).preset_query(90)).to eq({})
  end

  it "offers yesterday as a day, compared with the day before" do
    day = period({from: "2026-10-11", to: "2026-10-11"})

    expect(period.preset_query(1)).to eq(from: "2026-10-11", to: "2026-10-11")
    expect(day.preset?(1)).to be_truthy
    expect([day.previous.from, day.previous.to]).to eq([Date.new(2026, 10, 10), Date.new(2026, 10, 10)])
    expect(Period::PRESETS.map { |preset| Period.preset_label(preset) })
      .to eq(["Today", "Yesterday", "7 days", "28 days", "This week", "This month", "This quarter", "Last quarter", "This year", "Last 3 months", "Last 6 months", "Last 8 months", "Last 12 months", "Last 16 months"])
  end

  it "offers today so far, compared with yesterday" do
    day = period(period.preset_query(:today))

    expect(period.preset_query(:today)).to eq(from: "2026-10-12", to: "2026-10-12")
    expect(day.preset?(:today)).to be_truthy
    expect(day.custom?).to be_falsy
    expect([day.previous.from, day.previous.to]).to eq([Date.new(2026, 10, 11), Date.new(2026, 10, 11)])
  end

  it "offers this month up to yesterday, keeping the one just ended on a month's first day" do
    expect(period.preset_query(:this_month)).to eq(from: "2026-10-01", to: "2026-10-11")
    expect(period({}, today: Date.new(2026, 3, 1)).preset_query(:this_month)).to eq(from: "2026-02-01", to: "2026-02-28")
    expect(period({from: "2026-09-01", to: "2026-09-11"}, today: Date.new(2026, 9, 12)).preset).to eq(:this_month)
  end

  it "offers this week up to yesterday, compared with the same weekdays a week earlier" do
    expect(period.preset_query(:this_week)).to eq(from: "2026-10-05", to: "2026-10-11")
    expect(period({}, today: Date.new(2026, 10, 15)).preset_query(:this_week)).to eq(from: "2026-10-12", to: "2026-10-14")

    this = period({from: "2026-10-12", to: "2026-10-14"}, today: Date.new(2026, 10, 15))
    expect([this.preset?(:this_week), this.custom?]).to eq([true, false])
    expect([this.previous.from, this.previous.to]).to eq([Date.new(2026, 10, 5), Date.new(2026, 10, 7)])
    expect(period({from: "2026-10-12", to: "2026-10-14", compare: "year"}, today: Date.new(2026, 10, 15)).previous.from).to eq(Date.new(2025, 10, 12))

    monday = period({from: "2026-10-12", to: "2026-10-12"}, today: Date.new(2026, 10, 13))
    expect([monday.previous.from, monday.previous.to]).to eq([Date.new(2026, 10, 11), Date.new(2026, 10, 11)])
  end

  it "compares with the same days a month back when asked, a month's last day standing for the last day of the one before" do
    back = ->(from, to) {
      period({from: from, to: to, compare: "month"}).previous.then do |previous|
        [previous.from.iso8601, previous.to.iso8601]
      end
    }

    expect(back.("2026-10-01", "2026-10-11")).to eq(["2026-09-01", "2026-09-11"])
    expect(back.("2026-04-01", "2026-04-30")).to eq(["2026-03-01", "2026-03-31"])
    expect(back.("2026-03-01", "2026-03-31")).to eq(["2026-02-01", "2026-02-28"])
    expect(back.("2028-03-01", "2028-03-31")).to eq(["2028-02-01", "2028-02-29"])
    expect(back.("2026-03-01", "2026-03-30")).to eq(["2026-02-01", "2026-02-28"])
    expect(back.("2026-01-15", "2026-01-31")).to eq(["2025-12-15", "2025-12-31"])
    expect(back.("2026-07-31", "2026-07-31")).to eq(["2026-06-30", "2026-06-30"])
    expect(period({from: "2026-10-01", to: "2026-10-11", compare: "month"}).query).to eq(from: "2026-10-01", to: "2026-10-11", compare: "month")
  end

  it "offers this quarter up to yesterday, and the last whole quarter compared with the one before it" do
    expect(period.preset_query(:this_quarter)).to eq(from: "2026-10-01", to: "2026-10-11")
    expect(period.preset_query(:last_quarter)).to eq(from: "2026-07-01", to: "2026-09-30")

    last = period(period.preset_query(:last_quarter))
    expect(last.preset?(:last_quarter)).to be_truthy
    expect([last.previous.from, last.previous.to]).to eq([Date.new(2026, 4, 1), Date.new(2026, 6, 30)])
    this = period(period.preset_query(:this_quarter))
    expect([this.previous.from, this.previous.to]).to eq([Date.new(2026, 9, 20), Date.new(2026, 9, 30)])
  end

  it "keeps this quarter on the one just ended on a quarter's first day, since it runs to yesterday" do
    first_day = period({}, today: Date.new(2026, 10, 1))

    expect(first_day.preset_query(:this_quarter)).to eq(from: "2026-07-01", to: "2026-09-30")
    expect(first_day.preset_query(:last_quarter)).to eq(from: "2026-04-01", to: "2026-06-30")
  end

  it "offers this year up to yesterday, compared with the same days a year earlier" do
    expect(period.preset_query(:this_year)).to eq(from: "2026-01-01", to: "2026-10-11")

    this = period(period.preset_query(:this_year))
    expect([this.preset?(:this_year), this.custom?, this.preset]).to eq([true, false, :this_year])
    expect([this.previous.from, this.previous.to]).to eq([Date.new(2025, 1, 1), Date.new(2025, 10, 11)])
    expect(period({from: "2026-01-01", to: "2026-02-10"}).previous.from).to eq(Date.new(2025, 11, 21))
  end

  it "keeps this year on the one just ended on New Year's Day, compared with the whole year before" do
    new_year = period({}, today: Date.new(2027, 1, 1))
    expect(new_year.preset_query(:this_year)).to eq(from: "2026-01-01", to: "2026-12-31")

    whole = period(new_year.preset_query(:this_year), today: Date.new(2027, 1, 1))
    expect([whole.previous.from, whole.previous.to]).to eq([Date.new(2025, 1, 1), Date.new(2025, 12, 31)])
  end

  it "offers whole months back to the same day, ending yesterday" do
    expect(period.preset_query(:last_3_months)).to eq(from: "2026-07-12", to: "2026-10-11")
    expect(period.preset_query(:last_16_months)).to eq(from: "2025-06-12", to: "2026-10-11")

    six = period(period.preset_query(:last_6_months))
    expect([six.preset?(:last_6_months), six.custom?, six.preset]).to eq([true, false, :last_6_months])
    expect(period({from: "2026-10-01", to: "2026-10-05"}).preset).to be_nil
  end

  it "is custom only when no preset covers its dates" do
    expect(period.custom?).to be_falsy
    expect(period({from: "2026-07-01", to: "2026-09-30"}).custom?).to be_falsy
    expect(period({from: "2026-10-01", to: "2026-10-05"}).custom?).to be_truthy
  end

  it "compares with the same dates a year back when asked, keeping that choice in its links" do
    yearly = period({from: "2026-09-01", to: "2026-09-30", compare: "year"})

    expect([yearly.previous.from, yearly.previous.to]).to eq([Date.new(2025, 9, 1), Date.new(2025, 9, 30)])
    expect(yearly.query).to eq(from: "2026-09-01", to: "2026-09-30", compare: "year")
    expect(yearly.preset_query(28)).to eq(compare: "year")
    expect(yearly.preset_query(7)).to eq(from: "2026-10-05", to: "2026-10-11", compare: "year")
    expect(period({from: "2028-02-29", to: "2028-02-29", compare: "year"}).previous.from).to eq(Date.new(2027, 2, 28))
  end

  it "gives the dates another comparison would judge it against" do
    expect([period.previous_with("year").from, period.previous_with("year").to]).to eq([Date.new(2025, 9, 14), Date.new(2025, 10, 11)])
    expect(period({compare: "year"}).previous_with("previous").from).to eq(Date.new(2026, 8, 17))
  end

  it "compares with the period before unless turned off, keeping the default out of the URL" do
    expect(period.compare).to eq("previous")
    expect(period({compare: "decade"}).compare).to eq("previous")
    expect(period.query).to eq({})
    expect(period({compare: "previous"}).query).to eq({})
    expect([period.previous.from, period.previous.to]).to eq([Date.new(2026, 8, 17), Date.new(2026, 9, 13)])

    off = period({compare: "off"})
    expect(off.compare?).to be_falsy
    expect(off.query).to eq(compare: "off")
    expect(off.preset_query(7)).to eq(from: "2026-10-05", to: "2026-10-11", compare: "off")
  end

  it "names a single day by itself rather than as a range" do
    day = period({from: "2026-10-10", to: "2026-10-10"})

    expect(day.to_s).to eq(I18n.l(Date.new(2026, 10, 10)))
    expect(period({from: "2026-10-09", to: "2026-10-10"}).to_s).to eq("#{I18n.l(Date.new(2026, 10, 9))} – #{I18n.l(Date.new(2026, 10, 10))}")
  end

  it "compares with another country over the same dates, only where pages are split by country" do
    by_country = period({compare: "country", vs: "us"}, countries: true)

    expect(by_country.compare_countries?).to be_truthy
    expect(by_country.query).to eq(compare: "country", vs: "US")
    expect([by_country.previous.from, by_country.previous.to, by_country.previous.country]).to eq([by_country.from, by_country.to, "US"])
    expect(by_country.previous.to_s).to eq("US")
    expect(by_country.previous.key).not_to eq(by_country.key)

    expect(period({compare: "country", vs: "US"}).compare).to eq("previous")
    expect(period({compare: "country"}, countries: true).compare).to eq("previous")
    expect(period({compare: "previous", vs: "US"}, countries: true).query).to eq({})
  end

  it "compares with the same days a week back when asked, so weekdays line up" do
    weekly = period({from: "2026-10-05", to: "2026-10-11", compare: "week"})

    expect([weekly.previous.from, weekly.previous.to]).to eq([Date.new(2026, 9, 28), Date.new(2026, 10, 4)])
    expect(weekly.query).to eq(from: "2026-10-05", to: "2026-10-11", compare: "week")
    expect(period(period.preset_query(:today).merge(compare: "week")).previous.from).to eq(Date.new(2026, 10, 5))
  end

  it "compares with picked dates, wherever they fall, keeping them in its links" do
    custom = period({
      from: "2026-10-01",
      to: "2026-10-10",
      compare: "custom",
      vs_from: "2026-10-11",
      vs_to: "2026-08-01"
    })

    expect(custom.compare_custom?).to be_truthy
    expect([custom.previous.from, custom.previous.to]).to eq([Date.new(2026, 8, 1), Date.new(2026, 10, 11)])
    expect(custom.query).to eq(from: "2026-10-01", to: "2026-10-10", compare: "custom", vs_from: "2026-08-01", vs_to: "2026-10-11")
    expect(custom.preset_query(28)).to eq(compare: "custom", vs_from: "2026-08-01", vs_to: "2026-10-11")
    expect(custom.previous_with("custom").from).to eq(Date.new(2026, 8, 1))

    expect(period({compare: "custom", vs_from: "2026-08-01"}).compare).to eq("previous")
    expect(period({compare: "custom", vs_from: "garbage", vs_to: "2026-08-01"}).compare).to eq("previous")
    expect(period({
      compare: "previous",
      vs_from: "2026-08-01",
      vs_to: "2026-08-02"
    }).query).to eq({})
  end

  it "still covers today when it's picked as a date" do
    expect(period({from: "2026-10-12", to: "2026-10-12"}).preset?(1)).to be_falsy
    expect(period({from: "2026-10-12", to: "2026-10-12"}).preset?(:today)).to be_truthy
    expect(period({from: "2026-10-06", to: "2026-10-12"}).to).to eq(today)
  end

  context "when excluding an unfinished stretch" do
    # A Thursday, so the current week, month and quarter each have days in them.
    let(:today) { Date.new(2026, 10, 15) }

    it "cuts the end back to before the current month, keeping the preset it was picked as" do
      cut = period(period.preset_query(:last_3_months).merge(exclude: "month"))

      expect([cut.picked_from, cut.picked_to]).to eq([Date.new(2026, 7, 15), Date.new(2026, 10, 14)])
      expect([cut.from, cut.to]).to eq([Date.new(2026, 7, 15), Date.new(2026, 9, 30)])
      expect(cut.preset).to eq(:last_3_months)
      expect(cut.query).to eq(from: "2026-07-15", to: "2026-10-14", exclude: "month")
      expect(cut.excluded_days.to_h).to eq(from: Date.new(2026, 10, 1), to: Date.new(2026, 10, 14))
    end

    it "cuts back to before the current week, and to before today, on the default span or a picked one" do
      expect(period({exclude: "week"}).to).to eq(Date.new(2026, 10, 11))
      expect(period({exclude: "week"}).query).to eq(exclude: "week")
      expect(period({from: "2026-10-01", to: "2026-10-15", exclude: "today"}).to).to eq(Date.new(2026, 10, 14))
      expect(period({from: "2026-10-01", to: "2026-10-15", exclude: "quarter"}).to).to eq(Date.new(2026, 10, 15))
    end

    it "leaves whole a period that ends before what's excluded, or that lies inside it" do
      ended = period(period.preset_query(:last_quarter).merge(exclude: "quarter"))
      expect([ended.from, ended.to, ended.cut?, ended.excluded_days]).to eq([Date.new(2026, 7, 1), Date.new(2026, 9, 30), false, nil])

      week = period(period.preset_query(:this_week).merge(exclude: "week"))
      expect([week.from, week.to, week.cut?, week.leaves_nothing?("week")]).to eq([Date.new(2026, 10, 12), Date.new(2026, 10, 14), false, true])
    end

    it "keeps what's excluded as other dates are picked, and compares the days it leaves" do
      cut = period({from: "2026-10-01", to: "2026-10-14", exclude: "week"})

      expect(cut.preset_query(7)).to eq(from: "2026-10-08", to: "2026-10-14", exclude: "week")
      expect([cut.previous.from, cut.previous.to]).to eq([Date.new(2026, 9, 20), Date.new(2026, 9, 30)])
    end

    it "names the stretch each choice leaves out, up to today, and only cuts what the period reaches" do
      week = period(period.preset_query(7))

      expect((described_class::EXCLUDES.keys - ["weekends"]).map do |key|
        week.excludable_days(key).to_h.values
      end).to eq([
        [today, today], [today - 1, today - 1], [today - 3, today - 1], [Date.new(2026, 10, 12), today], [Date.new(2026, 10, 1), today], [Date.new(2026, 10, 1), today]
      ])
      expect(described_class::EXCLUDES.keys.select { |key| week.cut?(key) }).to eq(%w[yesterday last_3_days week])
      expect(period({from: "2026-10-09", to: "2026-10-15"}).cut?("today")).to be(true)
    end

    it "cuts off yesterday or the last three full days, and today with them" do
      expect(period({exclude: "yesterday"}).to).to eq(Date.new(2026, 10, 13))
      expect(period({exclude: "last_3_days"}).to).to eq(Date.new(2026, 10, 11))
      expect(period({from: "2026-10-01", to: "2026-10-15", exclude: "yesterday"}).to).to eq(Date.new(2026, 10, 13))
    end

    it "leaves a gap where days of one's own fall inside the period, and compares it with one in the same place" do
      gapped = period({
        from: "2026-10-01",
        to: "2026-10-10",
        exclude: "custom",
        ex_from: "2026-10-05",
        ex_to: "2026-10-04"
      })

      expect([gapped.from, gapped.to, gapped.days, gapped.covered.size]).to eq([Date.new(2026, 10, 1), Date.new(2026, 10, 10), 10, 8])
      expect(gapped.excluded_days.to_h).to eq(from: Date.new(2026, 10, 4), to: Date.new(2026, 10, 5))
      expect([gapped.covers?(Date.new(2026, 10, 4)), gapped.covers_day?("2026-10-05"), gapped.covers_day?("2026-10-06")]).to eq([false, false, true])
      expect(gapped.map_days(&:day)).to eq([1, 2, 3, nil, nil, 6, 7, 8, 9, 10])
      expect(gapped.query).to eq(from: "2026-10-01", to: "2026-10-10", exclude: "custom", ex_from: "2026-10-04", ex_to: "2026-10-05")
      expect([gapped.previous.from, gapped.previous.to]).to eq([Date.new(2026, 9, 21), Date.new(2026, 9, 30)])
      expect(gapped.previous.excluded_days.to_h).to eq(from: Date.new(2026, 9, 24), to: Date.new(2026, 9, 25))
      expect(gapped.key).not_to eq(period({from: "2026-10-01", to: "2026-10-10"}).key)
    end

    it "cuts the end where days of one's own reach it, and leaves whole a period they miss or fill" do
      dates = {from: "2026-10-01", to: "2026-10-10", exclude: "custom"}
      ending = period({**dates, ex_from: "2026-10-09", ex_to: "2026-10-12"})
      missed = period({**dates, ex_from: "2026-09-01", ex_to: "2026-09-02"})
      filled = period({**dates, ex_from: "2026-09-01", ex_to: "2026-10-10"})

      expect([ending.to, ending.gap]).to eq([Date.new(2026, 10, 8), nil])
      expect([missed, filled].map do |whole|
        [whole.covered.size, whole.excluded_days]
      end).to eq([[10, nil], [10, nil]])
      expect(missed.query).to include(exclude: "custom", ex_from: "2026-09-01", ex_to: "2026-09-02")
      expect(period({**dates}).exclude).to be_nil
    end

    it "leaves the gap's days out of dated rows and timed ones" do
      gapped = period({
        from: "2026-10-01",
        to: "2026-10-10",
        exclude: "custom",
        ex_from: "2026-10-04",
        ex_to: "2026-10-05"
      })
      [3, 4, 5, 6].each do |day|
        Google::Recaptcha::Stat.create!(date: Date.new(2026, 10, day))
      end

      expect(gapped.apply(Google::Recaptcha::Stat.all).pluck(:date)).to contain_exactly(Date.new(2026, 10, 3), Date.new(2026, 10, 6))
      expect(gapped.apply_times(Message, :created_at).selector["$or"].size).to eq(2)
    end

    it "leaves out every weekend, comparing whole weeks back so the weekdays match" do
      dates = {exclude: "weekends", from: "2026-10-07", to: "2026-10-13"}
      weekdays = period(dates)

      expect(weekdays.map_days(&:day)).to eq([7, 8, 9, nil, nil, 12, 13])
      expect([weekdays.spans.size, weekdays.excluded_days, weekdays.query]).to eq([2, nil, dates])
      expect([weekdays.covers_day?("2026-10-10"), weekdays.covers_day?("2026-10-12")]).to eq([false, true])
      short = period({**dates, from: "2026-10-12"}).previous
      expect([short.from, short.to, short.covered.size]).to eq([Date.new(2026, 10, 5), Date.new(2026, 10, 6), 2])
      long = period({**dates, from: "2026-09-14"})
      expect(long.previous.covered.size).to eq(long.covered.size)
    end

    it "offers weekends only to a period with both weekends and weekdays" do
      saturday, monday, both = [%w[2026-10-10 2026-10-11], %w[2026-10-12 2026-10-14], %w[2026-10-09 2026-10-12]].map do |from, to|
        period({from: from, to: to, exclude: "weekends"})
      end

      expect([saturday, monday, both].map do |span|
        span.excludable?("weekends")
      end).to eq([false, false, true])
      expect([saturday, monday, both].map { |span| span.covered.size }).to eq([2, 3, 2])
    end

    it "ignores an exclusion it doesn't know" do
      expect(period({exclude: "year"}).exclude).to be_nil
    end
  end

  it "narrows daily stats to the days it covers, both ends included" do
    [Date.new(2026, 9, 13), Date.new(2026, 9, 14), Date.new(2026, 10, 11), today].each do |date|
      Google::Recaptcha::Stat.create!(date: date)
    end

    expect(period.apply(Google::Recaptcha::Stat.all).pluck(:date)).to contain_exactly(Date.new(2026, 9, 14), Date.new(2026, 10, 11))
  end
end
