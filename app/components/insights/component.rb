class Insights::Component < ViewComponent::Base # rubocop:disable Metrics/ClassLength
  def initialize(sensor:, timeframe:, controller_namespace:)
    super()
    @insights = Insights.new(sensor:, timeframe:)
    @sensor = sensor
    @timeframe = timeframe
    @controller_namespace = controller_namespace
  end

  attr_reader :sensor, :timeframe, :insights, :controller_namespace

  delegate :data, to: :insights

  # Everyone sees what the tooltip of a balance segment shows: the total and
  # the values beside it. The figures beyond it need this permission.
  def permitted?
    ApplicationPolicy.trends?
  end

  # The weighted value of the sensor, like the outdoor temperature while
  # heating (see Trend.weighted_value)
  def weighted_value = Trend.weighted_value(sensor, timeframe)

  # The values of the tooltip, for a sensor and a period that a page shows the
  # user. Without the permission, a sensor that needs a permission of its own,
  # a sensor that only a page with a permission shows, or a relative period
  # (SponsoredFrame) has none.
  def tooltip_values?
    return @tooltip_values if defined?(@tooltip_values)

    @tooltip_values =
      permitted? ||
        (
          permitted_timeframe? && sensor.permitted? &&
            Sensor::HomePage.shown?(sensor.name)
        )
  end

  # A year or a month that still runs, so its values still grow
  def running_period?
    (timeframe.year? || timeframe.month?) && timeframe.current?
  end

  # The total of the period, which the first row of the sheet shows, or
  # the average of an average. An average without data has none.
  def total_value
    if average?
      value = insights.raw_value(sensor.name)
      return value && Sensor::Value::Component.new(value, sensor.name, context: :total)
    end

    case sensor.name
    when :inverter_power
      Sensor::Value::Component.new(data, sensor.name, context: :total, precision: 3)
    when :house_power, :wallbox_power, :heatpump_power
      Sensor::Value::Component.new(data, sensor.name, context: :total, scaling: :kilo)
    else
      return unless sensor.allowed_aggregations.first == :sum

      Sensor::Value::Component.new(insights.value, sensor.name, context: :total, scaling: :kilo)
    end
  end

  # The price of the grid import, as its tooltip shows it
  def grid_import_rate
    GridImport::Rate::Component.value_for(data:, timeframe:) if sensor.name == :grid_import_power
  end

  # The grid costs split into base fee, energy costs and bonus, as the tooltip
  # of the grid import shows them. It ends in the sum, so it stands in for the
  # row of the grid costs.
  def grid_costs_breakdown
    return unless sensor.name == :grid_import_power

    breakdown = GridCosts::Breakdown::Component.new(data:)
    breakdown if breakdown.breakdown?
  end

  # The energy of each price tier, with the digits of the total in the first row
  def grid_import_tiers
    return if sensor.name != :grid_import_power || timeframe.now?
    return unless insights.raw_value(sensor.name)

    GridImport::Tiers::Component.new(timeframe:, format: total_format)
  end

  # The strings show their values with the decimals of the largest one, so a
  # small value reads "2 kWh" below "5.831 kWh", not "1,7 kWh"
  def inverter_precision
    @inverter_precision ||= begin
      largest = insights.inverter_sensor_values.max_by { it[:value].to_f }

      Sensor::ValueFormatter.new(
        largest[:value],
        unit: Sensor::Registry[largest[:name]].unit,
        context: :total,
        scaling: :kilo,
      ).precision
    end
  end

  # The first row of the sheet: the total of the period
  def total_row
    return unless tooltip_values?
    return unless (total = total_value)

    Insights::Total::Component.new(total:, running: running_period?, average: average?)
  end

  # The share of PV and grid, and the costs it causes. A consumer shows the
  # share also without prices. The battery has a grid share but no costs of
  # its own: what it stores is billed to the consumers taking it back out.
  def splitted_costs
    return splitted_costs_with_prices if insights.custom_power_sensor?

    case sensor.name
    when :house_power, :wallbox_power, :heatpump_power
      splitted_costs_with_prices
    when :inverter_power
      splitted_costs_with_prices if insights.costs
    when :battery_power, :battery_charging_power
      splitted_costs_of_battery
    when :heatpump_costs
      splitted_costs_by_source
    end
  end

  # The energy by its source, below the share, as [[label, source, value,
  # part]]. With tiers of the tariff, the grid share has its tiers below it,
  # as parts (see Price::TierEnergy). The rows take the digits of the total in
  # the first row, so they add up to it as shown, and the tiers add up to the
  # grid share.
  def power_sources
    if (parts = tier_sources)
      pv, *tiers = rounded(parts)
      [pv, [I18n.t('splitter.grid_short'), :grid, tiers.sum { it[2] }, false], *tiers.map { [*it.first(3), true] }]
    elsif (parts = plain_sources)
      rounded(parts)
    end
  end

  # The format of the total in the first row
  def total_format
    @total_format ||= begin
      format = { unit: sensor.unit, context: :total, scaling: :kilo }
      format.merge(precision: Sensor::ValueFormatter.new(data.public_send(sensor.name), **format).precision)
    end
  end

  def days(count)
    "#{count} #{count == 1 ? t('.day') : t('.days')}"
  end

  def battery_soc_longest_streak_path
    from, to, = insights.battery_soc_longest_streak.values
    return unless from && to
    return if to <= from

    url_for(
      sensor_name: 'battery_soc',
      timeframe: "#{from}..#{to}",
      controller: "#{controller_namespace}/home",
    )
  end

  def day_path(day)
    url_for(
      sensor_name: sensor.name,
      timeframe: day,
      controller: "#{controller_namespace}/home",
    )
  end

  private

  def tier_sources
    Price::TierEnergy.of_consumer(timeframe, sensor.name).sources(data.public_send(sensor.name))&.map do |source, name, energy|
      [source == :pv ? I18n.t('splitter.pv_short') : name || I18n.t('splitter.without_tiers'), source, energy]
    end
  end

  def rounded(parts)
    parts.zip(RoundedSum.new(parts.map(&:last), **total_format).parts).map { |(label, source, _), value| [label, source, value, false] }
  end

  def plain_sources
    insights.power_by_source&.map { |source, value| [I18n.t("splitter.#{source}_short"), source, value] }
  end

  # A percentage or a temperature is averaged over the period, not summed
  def average?
    sensor.allowed_aggregations.first == :avg
  end

  def permitted_timeframe?
    !timeframe.relative? || ApplicationPolicy.relative_timeframe?
  end

  def splitted_costs_with_prices
    return SplittedCosts::Component.new(power_grid_ratio: insights.power_grid_ratio) if costs_on_own_card?

    SplittedCosts::Component.new(
      power_grid_ratio: insights.power_grid_ratio,
      costs: insights.costs,
      base_fee: insights.base_fee,
      **cost_parts,
    )
  end

  def cost_parts = { grid_costs: insights.costs_grid, pv_costs: insights.costs_pv, bonus: insights.bonus }

  # The heat pump page shows the costs on a card of their own, with insights
  # of their own. The energy there leaves them out, as its tooltip does.
  def costs_on_own_card?
    controller_namespace == 'heatpump' && sensor.name == :heatpump_power
  end

  def splitted_costs_of_battery
    return unless insights.power_grid_ratio

    SplittedCosts::Component.new(power_grid_ratio: insights.power_grid_ratio, note: insights.costs_note)
  end

  # A costs sensor is the costs itself: its parts, as the tooltip of the costs
  # card on the heat pump page shows them
  def splitted_costs_by_source
    return unless insights.costs_grid && insights.costs_pv

    SplittedCosts::Component.new(
      power_grid_ratio: nil,
      show_power_breakdown: false,
      **cost_parts,
    )
  end
end
