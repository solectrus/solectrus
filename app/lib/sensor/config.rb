class Sensor::Config # rubocop:disable Metrics/ClassLength
  include Singleton
  include Sensor::ConfigLogger

  ConfigEntry =
    Data.define(:measurement, :field, :options) do
      def initialize(measurement:, field:, options: {})
        super
      end

      def self.from_env(value)
        measurement, field = value.split(':')

        new(measurement:, field:) if measurement && field
      end
    end
  private_constant :ConfigEntry

  # How many seconds the lists trust the last answer of #granted?
  # (see #permitted_memo)
  PERMISSION_RECHECK = 1
  private_constant :PERMISSION_RECHECK

  # Class method delegation to singleton instance
  class << self
    extend Forwardable

    def_delegators :instance,
                   :setup,
                   :measurement,
                   :field,
                   :mapping,
                   :configured?,
                   :exists?,
                   :withheld?,
                   :granted?,
                   :sensors,
                   :sensors_for_build,
                   :house_power_excluded_sensors,
                   :house_power_excluded_custom_sensors,
                   :house_power_included_custom_sensors,
                   :nameable_sensors,
                   :inverter_sensors,
                   :custom_inverter_sensors,
                   :custom_power_sensors,
                   :chart_sensors,
                   :chart_sensor_by_name,
                   :top10_sensors,
                   :multi_inverter?,
                   :total_consumption_relevant?,
                   :clear_cache!
  end

  def setup(env, validate_summaries: false)
    # Reset all instance variables to avoid caching conflicts
    instance_variables.each { |var| remove_instance_variable(var) }

    @configurations = {}
    @sensor_logs = []
    @sensor_warnings = []
    @house_power_exclusions = nil

    log_section_header('SENSOR INITIALIZATION', blank_after: false)

    # Adapt legacy SENEC-era environment variables to new format
    @env = Sensor::LegacyConfigAdapter.new(env).adapt

    parse_configurations
    auto_configure_power_splitter_sensors
    auto_configure_public_grid_price
    @car_warnings = Sensor::Cars.config_warnings(@env)

    log_configurations

    # Validate summaries if requested (only needed during application startup)
    if validate_summaries &&
         ActiveRecord::Base.connection.table_exists?(:summaries)
      Sensor::SummaryInvalidator.ensure_valid!
    end

    log_section_footer
  end

  attr_reader :env, :configurations

  def ensure_configurations!
    return :ok if configurations.present?

    # Auto-setup if not already done (e.g., in test environment)
    setup(ENV) if configurations.nil?

    if configurations.blank?
      raise StandardError,
            'Sensor configurations not present, did you forget to call Sensor::Config.setup?'
    end

    :ok
  end

  def measurement(sensor_name)
    configurations[sensor_name]&.measurement
  end

  def field(sensor_name)
    configurations[sensor_name]&.field
  end

  def configured?(sensor_name)
    ensure_configurations!

    configurations.key?(sensor_name)
  end

  def mapping(sensor_name)
    return unless configured?(sensor_name)

    "#{measurement(sensor_name)}:#{field(sensor_name)}"
  end

  def find_by(measurement:, field:)
    configurations
      .find do |_name, config|
        config.measurement == measurement && config.field == field
      end
      &.first
  end

  # Check if a sensor is configured, permitted, and has all dependencies available
  def exists?(sensor_name, check_policy: true)
    sensor = Sensor::Registry[sensor_name]
    return false if check_policy && !sensor.permitted?

    if sensor.calculated? || sensor.sql_calculated?
      sensor.static_dependencies.all? { |dep| exists?(dep, check_policy:) }
    else
      ensure_configurations!
      configurations.key?(sensor_name)
    end
  end

  # Whether the permission alone holds back a sensor the installation has,
  # through the sensor itself or through a sensor it depends on. A URL can name
  # any sensor of the registry, and this is the answer it gets no data for.
  def withheld?(sensor_name)
    exists?(sensor_name, check_policy: false) && !exists?(sensor_name)
  end

  # Whether the update server opened the sponsor features for the sensors.
  # The sensors read its answer on their own and do not ask
  # ApplicationPolicy, like every layer that holds a sponsor feature back.
  def granted?
    UpdateCheck::Grant.active?
  end

  def house_power_excluded_sensors
    ensure_configurations!
    house_power_config = configurations[:house_power]
    return [] unless house_power_config

    house_power_config.options[:exclude] || []
  end

  def house_power_excluded_custom_sensors
    @house_power_excluded_custom_sensors ||=
      house_power_excluded_sensors.grep(Sensor::Definitions::CustomPower)
  end

  def house_power_included_custom_sensors
    permitted_memo(:house_power_included_custom_sensors) do
      filter_sensors do |sensor|
        sensor.is_a?(Sensor::Definitions::CustomPower) &&
          house_power_excluded_sensors.exclude?(sensor)
      end
    end
  end

  # total_consumption (house + heat pump + wallbox) only adds value when there
  # is a heat pump or wallbox to add. Without either, the sum equals house_power
  # and would just be a redundant figure, so callers can hide it.
  def total_consumption_relevant?
    exists?(:heatpump_power) || exists?(:wallbox_power)
  end

  def sensors
    permitted_memo(:sensors) { Sensor::Registry.all.select { |sensor| exists?(sensor.name) } }
  end

  # The sensors for the daily summaries, also without the permission. A
  # sponsorship opens pages, so the summaries hold the values before it.
  def sensors_for_build
    @sensors_for_build ||= Sensor::Registry.all.select { |sensor| exists?(sensor.name, check_policy: false) }
  end

  def nameable_sensors
    permitted_memo(:nameable_sensors) { sensors.select(&:nameable?) }
  end

  ### Inverter

  def inverter_sensors
    permitted_memo(:inverter_sensors) do
      sensors.grep(Sensor::Definitions::InverterPower) + custom_inverter_sensors
    end
  end

  def custom_inverter_sensors
    permitted_memo(:custom_inverter_sensors) do
      sensors.grep(Sensor::Definitions::CustomInverterPower)
    end
  end

  def multi_inverter?
    ApplicationPolicy.multi_inverter? && custom_inverter_sensors.any?
  end

  ###

  def custom_power_sensors
    permitted_memo(:custom_power_sensors) { sensors.grep(Sensor::Definitions::CustomPower) }
  end

  def top10_sensors
    sensors.select(&:top10_enabled?)
  end

  # Unlike top10_enabled?, chart_enabled? is static metadata, so the result
  # only changes when `sensors` does.
  def chart_sensors
    permitted_memo(:chart_sensors) { sensors.select(&:chart_enabled?) }
  end

  # The chart sensor a menu or a URL addresses by this name. Usually the
  # sensor of that name, but a combined chart is offered as its halves (see
  # `chart entries:`), and a half then addresses the chart that offers it.
  #
  # This is not the sensor that draws the chart - a half draws its own, see
  # ChartLoader::Component. It is the sensor a menu entry belongs to.
  def chart_sensor_by_name
    permitted_memo(:chart_sensor_by_name) { chart_sensors.index_by(&:name).merge(combined_chart_halves) }
  end

  # A list derived from the configuration alone, kept until the next setup.
  # Like #sensors_for_build, it does not ask for the permission.
  def memo(key)
    # A local, like #permitted_memo: #clear_cache! can drop @memo meanwhile
    store = (@memo ||= {})
    store.fetch(key) { store[key] = yield }
  end

  def clear_cache!
    %i[
      @memo
      @permitted_memo
      @sensors_for_build
      @house_power_excluded_custom_sensors
    ].each do |var|
      remove_instance_variable(var) if instance_variable_defined?(var)
    end
  end

  private

  # The lists that leave out what the permission forbids (see #exists?). They
  # are built once per process, and they hold only as long as the permission
  # does. The permission changes with a new answer of the update server, which
  # a second Puma worker does not see arrive, or when a grant reaches its end,
  # which no answer announces. So the lists are kept for the current state of
  # #granted? and built again when it changes.
  #
  # The list goes into the hash it was asked for. A hash that a change of the
  # state replaced meanwhile thus gets no list of the former state.
  def permitted_memo(key)
    memo = current_permitted_memo
    memo.fetch(key) { memo[key] = yield }
  end

  # Asking #granted? costs far more than reading a list, and the lists are
  # read in loops. So the state is asked at most once per PERMISSION_RECHECK,
  # and again after a clock that went back.
  def current_permitted_memo
    now = Time.now # rubocop:disable Rails/TimeZone -- a difference only, Time.current costs more
    return @permitted_memo if @permitted_memo && (now - @permitted_checked_at).between?(0, PERMISSION_RECHECK)

    active = granted?
    @permitted_memo = {} unless @permitted_memo && @permitted_active == active
    @permitted_active = active
    @permitted_checked_at = now
    @permitted_memo
  end

  # The claim of a combined chart on its halves. It wins over the entry a half
  # makes for itself, because the menu offers the half for the combined chart.
  def combined_chart_halves
    chart_sensors.each_with_object({}) do |sensor, index|
      sensor.chart_partner_names.each { index[it] = sensor }
    end
  end

  def parse_configurations
    Sensor::Registry.all.each do |sensor| # rubocop:disable Rails/FindEach
      # Its source is fixed (see auto_configure_public_grid_price)
      next if sensor.name == :public_grid_price

      env_var = "INFLUX_SENSOR_#{sensor.name.upcase}"
      value = @env[env_var]
      next if value.blank?

      config = ConfigEntry.from_env(value)
      next unless config

      configurations[sensor.name] = config
      log_sensor(sensor.name, value)
    end

    parse_exclude_from_house_power
  end

  def auto_configure_power_splitter_sensors
    Sensor::Registry
      .by_category(:power_splitter)
      .each do |sensor|
        # Only configure if the corresponding base sensor (without "_grid") is configured
        base_sensor_name = sensor.name.to_s.sub('_grid', '').to_sym
        next unless configured?(base_sensor_name)

        # Configure to read from "power_splitter" measurement
        # Permission check will be done later via exists?() method
        configurations[sensor.name] = ConfigEntry.new(
          measurement: 'power_splitter',
          field: sensor.name.to_s,
        )
      end
  end

  # The collector of public data runs in every installation, like the power
  # splitter. So its price has a fixed source and no variable. Energy-Charts
  # quotes it in euros alone, so another currency has no exchange price.
  def auto_configure_public_grid_price
    return unless Rails.application.config.x.currency == 'EUR'

    configurations[:public_grid_price] = ConfigEntry.new(
      measurement: Sensor::Definitions::PublicGridPrice::MEASUREMENT,
      field: Sensor::Definitions::PublicGridPrice::FIELD,
    )
  end

  def parse_exclude_from_house_power
    return unless configurations[:house_power]

    exclude_value = env['INFLUX_EXCLUDE_FROM_HOUSE_POWER']
    if exclude_value.blank?
      @house_power_exclusions = :unchanged
      return
    end

    excluded_sensors =
      exclude_value
        .split(',')
        .map do |name|
          sensor_name = name.strip.downcase.to_sym
          Sensor::Registry[sensor_name] # This will raise ArgumentError if sensor doesn't exist
        end

    configurations[:house_power].options[:exclude] = excluded_sensors
    @house_power_exclusions = excluded_sensors
  end

  def filter_sensors(&)
    configured_sensors.filter { |sensor| yield(sensor) && sensor.permitted? }
  end

  def configured_sensors
    Sensor::Registry.all.filter { |sensor| exists?(sensor.name) }
  end

  # High-level logging methods (use low-level helpers from ConfigLogger)

  def log_sensor(sensor_name, value)
    @sensor_logs << "- Sensor #{sensor_name.to_s.upcase.ljust(32)} → #{value}"
    check_for_duplicates(sensor_name)
  end

  def log_house_power_status
    return unless @house_power_exclusions

    log_blank
    log_line(
      if @house_power_exclusions == :unchanged
        'HOUSE_POWER is used without modification'
      else
        sensor_names =
          @house_power_exclusions.map { |s| s.name.upcase }.join(', ')
        "HOUSE_POWER will be reduced by #{sensor_names}"
      end,
    )
    log_blank
  end

  def log_configurations
    log_section_header("#{@sensor_logs.size} CONFIGURED SENSORS", char: '·')
    @sensor_logs.each { |log| log_line(log) }
    log_house_power_status

    log_warnings('⚠️  DUPLICATE CONFIGURATIONS', @sensor_warnings)
    log_warnings('⚠️  CARS', @car_warnings)
  end

  def check_for_duplicates(sensor_name)
    sensor_measurement = measurement(sensor_name)
    sensor_field = field(sensor_name)

    duplicate =
      configurations.find do |other_name, other_config|
        other_name != sensor_name &&
          other_config.measurement == sensor_measurement &&
          other_config.field == sensor_field
      end

    return unless duplicate

    @sensor_warnings << "#{sensor_name.upcase} and #{duplicate.first.upcase} both use #{sensor_measurement}:#{sensor_field}"
  end
end
