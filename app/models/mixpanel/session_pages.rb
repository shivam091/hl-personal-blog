# encoding: UTF-8

module Mixpanel
  # A visit's pages in the order seen, each with the events sent while it was
  # open, as both a stored session and its drill-down need them, so the two
  # always agree.
  class SessionPages
    include Enumerable

    def initialize(events)
      @events = events.sort_by do |event|
        [event.time || Time.zone.at(0), event.id]
      end
    end

    def each(&block)
      pairs.each(&block)
    end

    # Stored on every page of every session, so nothing that is never read
    # back from there: the view id matters only while a visit is put
    # together, and the drill-down works the rest out from the events.
    def rows
      pairs.map do |page, _|
        page.except("view_id", "exit_type", "engagement_step")
      end
    end

    private

    def pairs
      @pairs ||= begin
        pages = []
        @events.each do |event|
          # Says where the visit began, which its first page view says too.
          next if event.name == Event::SESSION_START

          if event.name == Event::PAGE_VIEW
            # A vital or an error sent a moment before the page view already
            # opened the page, so the view takes it over.
            if pages.last &&
              pages.last[0]["unviewed"] &&
              pages.last[0]["path"] == event.path
              pages.last[0].delete("unviewed")
              # Only a page view says what the page is.
              pages.last[0].merge!("title" => event.page_title, "at" => event.time, "content_group" => event.content_group)
              pages.last[1] << event
            else
              pages << [page_for_event(event), [event]]
            end
            next
          end

          pair = open_page(pages, event)
          unless pair
            # Events before the first page view still say which page the
            # visit was on.
            next unless event.path

            pair = [page_for_event(event).merge("unviewed" => true), []]
            pages << pair
          end
          pair[1] << event
          read(pair[0], event) if event.name == Event::PAGE_LEAVE
        end
        pages
      end
    end

    def page_for_event(event)
      {
        "path" => event.path,
        "title" => event.page_title,
        "at" => event.time,
        "content_group" => event.content_group,
        "engaged_seconds" => 0,
        "max_scroll_percent" => 0
      }
    end

    # Each page_leave carries only the seconds since the one before, so they
    # add up, while scroll is the furthest reached.
    def read(page, event)
      page["view_id"] ||= event.view_id
      page["engaged_seconds"] += event.prop(:engaged_seconds).to_i
      page["max_scroll_percent"] = [page["max_scroll_percent"], event.prop(:max_scroll_percent).to_i.clamp(0, 100)].max
      page["last_heading"] = event.prop(:last_heading) if event.prop(:last_heading).present?
      page["exit_type"] = event.prop(:exit_type) if event.prop(:exit_type).present?
      # Leaves in the same second can sort either way, so the last one isn't
      # always the furthest.
      page["engagement_step"] = [page["engagement_step"], event.engagement_step].compact.max_by do |step|
        EngagedViews::STEPS.keys.index(step)
      end
    end

    # The same view where the event names one, since a visit can open one path
    # more than once.
    def open_page(pages, event)
      return pages.last if event.path.blank?

      pages.reverse_each.find do |page, _|
        page["path"] == event.path &&
          (event.view_id.nil? || page["view_id"].nil? || page["view_id"] == event.view_id)
      end ||
        pages.reverse_each.find { |page, _| page["path"] == event.path }
    end
  end
end
