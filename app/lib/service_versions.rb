module ServiceVersions
  RECOMMENDED_INFLUXDB_VERSION = Gem::Version.new('2.10').freeze
  private_constant :RECOMMENDED_INFLUXDB_VERSION

  # The report to the update server reads the versions while UpdateCheck holds
  # its lock (see UserAgentBuilder), so a hanging InfluxDB must not keep it
  # long. The reading at boot keeps the default timeouts of Influx, for a
  # remote InfluxDB that is slow to connect.
  INFLUXDB_TIMEOUT = 2
  private_constant :INFLUXDB_TIMEOUT

  def self.fetch_influxdb(timeout: INFLUXDB_TIMEOUT)
    Gem::Version.new(Influx.version(timeout:).delete_prefix('v'))
  rescue StandardError => e
    Rails.logger.error("Error determining InfluxDB version: #{e.message}")
    nil
  end

  # Each report reads it in the thread that asks the update server, so the
  # connection goes back to the pool afterwards
  def self.fetch_postgresql
    raw = ApplicationRecord.with_connection { it.select_value('SHOW server_version') }&.split&.first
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

  # The new versions replace the old ones in one step, so a reader never sees
  # a mix
  VERSIONS = Concurrent::AtomicReference.new({})
  private_constant :VERSIONS

  # Reads the versions again: at boot, before each report to the update server
  # (see UserAgentBuilder) and while the hint on outdated images shows (see
  # UpdateCheck#outdated_stack), because a database can be updated while the
  # app runs. A reading that fails keeps the version known before, so a short
  # outage neither drops the version from the report nor changes a query
  # (see .at_least?).
  def self.reload!(influxdb_timeout: INFLUXDB_TIMEOUT)
    known = VERSIONS.get
    VERSIONS.set(
      {
        influxdb: fetch_influxdb(timeout: influxdb_timeout) || known[:influxdb],
        postgresql: fetch_postgresql || known[:postgresql],
        redis: fetch_redis || known[:redis],
      }.freeze,
    )
  end

  # Once at boot, not on every reading
  def self.warn_if_old_influxdb
    return if influxdb.nil? || influxdb >= RECOMMENDED_INFLUXDB_VERSION

    Rails.logger.warn(
      "InfluxDB version #{influxdb} detected. " \
        "Consider upgrading to #{RECOMMENDED_INFLUXDB_VERSION} for best compatibility and performance.",
    )
  end

  def self.influxdb = VERSIONS.get[:influxdb]
  def self.postgresql = VERSIONS.get[:postgresql]
  def self.redis = VERSIONS.get[:redis]

  # At module load
  reload!(influxdb_timeout: nil)
  warn_if_old_influxdb

  # Valkey is no Gem::Version (see .fetch_redis) and counts as unknown here
  def self.at_least?(service, version_string)
    current = public_send(service)
    return false unless current.is_a?(Gem::Version)

    current >= Gem::Version.new(version_string)
  end
end
