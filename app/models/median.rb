# encoding: UTF-8

# Unlike Percentile's nearest rank, halfway between the middle two of an even
# count, since with the few values these figures have either one alone would
# swing the result.
class Median
  class << self
    def of(values)
      return if values.empty?

      sorted = values.sort
      (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]) / 2.0
    end
  end
end
