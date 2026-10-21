# encoding: UTF-8

class Filtering
  # A Select that takes several values at once, read from name[] in the URL,
  # for comparing a handful of choices without a page per pair.
  class MultiSelect < Select
    def read(params)
      picked = Array(params[name]).map(&:to_s) & values
      {name => picked.presence}
    end

    def apply(scope, values)
      values[name] ? scope.where(field.in => values[name]) : scope
    end

    # One chip a value, so each can be dropped on its own.
    def chips(values)
      Array(values[name]).map { |value| ["#{label}: #{choice_label(value)}", name, value] }
    end

    def exact_query(value)
      {name => [value]} if values.include?(value)
    end

    def to_partial_path
      "shared/filtering/fields/multi_select"
    end
  end
end
