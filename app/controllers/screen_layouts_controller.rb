# encoding: UTF-8

# Exists so each screen opens the way it was set up, rather than the way it
# was built.
class ScreenLayoutsController < ApplicationController
  CHOICES = [
    :period, :compare, :exclude, :granularity,
    :sort, :direction, :per_page, :tab, :density, :row_numbers, :sticky_header,
    {shown: [], hidden: []}
  ].freeze

  before_action :set_layout, only: %i[edit update destroy]

  def index
    @layouts = ScreenLayout.all
    @saved_searches = SavedSearch.all.sort_by(&:name).group_by(&:list)
  end

  def edit
  end

  # Back to the page the dialog was opened over, so it shows its new layout
  # straight away.
  def update
    @layout.save(params.permit(*CHOICES))
    redirect_back_or_to screen_layouts_path,
                        notice: "Saved the layout of #{layout_name}.",
                        status: :see_other
  end

  def destroy
    @layout.reset!
    redirect_back_or_to screen_layouts_path,
                        notice: "Reset #{layout_name} to its default layout.",
                        status: :see_other
  end

  private

  def set_layout
    @layout = ScreenLayout.find(params[:screen])
  end

  def layout_name
    if @layout.is_a?(DashboardLayout)
      "the dashboard"
    else
      @layout.label.downcase_first
    end
  end
end
