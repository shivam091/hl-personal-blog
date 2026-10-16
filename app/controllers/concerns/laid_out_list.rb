# encoding: UTF-8

# Shared, so every list finds what's saved for it the same way, from the
# layout it names in LIST_LAYOUT.
module LaidOutList
  extend ActiveSupport::Concern

  private

  def list_layout
    ListLayout.find(self.class::LIST_LAYOUT) if self.class.const_defined?(:LIST_LAYOUT)
  end
end
