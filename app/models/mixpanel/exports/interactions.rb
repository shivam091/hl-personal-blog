# encoding: UTF-8

module Mixpanel
  module Exports
    class Interactions < Base
      # The page draws its cards from these too, so a card and its export can't
      # drift apart.
      COUNTED = {
        "shares" => ["share", %i[event_label method], "Where"],
        "copies" => ["prose_copy", %i[entry_title], "Entry"],
        "copy-kinds" => ["prose_copy", %i[language whole_block], "Language · whole block"],
        "sandbox-downloads" => ["sandbox_download", %i[event_label method], "Sandbox · how"],
        "sandbox-external" => ["sandbox_open_external", %i[event_label], "Sandbox"],
        "sandbox-edits" => ["sandbox_edit", %i[event_label], "Sandbox"],
        "demos" => ["demo_interact", %i[demo method], "Demo · how"],
        "contact-links" => ["contact_link_clicked", %i[destination link_location], "Where to · from"],
        "downloads" => ["download_resume", %i[event_label], "File"],
        "covers" => ["cover_image_open", %i[path], "Page"],
        "not-found" => ["page_not_found", %i[path], "Address"],
        "consent" => ["consent_choice", %i[choice previous_choice], "Answer · before"]
      }.freeze

      TABLES = {
        "shares" => ["Shares", "Every place an entry was shared to, and how"],
        "copies" => ["Copied from entries", "Copies from each entry"],
        "copy-kinds" => ["What was copied", "Copies by language and whether the whole block was taken"],
        "sandbox-downloads" => ["Sandbox downloads", "Downloads of each sandbox, and how"],
        "sandbox-external" => ["Sandboxes opened elsewhere", "Each sandbox opened outside the blog"],
        "sandbox-edits" => ["Sandboxes edited", "Edits to each sandbox"],
        "demos" => ["Demos played with", "Each demo played with, and how"],
        "contact-links" => ["Contact links followed", "Each contact link followed, and where from"],
        "downloads" => ["Downloads", "Each file downloaded"],
        "covers" => ["Cover images opened", "Each page whose cover image was opened"],
        "not-found" => ["Pages not found", "Every address that wasn't found"],
        "consent" => ["Cookie answers", "Each cookie answer Mixpanel has, and the one before it; declines never reach it"]
      }.freeze

      COUNTED.each do |key, (name, by, label)|
        define_method(key.tr("-", "_")) do |csv|
          total = report.counted_total(name)
          earlier = previous&.counted_total(name)
          was = if previous
            previous.counted(name, by: by, limit: nil).to_h do |value, count, sessions|
              [value, [count, sessions]]
            end
          else
            {}
          end
          csv << [label, "Times", "Sessions"]
          csv << ["Total", cell(total.first, earlier&.first), cell(total.last, earlier&.last)]
          report.counted(name, by: by, limit: nil).each do |value, count, sessions|
            csv << [value, cell(count, was.dig(value, 0)), cell(sessions, was.dig(value, 1))]
          end
        end
      end
    end
  end
end
