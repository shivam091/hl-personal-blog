# encoding: UTF-8

require "spec_helper"

ENV["RAILS_ENV"] ||= "test"

require_relative '../config/environment'

# Specs wipe every collection, which must never happen to production's.
abort("The Rails environment is running in production mode!") if Rails.env.production?

require "rspec/rails"
require "database_cleaner/mongoid"

Rails.root.glob("spec/support/**/*.rb").sort_by(&:to_s).each { |f| require f }

RSpec.configure do |config|
  # So rspec-rails does not expect an Active Record connection.
  config.use_active_record = false

  config.filter_rails_from_backtrace!

  # Examples must not see each other's documents; :deletion because
  # database_cleaner-mongoid has no :truncation.
  config.before(:suite) do
    DatabaseCleaner[:mongoid].strategy = :deletion
    DatabaseCleaner[:mongoid].clean_with(:deletion)

    # The cleaner keeps indexes, so ones a commit checked earlier declared,
    # and no model here does, are dropped before they fail an insert.
    Rails.application.eager_load!
    Mongoid::Tasks::Database.remove_undefined_indexes
    Mongoid::Tasks::Database.create_indexes
  end

  config.around(:each) do |example|
    DatabaseCleaner[:mongoid].cleaning { example.run }
  end
end
