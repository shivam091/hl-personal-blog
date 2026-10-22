# encoding: UTF-8

# Rails looks up the locale's format afresh for every figure, which on a page
# of charts is a fifth of the time it takes to draw. The same figures come up
# again and again, in a readout, a table and another bucket's chart.
module NumberMemoHelper
  def number_with_delimiter(number, options = {})
    kept_number(:delimiter, number, options) { super }
  end

  def number_to_percentage(number, options = {})
    kept_number(:percentage, number, options) { super }
  end

  private

  # A figure added to in one place would otherwise change everywhere else.
  def kept_number(kind, number, options)
    @kept_numbers ||= {}
    (@kept_numbers[[kind, number, options]] ||= yield).dup
  end
end
