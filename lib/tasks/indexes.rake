# encoding: UTF-8

namespace :db do
  # Not Mongoid's own remove_undefined_indexes, which judges each model
  # alone and so would drop an index another model sharing the collection
  # defines.
  desc "List the indexes no model defines and drop them once confirmed (YES=1 drops without asking): bin/rails db:remove_unneeded_indexes"
  task remove_unneeded_indexes: :environment do
    Rails.application.eager_load!
    # Every client, since Mixpanel's collections can be on a database of their own.
    databases = Mongoid.models.reject(&:embedded?).map(&:mongo_client).uniq(&:object_id).map do |client|
      "#{client.database.name} on #{client.cluster.addresses.map(&:host).uniq.join(", ")}"
    end.uniq
    puts "== #{Rails.env}: #{databases.join("; ")} =="

    # By namespace rather than name, so two databases' collections of one
    # name aren't judged together.
    unneeded = Mongoid.models.reject(&:embedded?).group_by do |model|
      model.collection.namespace
    end.sort.flat_map do |name, models|
      # The frontend owns the indexes of the collections whose models declare
      # none, and relies on them, such as the unique ones that count a view
      # or like once.
      next [] if models.all? { |model| model.index_specifications.empty? }

      indexes = begin
        models.first.collection.indexes.to_a
      rescue Mongo::Error::OperationFailure
        [] # The collection doesn't exist yet, so it has no indexes.
      end
      indexes.reject do |index|
        index["name"] == "_id_" || models.any? do |model|
          model.index_specification(index["key"].symbolize_keys, index["name"])
        end
      end.map { |index| [name, index, models.first.collection] }
    end
    next puts("No unneeded indexes.") if unneeded.empty?

    unneeded.each do |name, index, _|
      puts "  #{name}: #{index["name"]} #{index["key"].to_h.to_json}#{" (unique)" if index["unique"]}"
    end
    unless ENV["YES"].present?
      print "Drop #{unneeded.one? ? "this index" : "these #{unneeded.size} indexes"}? [y/N] "
      next puts("Nothing dropped.") unless $stdin.gets.to_s.strip.match?(/\Ay(es)?\z/i)
    end

    unneeded.each do |name, index, collection|
      collection.indexes.drop_one(index["name"])
      puts "  Dropped #{name}: #{index["name"]}"
    end
  end
end
