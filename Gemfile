# encoding: UTF-8

source "https://rubygems.org"

ruby "4.0.10"

gem "rails", "~> 8.1"
gem "propshaft", "~> 1.3"

# The standalone CLI, so building CSS needs no Node.
gem "tailwindcss-rails", "~> 4.6"
gem "puma", "~> 8.1"
gem "importmap-rails", "~> 2.2"
gem "turbo-rails", "~> 2.0"
gem "stimulus-rails", "~> 1.3"
gem "jbuilder", "~> 2.15"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

gem "bootsnap", "~> 1.26", require: false

gem "thruster", "~> 0.1", require: false

gem "mongoid", "~> 9.1"

gem "haml-rails", "~> 3.1"

gem "rack-cors", "~> 3.0"

# Not a default gem since Ruby 3.4, so it must be declared.
gem "csv", "~> 3.3"

gem "faraday", "~> 2.15"

# Search Console exports its generative AI report only as a spreadsheet, so
# there is no API to read it from.
gem "roo", "~> 4.0"

# A failed sync would otherwise be seen only in the next day's digest.
gem "web-push", "~> 3.1"

# So a leaked password alone doesn't open the admin.
gem "rotp", "~> 6.4"

group :development, :test do
  gem "rspec-rails", "~> 8.0"
  gem "database_cleaner-mongoid", "~> 2.0"
  gem "debug", "~> 1.11", platforms: %i[ mri windows ], require: "debug/prelude"
  gem "bundler-audit", "~> 0.9", require: false
  gem "brakeman", "~> 8.1", require: false
  gem "rubocop-rails-omakase", "~> 1.1", require: false
end

group :development do
  gem "web-console", "~> 4.3"
end

group :test do
  gem "capybara", "~> 3.40"
  gem "selenium-webdriver", "~> 4.51"
end
