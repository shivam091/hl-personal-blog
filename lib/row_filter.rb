# encoding: UTF-8

# Narrows a report's rows only, as Search Console's table filter does, so
# the totals and the trend still describe everything searched. Kept in the
# URL, so sorting, paging or another period doesn't lose it.
class RowFilter
  PREFIX = "row_"
  TEXT_OPERATORS = {
    "contains" => "Contains",
    "excludes" => "Does not contain",
    "is" => "Is"
  }.freeze
  NUMBER_OPERATORS = {
    "gt" => "Greater than",
    "lt" => "Less than",
    "eq" => "Equals"
  }.freeze
  CHIP_WORDS = {
    "contains" => "contains",
    "excludes" => "doesn't contain",
    "is" => "is",
    "gt" => ">",
    "lt" => "<",
    "eq" => "="
  }.freeze
  # A figure is typed as the table shows it, so CTR in percent and to the
  # shown precision; otherwise 4.7% could neither equal nor exceed 4.7.
  FORMATS = {
    count: [1, 1],
    percent: [100, 0.1],
    rate: [100, 0.01],
    position: [1, 0.1],
    score: [1, 0.01],
    ratio: [1, 0.01],
    milliseconds: [1, 1],
    duration: [1, 1]
  }.freeze

  # A text column with candidates is matched in Ruby against the names each
  # candidate is shown or known by, since what's stored (a country code)
  # isn't what's read. A figure worked out when it's shown, rather than
  # stored, is matched by its expression.
  Column = Struct.new(
    :field,
    :label,
    :kind,
    :format,
    :candidates,
    :names,
    :expression,
    keyword_init: true
  ) do
    def param
      "#{PREFIX}#{field}"
    end

    def operator_param
      "#{param}_op"
    end

    def operators
      kind == :text ? TEXT_OPERATORS : NUMBER_OPERATORS
    end

    def default_operator
      operators.keys.first
    end

    def unit
      "%" if FORMATS.dig(format, 0) == 100
    end
  end

  Condition = Struct.new(:column, :operator, :value) do
    def chip
      shown = column.kind == :text ? "“#{value}”" : "#{typed}#{column.unit}"
      "#{column.label} #{CHIP_WORDS.fetch(operator)} #{shown}"
    end

    # As it was typed, so 5 doesn't come back as 5.0.
    def typed
      return value if column.kind == :text

      value == value.floor ? value.to_i.to_s : value.to_s
    end
  end

  attr_reader :columns, :conditions

  def initialize(params, columns:)
    @columns = columns
    @conditions = columns.filter_map { |column| read(params, column) }
  end

  def any?
    conditions.any?
  end

  def condition_for(column)
    conditions.find { |condition| condition.column == column }
  end

  def selector
    worked_out, stored = conditions.partition do |condition|
      condition.column.expression
    end
    selector = stored.to_h do |condition|
      [condition.column.field.to_s, match(condition)]
    end
    selector["$expr"] = {
      "$and" => worked_out.flat_map { |condition| expression_match(condition) }
    } if worked_out.any?
    selector
  end

  # The default operator needs no param, so a plain filter's URL stays short.
  def query
    conditions.each_with_object({}) do |condition, query|
      column = condition.column
      query[column.param] = condition.typed
      query[column.operator_param] = condition.operator unless condition.operator == column.default_operator
    end
  end

  def removal(column)
    {column.param => nil, column.operator_param => nil}
  end

  private

  # A figure that doesn't read as a number is dropped rather than read as
  # zero, which would quietly filter by something never typed.
  def read(params, column)
    raw = params[column.param].to_s.strip
    return if raw.empty?

    operator = params[column.operator_param].presence_in(column.operators.keys) ||
                 column.default_operator
    value = if column.kind == :text
      raw
    else
      Float(raw.delete(",%"), exception: false)
    end
    Condition.new(column, operator, value) if value
  end

  def match(condition)
    if condition.column.kind == :text
      text_match(condition)
    else
      number_match(condition)
    end
  end

  def text_match(condition)
    pattern = Regexp.escape(condition.value)
    regex = condition.operator == "is" ? /\A#{pattern}\z/i : /#{pattern}/i
    column = condition.column
    if column.candidates
      found = column.candidates.call.select do |value|
        column.names.call(value).any? { |name| name.to_s.match?(regex) }
      end
      return {(condition.operator == "excludes" ? "$nin" : "$in") => found}
    end

    condition.operator == "excludes" ? {"$not" => regex} : regex
  end

  def number_match(condition)
    low, high = bounds(condition)
    case condition.operator
    when "gt" then {"$gte" => high}
    when "lt" then {"$lt" => low}
    else {"$gte" => low, "$lt" => high}
    end
  end

  # A figure that can't be worked out (no clicks to divide) is left out,
  # since an expression ranks it below every number and "less than" would
  # take it in.
  def expression_match(condition)
    low, high = bounds(condition)
    figure = condition.column.expression
    compared = case condition.operator
    when "gt" then [{"$gte" => [figure, high]}]
    when "lt" then [{"$lt" => [figure, low]}]
    else [{"$gte" => [figure, low]}, {"$lt" => [figure, high]}]
    end
    [{"$ne" => [figure, nil]}, *compared]
  end

  # Where the shown, rounded figure changes, so "equals 4.7" catches every
  # CTR shown as 4.7% and "greater than 4.7" none of them.
  def bounds(condition)
    scale, step = FORMATS.fetch(condition.column.format, [1, 1])
    [(condition.value - step / 2.0) / scale, (condition.value + step / 2.0) / scale]
  end
end
