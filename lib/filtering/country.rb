# encoding: UTF-8

class Filtering
  # A Select whose Unknown choice has to find every way a missing country was
  # stored, which matching the picked code alone wouldn't.
  class Country < Select
    def apply(scope, values)
      values[name] ? scope.from_country(values[name]) : scope
    end
  end
end
