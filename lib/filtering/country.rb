# encoding: UTF-8

class Filtering
  class Country < Select
    include CountryExclusion
  end
end
