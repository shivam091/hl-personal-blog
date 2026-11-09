# encoding: UTF-8

module Google
  module SearchConsole
    # A row a day repeated a key's URL, search type and dimensions on every
    # day, which made up most of what was stored, and gave each index an
    # entry a day. So a key's days are stored together in one document a
    # month (a day for hours), and the model reads through a view, under the
    # name the rows were kept in, that splits it back into a row a day, so
    # every report still reads, filters and groups rows as before.
    module Bucketed
      extend ActiveSupport::Concern

      # Short, and zero counts left out, since these are written once for
      # every day of every key and are the bulk of what's stored.
      FIGURES = {clicks: "c", impressions: "i", position: "p"}.freeze
      COUNTS = %i[clicks impressions].freeze
      DAY_MS = 86_400_000
      HOUR_MS = 3_600_000

      class Days
        def bucket_field = :month
        def slots_field = :days
        def slot_fields = [:date]

        def bucket_value(stat)
          stat.date.beginning_of_month
        end

        def slot(stat)
          format("%02d", stat.date.day)
        end

        def read_fields
          {"date" => {"$add" => ["$month", {"$multiply" => [{"$subtract" => [{"$toInt" => "$slot.k"}, 1]}, DAY_MS]}]}}
        end
      end

      # An hour goes in its Pacific day, as hours since that day's midnight
      # rather than by clock hour, since a day that leaves summer time has
      # one clock hour twice.
      class Hours
        def initialize(time_zone)
          @time_zone = time_zone
        end

        def bucket_field = :date
        def slots_field = :hours
        def slot_fields = [:hour_at]

        def bucket_value(stat)
          stat.date
        end

        def slot(stat)
          format("%02d", ((stat.hour_at - stat.date.in_time_zone(@time_zone)) / 3600).round)
        end

        def read_fields
          midnight = {
            "$dateFromParts" => {
              "year" => {"$year" => "$date"},
              "month" => {"$month" => "$date"},
              "day" => {"$dayOfMonth" => "$date"},
              "timezone" => @time_zone
            }
          }
          {"hour_at" => {"$add" => [midnight, {"$multiply" => [{"$toInt" => "$slot.k"}, HOUR_MS]}]}}
        end
      end

      class << self
        def models
          [Stat, CountryStat, DeviceStat, AppearanceStat, HourStat, QueryCountryStat]
        end

        def view_names
          models.map { |model| model.collection_name.to_s }
        end

        # Run with each index build, so a deploy brings the views' pipelines
        # up to date. A collection of rows still under a view's name is only
        # replaced when asked, since replacing it drops the rows.
        def create_views(replace: false)
          models.each { |model| model.create_view(replace: replace) }
        end
      end

      class_methods do
        # A bucket per model, so each keeps the indexes its own reports need.
        def bucketed(fields, layout:, filtered:, per_page:)
          @layout = layout
          bucket_field = layout.bucket_field
          keys = [:search_type, :page, *(fields - layout.slot_fields)]
          @bucket_keys = [bucket_field, *keys]
          bucket_name = "#{collection_name}_#{bucket_field.to_s.pluralize}"
          # The model's own client, since the view reading the bucket can
          # only be made in the bucket's database.
          storage = {collection: bucket_name, client: storage_options[:client]}.compact

          bucket = Class.new
          const_set(:Bucket, bucket)
          bucket.class_eval do
            include Mongoid::Document

            store_in(**storage)
            index(keys.index_with(1).merge(bucket_field => 1), {unique: true})
            index({page_path: 1, bucket_field => 1}) if per_page
            Array(filtered).each do |field|
              index({field => 1, bucket_field => 1}) unless layout.slot_fields.include?(field)
            end
          end
        end

        def layout = @layout

        def bucket_keys = @bucket_keys

        def bucket_collection
          self::Bucket.collection
        end

        # Rows can't be written or deleted through the view, so emptying a
        # model empties its buckets.
        def delete_all
          bucket_collection.delete_many.deleted_count
        end

        def view_pipeline
          figures = {
            "clicks" => {"$ifNull" => ["$slot.v.#{FIGURES[:clicks]}", 0]},
            "impressions" => {"$ifNull" => ["$slot.v.#{FIGURES[:impressions]}", 0]},
            "position" => "$slot.v.#{FIGURES[:position]}"
          }
          [
            {"$addFields" => {"slot" => {"$objectToArray" => "$#{layout.slots_field}"}}},
            {"$unwind" => "$slot"},
            {
              "$addFields" => {
                # Unique per row, since rows compare equal by id.
                "_id" => {"$concat" => [{"$toString" => "$_id"}, "-", "$slot.k"]},
                **layout.read_fields,
                **figures
              }
            },
            {"$addFields" => {"ctr" => {"$cond" => [{"$gt" => ["$impressions", 0]}, {"$divide" => ["$clicks", "$impressions"]}, 0.0]}}},
            {"$unset" => ["slot", layout.slots_field.to_s, *("month" if layout.bucket_field == :month)]}
          ]
        end

        def create_view(replace: false)
          database = mongo_client.database
          name = collection_name.to_s
          existing = database.list_collections(filter: {name: name}).first
          if existing.nil?
            database.command(create: name, viewOn: bucket_collection.name, pipeline: view_pipeline)
          elsif existing["type"] == "view"
            database.command(collMod: name, viewOn: bucket_collection.name, pipeline: view_pipeline)
          elsif replace
            database[name].drop
            database.command(create: name, viewOn: bucket_collection.name, pipeline: view_pipeline)
          else
            warn "#{name} is still a collection of rows, so its view wasn't made; run bin/rails google:search_console:rebuild"
          end
        end
      end

      private

      # Mongoid's own steps for writing a document, pointed at the bucket so
      # validation, callbacks and change tracking work as for any document.
      def insert_as_root
        write_to_bucket
      end

      def update_document(options = {})
        prepare_update(options) { write_to_bucket }
      end

      def delete_as_root
        self.class.bucket_collection.update_one(bucket_selector, {"$unset" => {slot_path => ""}})
        true
      end

      # Given the id the view reads it back with, so a row just written
      # equals the same row read.
      def write_to_bucket
        values = {"page_path" => page_path, slot_path => slot_figures}
        bucket = self.class.bucket_collection.find_one_and_update(
          bucket_selector,
          {"$set" => values},
          upsert: true,
          return_document: :after,
          projection: {_id: 1}
        )
        self._id = "#{bucket["_id"]}-#{self.class.layout.slot(self)}" if new_record?
      end

      def bucket_selector
        layout = self.class.layout
        self.class.bucket_keys.to_h do |field|
          value = if field == layout.bucket_field
            layout.bucket_value(self)
          else
            self[field]
          end
          [field.to_s, value.is_a?(Date) ? value.mongoize : value]
        end
      end

      def slot_path
        "#{self.class.layout.slots_field}.#{self.class.layout.slot(self)}"
      end

      def slot_figures
        FIGURES.each_with_object({}) do |(field, key), figures|
          value = self[field]
          unless value.nil? || (COUNTS.include?(field) && value.zero?)
            figures[key] = value
          end
        end
      end
    end
  end
end
