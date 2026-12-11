require_relative 'boot'

require 'rails'
# Pick the frameworks you want:
require 'active_model/railtie'
require 'active_job/railtie'
require 'active_record/railtie'
# require "active_storage/engine"
require 'action_controller/railtie'
# require 'action_mailer/railtie'
# require "action_mailbox/engine"
# require "action_text/engine"
require 'action_view/railtie'
# require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

# DockerImage comes from config/boot.rb, which line 1 loads. Here, before the
# application class, so no environment but the configured one gets as far as
# building it.
DockerImage.verify_environment!(__dir__, Rails.env)

module Solectrus
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks middleware])

    # Collapse sensor definition subdirectories so that files like
    # app/lib/sensor/definitions/battery/battery_charging_power.rb
    # define Sensor::Definitions::BatteryChargingPower (not ::Battery::BatteryChargingPower)
    Rails.autoloaders.main.collapse("#{root}/app/lib/sensor/definitions/*")

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    config.time_zone = ENV.fetch('TZ', 'Europe/Berlin')

    # config.eager_load_paths << Rails.root.join("extras")

    # Don't generate system test files.
    config.generators.system_tests = nil

    config.exceptions_app = ->(env) { ErrorsController.action(:show).call(env) }

    # Add custom error status codes
    config.action_dispatch.rescue_responses['ForbiddenError'] = :forbidden

    # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
    # the I18n.default_locale when a translation cannot be found).
    config.i18n.available_locales = %i[en de]
    config.i18n.default_locale = :en

    config.x.app_host = ENV.fetch('APP_HOST', nil).presence

    config.x.frame_ancestors =
      ENV
        .fetch('FRAME_ANCESTORS', '')
        .split(',')
        .map(&:strip)
        .compact_blank
        .presence

    config.x.plausible_url = ENV['PLAUSIBLE_URL'].presence
    # Empty turns the geocoding off (see Place::Nominatim)
    config.x.nominatim_url = ENV.fetch('NOMINATIM_URL', 'https://nominatim.openstreetmap.org').strip.presence
    config.x.honeybadger.api_key = ENV['HONEYBADGER_API_KEY'].presence
    config.x.rorvswild.api_key = ENV['RORVSWILD_API_KEY'].presence
    config.x.co2_emission_factor = ENV.fetch('CO2_EMISSION_FACTOR', 401).to_i # g / kWh
    config.x.currency = ENV.fetch('CURRENCY', 'EUR').to_s.strip.upcase.presence || 'EUR' # ISO-4217 code, e.g. EUR, CHF, USD
    config.x.country = ENV.fetch('COUNTRY', nil).to_s.strip.upcase.presence # ISO-3166 code, e.g. DE, AT, CH

    config.x.influx.token = ENV.fetch('INFLUX_TOKEN', nil)
    config.x.influx.schema = ENV.fetch('INFLUX_SCHEMA', 'http')
    config.x.influx.host = ENV.fetch('INFLUX_HOST', nil)
    config.x.influx.port = ENV.fetch('INFLUX_PORT', 8086)
    config.x.influx.bucket = ENV.fetch('INFLUX_BUCKET', nil)
    config.x.influx.org = ENV.fetch('INFLUX_ORG', nil)
    # Seven connections per web thread, because a request can hold more than
    # one: Sensor::SummaryBuilder and DailyBatch each run up to four queries
    # in parallel futures (sum, aggregations, meters, states). While they run,
    # each of the three steps of Summary::Steps queries in a future of its own
    # (Sensor::Summarizer::StepRun). The pool opens a connection only when it
    # is first needed, so unused slots cost nothing.
    # Sized rather than configurable - a setting of its own could only ever be
    # too small (queueing) or too large (idle sockets).
    config.x.influx.pool_size = ENV.fetch('RAILS_MAX_THREADS', 3).to_i * 7

    config.after_initialize do
      extend RakeHelper

      # Skip initialization for certain rake tasks that don't need it
      # (assets:precompile, db:create, db:migrate, db:prepare)
      next if skip_initialization?

      ThemeConfig.setup(ENV)

      # The block below already reads and resets tables, so a test database
      # with an older schema fails before rails_helper can load the current
      # one. Load it here instead, rails_helper then finds nothing to do.
      ActiveRecord::Migration.maintain_test_schema! if Rails.env.test?

      ActiveRecord::Base.connection_pool.with_connection do
        if ActiveRecord::Base.connection.table_exists?(:settings)
          # Ensure settings are seeded on every start
          Setting.seed!

          # Check for updates before sensor initialization
          # This ensures update check logging happens first
          UpdateCheck.instance.latest unless Rails.env.test?

          # Initialize sensor system after database is ready
          Sensor::Registry.all
          Sensor::Config.setup(ENV, validate_summaries: true)

          # After a rollback to an older version (see PriceDynamic). Before
          # its migration, no entry can be dynamic.
          Price.adopt_rollback_amounts! if ActiveRecord::Base.connection.column_exists?(:prices, :dynamic)
        end
      end

      if Rails.cache.respond_to?(:redis)
        # Check Redis connection. The cache store fails safe without Redis, so
        # any Redis error (refused, timeout, missing or wrong password) must
        # not stop the boot either.
        begin
          Rails.cache.redis.with(&:ping)
          Rails.logger.info 'Redis available, cache enabled'
        rescue Redis::BaseError => e
          Rails.logger.error "Redis unavailable: #{e.message}"
        end
      end

      if ENV['INFLUX_POLL_INTERVAL'].present?
        Rails.logger.warn(
          'INFLUX_POLL_INTERVAL is deprecated and no ' \
            'longer used (the interval is now auto-tuned). You can safely ' \
            'remove this variable from your configuration.',
        )
      end

      Rails.logger.info(
        "[Influx::PollInterval] starting with interval=#{Influx::PollInterval.current.to_i}s",
      )
    end

    config.after_initialize do
      next if Rails.env.local?

      # Frozen after boot, and all four together. Guarded by eager_load,
      # because a nested constant that is autoloaded into a frozen class raises
      # FrozenError. The Singleton instances come first for the same reason.
      if Rails.application.config.eager_load
        UpdateCheck.instance
        UpdateCheck::Grant.instance
        ApplicationPolicy.instance

        [UpdateCheck, UpdateCheck::Grant, PremiumStatus, ApplicationPolicy].each(&:freeze)
      end
    end

    config.x.installation_date =
      Date.parse ENV.fetch('INSTALLATION_DATE', '2020-01-01')

    config.x.admin_password = ENV.fetch('ADMIN_PASSWORD', nil).presence
    config.x.lockup_codeword = ENV.fetch('LOCKUP_CODEWORD', nil).presence

    # Disable preloading JS/CSS via Link header to avoid browser warnings like this one:
    # "... was preloaded using link preload but not used within a few seconds ..."
    config.action_view.preload_links_header = false

    # Component previews, shown by Lookbook in development and rendered by
    # spec/components/previews_spec.rb in test. ViewComponent enables them in
    # these two environments only.
    config.view_component.previews.paths << "#{root}/spec/components/previews"
    config.view_component.previews.default_layout = 'component_preview'
    config.view_component.previews.controller = 'MyPreviewController'
  end
end
