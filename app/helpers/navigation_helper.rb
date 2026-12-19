# encoding: UTF-8

module NavigationHelper
  NavLink = Struct.new(
    :label,
    :full_label,
    :icon,
    :path,
    :current,
    keyword_init: true
  )
  NavMenu = Struct.new(:label, :icon, :links, keyword_init: true) do
    def current
      links.any?(&:current)
    end
  end

  class << self
    # So a submenu's link still names what it belongs to when it's listed
    # without its submenu.
    def sublabel(menu, item)
      item[:full_label] || "#{menu} #{item[:label].downcase_first}"
    end

    # So a page is named the same wherever its link appears without its
    # menus.
    def flat_entries(entries = Rails.application.config_for(:navigation).fetch(:links))
      entries.flat_map do |entry|
        next [entry] unless entry[:items]

        entry[:items].flat_map do |item|
          if item[:items]
            item[:items].map do |sub|
              sub.merge(label: sublabel(item[:label], sub))
            end
          else
            [item]
          end
        end
      end
    end
  end

  def navigation
    navigation_entries.map { |entry| nav_entry(entry) }
  end

  # Read when rendering rather than at boot, so editing the file shows up
  # without restarting the server; the file is tiny, so this costs nothing.
  def navigation_entries
    Rails.application.config_for(:navigation).fetch(:links)
  end

  # Built from the same entries as the menus, so the two can't disagree.
  def nav_trail(entries)
    entry = entries.find(&:current)
    return [] unless entry
    return [[entry.label, entry.path]] unless entry.is_a?(NavMenu)

    link = entry.links.find(&:current)
    return [] unless link
    unless link.is_a?(NavMenu)
      return [[entry.label, nil], [link.label, link.path]]
    end

    sub = link.links.find(&:current)
    sub ? [[entry.label, nil], [link.label, nil], [sub.label, sub.path]] : []
  end

  def add_breadcrumb(label, path = nil)
    page_breadcrumbs << [label, path]
  end

  def page_breadcrumbs
    @page_breadcrumbs ||= []
  end

  def current_nav_place(entries)
    trail = nav_trail(entries)
    [trail[0...-1].map(&:first), trail.last.first] if trail.any?
  end

  # A page under a list link, such as a record's own page, names itself from
  # its title, less what follows the dash, since the trail already names that.
  def breadcrumb_trail
    return [] unless authenticated? && request.path != root_path

    trail = nav_trail(navigation)
    return [] if trail.empty?

    list_path = trail.last.last
    crumbs = trail + page_breadcrumbs
    if page_breadcrumbs.empty? &&
      list_path &&
      request.path != list_path &&
      content_for?(:title)
      title = content_for(:title).to_str
      crumbs << [title.include?(" – ") ? title.rpartition(" – ").first : title, nil]
    end
    crumbs
  end

  def back_link(label, path)
    link_to path, class: "mb-4 inline-flex items-center gap-1.5 text-sm font-medium text-slate-600 hover:text-slate-900" do
      safe_join([icon("arrow-left"), label], "\n")
    end
  end

  # Marked current for screen readers too, not only by its colour.
  def state_tab_link(label, url, current, size_class)
    link_to label, url, class: [size_class, tab_state_class(current)], aria: {current: (current ? "true" : nil)}
  end

  private

  def nav_entry(entry)
    return nav_link(entry) unless entry[:items]

    nav_menu(entry, entry[:items].map do |item|
      item[:items] ? submenu(item) : nav_link(item)
    end)
  end

  def submenu(entry)
    nav_menu(entry, entry[:items].map do |item|
      nav_link(item, full_label: NavigationHelper.sublabel(entry[:label], item))
    end)
  end

  def nav_menu(entry, links)
    NavMenu.new(label: entry[:label], icon: entry[:icon], links: links)
  end

  def nav_link(entry, full_label: entry[:label])
    path = public_send(:"#{entry[:route]}_path")

    # The root path is a prefix of everything, so it only matches exactly; others
    # match by whole segments, so /reports/content isn't current on /reports/content-decay,
    # and give way to a longer one that matches, as a section's overview at its own root does.
    current = if path == root_path
      request.path == root_path
    else
      within?(path) && nav_paths.none? do |other|
        other.length > path.length && within?(other)
      end
    end

    NavLink.new(
      label: entry[:label],
      full_label: full_label,
      icon: entry[:icon],
      path: path,
      current: current
    )
  end

  def within?(path)
    request.path == path || request.path.start_with?("#{path}/")
  end

  def nav_paths
    @nav_paths ||= NavigationHelper.flat_entries(navigation_entries).map do |entry|
      public_send(:"#{entry[:route]}_path")
    end
  end
end
