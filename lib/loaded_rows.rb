# encoding: UTF-8

# Rows sorted or merged in Ruby rather than in the database, wrapped so they
# page and export like a query's.
class LoadedRows
  include Enumerable

  def initialize(rows)
    @rows = rows
  end

  def each(&block)
    return to_enum(:each) unless block

    @rows.each(&block)
  end

  def count(*args, &block)
    args.empty? && !block ? @rows.size : super
  end

  def skip(count)
    self.class.new(@rows.drop(count))
  end

  def limit(count)
    self.class.new(@rows.first(count))
  end

  def to_csv(columns, comparison = {})
    GroupedScope.csv(self, columns, comparison)
  end
end
