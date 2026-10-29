# encoding: UTF-8

# A list counts all time until a span is picked, so every span, the default
# one included, is named in the URL to be told from all time. Only a span
# is compared, as all time has nothing before it.
class ListPeriod < Period
  def initialize(params, **options)
    super
    @all_time = params[:from].blank? && params[:to].blank?
  end

  def all_time?
    @all_time
  end

  def query
    if all_time?
      {}
    else
      {from: picked_from.iso8601, to: picked_to.iso8601, **compare_query}
    end
  end

  def compare?
    !all_time? && super
  end

  # Told from the span it would otherwise be, since a list's default one is
  # named in the URL too.
  def preset?(preset)
    preset == :all_time ? all_time? : !all_time? && super
  end

  def preset
    all_time? ? :all_time : super
  end

  def custom?
    !all_time? && super
  end

  def preset_query(preset)
    return {} if preset == :all_time

    from, to = preset_range(preset)
    {from: from.iso8601, to: to.iso8601, **compare_query}
  end
end
