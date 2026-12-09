module ServiceVersions
  RECOMMENDED_INFLUXDB_VERSION = Gem::Version.new('2.10').freeze
  private_constant :RECOMMENDED_INFLUXDB_VERSION

  def self.fetch_influxdb
    raw = Influx.version
    version = Gem::Version.new(raw.delete_prefix('v'))

    if version < RECOMMENDED_INFLUXDB_VERSION
      Rails.logger.warn(
        "InfluxDB version #{version} detected. " \
          "Consider upgrading to #{RECOMMENDED_INFLUXDB_VERSION} for best compatibility and performance.",
      )
    end

    version
  rescue StandardError => e
    Rails.logger.error("Error determining InfluxDB version: #{e.message}")
    nil
  end

  def self.fetch_postgresql
    raw = ApplicationRecord.connection.select_value('SHOW server_version')&.split&.first
    Gem::Version.new(raw) if raw
  rescue StandardError
    nil
  end

  # The section "server" of INFO, or an empty hash without a Redis cache.
  # Never anything else, because .fetch_redis reads it outside this rescue.
  def self.fetch_redis_info
    return {} unless Rails.cache.respond_to?(:redis)

    info = Rails.cache.redis.with { |r| r.info('server') }
    info.is_a?(Hash) ? info : {}
  rescue StandardError
    {}
  end

  # Valkey counts as a variant of Redis. It answers INFO like Redis, but its
  # redis_version is always 7.2.4, for compatibility. So it is named by its own
  # version, as text with its name in front, like "valkey-8.1.4". The update
  # server reads no leading number there and does not judge it against the
  # release lines of Redis.
  def self.fetch_redis(info = fetch_redis_info)
    valkey = version_from(info['valkey_version'])
    return "valkey-#{valkey}" if valkey

    version_from(info['redis_version'])
  end

  def self.version_from(raw)
    Gem::Version.new(raw) if raw.present?
  rescue ArgumentError
    nil
  end
  private_class_method :version_from

  # Eagerly determined at module load (single-threaded by Zeitwerk), so the
  # `attr_reader` accessors below are thread-safe afterwards.
  @influxdb = fetch_influxdb
  @postgresql = fetch_postgresql
  @redis = fetch_redis

  class << self
    attr_reader :influxdb, :postgresql, :redis
  end

  # Valkey is no Gem::Version (see .fetch_redis) and counts as unknown here
  def self.at_least?(service, version_string)
    current = public_send(service)
    return false unless current.is_a?(Gem::Version)

    current >= Gem::Version.new(version_string)
  end
end
