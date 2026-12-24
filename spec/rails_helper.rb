require 'simplecov'
SimpleCov.start 'rails'

# Every parallel_tests worker needs its own InfluxDB bucket, otherwise the
# cleanup after one example deletes the points another worker just wrote.
# config/application.rb reads INFLUX_BUCKET while it boots, so the name must be
# final before config/environment is required below. That is also why dotenv
# runs here instead of waiting for its railtie. Dotenv never overwrites a key
# that ENV already has, so the later load by the railtie changes nothing.
# spec/support/influx_bucket.rb creates the bucket if it does not exist yet.
require 'dotenv'
Dotenv.load('.env.test.local', '.env.test')

# A plain bin/rspec run has no TEST_ENV_NUMBER, and the suffix is then empty.
# rubocop:disable-next ThreadSafety/EnvMutation -- process-wide on purpose,
# in the single thread that loads the suite.
ENV['INFLUX_BUCKET'] = "#{ENV.fetch('INFLUX_BUCKET', nil)}#{ENV.fetch('TEST_ENV_NUMBER', nil)}"

# This file is copied to spec/ when you run 'rails generate rspec:install'
require 'spec_helper'
ENV['RAILS_ENV'] ||= 'test'
require_relative '../config/environment'
# Prevent database truncation if the environment is production
if Rails.env.production?
  abort('The Rails environment is running in production mode!')
end
require 'rspec/rails'
# Add additional requires below this line. Rails is not loaded until this point!

require 'webmock/rspec'

# Requires supporting ruby files with custom matchers and macros, etc, in
# spec/support/ and its subdirectories. Files matching `spec/**/*_spec.rb` are
# run as spec files by default. This means that files in spec/support that end
# in _spec.rb will both be required and run as specs, causing the specs to be
# run twice. It is recommended that you do not name files matching this glob to
# end with _spec.rb. You can configure this pattern with the --pattern
# option on the command line or in ~/.rspec, .rspec or `.rspec-local`.
#
# The following line is provided for convenience purposes. It has the downside
# of increasing the boot-up time by auto-requiring all files in the support
# directory. Alternatively, in the individual `*_spec.rb` files, manually
# require only the support files necessary.
#
Rails.root.glob('spec/support/**/*.rb').sort.each { |f| require f }

# Checks for pending migrations and applies them before tests are run.
# If you are not using ActiveRecord, you can remove these lines.
begin
  ActiveRecord::Migration.maintain_test_schema!
rescue ActiveRecord::PendingMigrationError => e
  abort e.to_s.strip
end
RSpec.configure do |config|
  # Remove this line if you're not using ActiveRecord or ActiveRecord fixtures
  # config.fixture_paths = [Rails.root.join('spec', 'fixtures')]

  # If you're not using ActiveRecord, or you'd prefer not to run each of your
  # examples within a transaction, remove the following line or assign false
  # instead of true.
  config.use_transactional_fixtures = true

  # Settings are cached outside the database, so a write in one example
  # survives the rollback of its transaction and leaks into whatever example
  # runs next. Dropping the cache makes every example read the (restored)
  # database state again.
  config.before { Setting.clear_cache }

  # Rails resets Current between requests, but not between examples outside
  # a request. Without the reset, an example reads the cars of the one
  # before it.
  config.before { Current.reset }

  # Disable transactional fixtures for system tests to allow data sharing
  # System tests have read-only access to shared InfluxDB and Postgres data
  config.around(:each, type: :system) do |example|
    self.use_transactional_tests = false
    # rspec-rails runs every example in the Rails executor, which turns on the
    # query cache. The server thread writes through its own connection, and that
    # does not clear the cache of the test thread. Without the cache, an example
    # always reads what the page has just saved.
    ActiveRecord::Base.uncached { example.run }
  end

  # Seed prices and settings once for the entire test suite.
  # Settings are wiped first so seed! produces fresh values on a persistent
  # local test DB (otherwise a stale setup_id ages out the grace period).
  config.before(:suite) do
    Price.delete_all
    Price.seed!
    Setting.delete_all
    Setting.clear_cache
    Setting.seed!

    # System tests run without a transaction, and their pages create the cars
    # (see Car.configured) and the charging sessions of the daily build
    ChargingSession.delete_all
    Car.delete_all
  end

  # You can uncomment this line to turn off ActiveRecord support entirely.
  # config.use_active_record = false

  # RSpec Rails can automatically mix in different behaviours to your tests
  # based on their file location, for example enabling you to call `get` and
  # `post` in specs under `spec/controllers`.
  #
  # You can disable this behaviour by removing the line below, and instead
  # explicitly tag your specs with their type, e.g.:
  #
  #     RSpec.describe UsersController, type: :controller do
  #       # ...
  #     end
  #
  # The different available types are documented in the features, such as in
  # https://rspec.info/features/6-0/rspec-rails
  config.infer_spec_type_from_file_location!

  # Filter lines from Rails gems in backtraces.
  config.filter_rails_from_backtrace!
  # arbitrary gems may also be filtered via:
  # config.filter_gems_from_backtrace("gem name")
end
