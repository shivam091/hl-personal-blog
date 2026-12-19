# encoding: UTF-8

class Filtering
  class Countries < MultiSelect
    include CountryExclusion
  end
end
