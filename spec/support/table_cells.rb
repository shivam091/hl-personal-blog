# encoding: UTF-8

module TableCellsHelpers
  # Without the row-number column, so a spec counts columns as the figures
  # read and doesn't shift when a layout turns numbering on or off.
  def unnumbered_cells(row)
    cells = row.css("th, td")
    numbered = row.ancestors("table").first&.at_css("thead th[aria-label='Row number']")
    numbered ? cells.drop(1) : cells.to_a
  end
end

RSpec.configure { |config| config.include TableCellsHelpers, type: :request }
