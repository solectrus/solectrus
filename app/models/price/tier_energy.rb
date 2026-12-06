# The grid energy of a timeframe by the tiers of a price, the electricity
# price or the grid fee, to compare with the registers of a bill (#4832): the
# grid import, or the grid share of a consumer. The summaries hold the energy
# of tier 2 and up of each day (see Sensor::SummaryTiers). Tier 1 is the rest
# of the daily sum. A timeframe of hours reads the same from InfluxDB.
#
# A timeframe can cover more than one price, with other tiers or labels. The
# tiers of the same name make one row, so the HT of two prices adds up, also
# with another case. The days of a price without tiers make a row of their
# own, without a name.
class Price::TierEnergy
  # Tier 2 and up come first, in their order, then tier 1 and last the days
  # without tiers, as in the form
  REST_RANK = PriceTiers::MAX_TIERS + 1
  UNTIERED_RANK = REST_RANK + 1
  private_constant :REST_RANK, :UNTIERED_RANK

  # The tiers of one price of each consumer, so its rows add up to its grid
  # share: the ones of the electricity price, or of the grid fee while the
  # electricity price has no tiers in the timeframe
  def self.of_consumer(timeframe, sensor_name)
    electricity = new(timeframe, sensor_name)
    electricity.rows ? electricity : new(timeframe, sensor_name, price_name: :grid_fee)
  end

  def initialize(timeframe, sensor_name = :grid_import_power, price_name: :electricity)
    @timeframe = timeframe
    @sensor_name = sensor_name
    @price_name = price_name.to_sym
  end

  attr_reader :price_name

  # [[name, Wh], ...], nil without a price with tiers in the timeframe
  def rows
    return @rows if defined?(@rows)

    @rows = (build_rows if Price.tier_count_in_use(price_name) > 1 && !timeframe.now? && fields)
  end

  # The energy of a consumer by its source: the PV share first, which is the
  # rest of `total`, then the grid share by tiers, as
  # [[:pv, nil, Wh], [:grid, name, Wh], ...]. Nil without tiers.
  def sources(total)
    return unless total && rows

    [[:pv, nil, [total - rows.sum(&:last), 0.0].max], *rows.map { |name, energy| [:grid, name, energy] }]
  end

  private

  attr_reader :timeframe, :sensor_name

  # { field => factor } of the stored energy. The grid share of the rest of
  # the house is the one of the house without the consumers inside it. Nil
  # for a sensor without tiers, or without the permission of its grid share.
  def fields
    return @fields if defined?(@fields)

    list =
      case sensor_name
      when :grid_import_power
        { grid_import_power: 1 }
      when :house_power_without_custom
        { house_power_grid: 1, **Sensor::Config.house_power_included_custom_sensors.to_h { [:"#{it.name}_grid", -1] } }
      else
        { "#{sensor_name}_grid": 1 }
      end
    tiered = Sensor::SummaryBuilder.tier_sensor_names
    main = list.keys.first
    @fields = (list.slice(*tiered) if tiered.include?(main) && Sensor::Registry[main].permitted?)
  end

  def build_rows
    sums = sums_by_price
    prices = Price.where(id: sums.keys.compact).index_by(&:id)
    return if prices.each_value.none?(&:tiered?)

    # The newest price comes first, so its spelling names a row
    newest_first = sums.sort_by { |id, _| prices[id]&.starts_at || Date.new }.reverse
    join(newest_first.flat_map { |id, values| entries_of(prices[id], values) })
  end

  # [[name, Wh], ...] in the order of the ranks, one row for each name in any
  # case, in the spelling of its first entry in `entries`, also where that
  # entry has a later rank
  def join(entries)
    spelling = {}
    entries.each { |_, name, _| spelling[name&.downcase] ||= name }

    entries
      .sort_by.with_index { |(rank), index| [rank, index] }
      .each_with_object({}) { |(_, name, energy), rows| (rows[name&.downcase] ||= [spelling[name&.downcase], 0.0])[1] += energy }
      .values
  end

  # [[rank, name, Wh], ...] of the days of one price. A difference of fields
  # never counts below zero.
  def entries_of(price, values)
    total = [values[:sum], 0.0].max
    return [[UNTIERED_RANK, nil, total]] unless price&.tiered?

    tiers = (2..price.tier_count).map { [it, price.tier_name(it), [values[Sensor::SummaryTiers::STORED_TIERS[[price_name, it]]], 0.0].max] }
    rest = [total - tiers.sum(&:last), 0.0].max
    [*tiers, [REST_RANK, price.tier_name(1), rest]]
  end

  # { price_id => { aggregation => Wh } }, the fields added up with their
  # factors. A day before the first price has no price, its id is nil.
  def sums_by_price
    timeframe.hours? ? influx_sums_by_price : summary_sums_by_price
  end

  # The same from InfluxDB for a timeframe of hours. Each part of the
  # timeframe between the starts of the prices reads its whole energy as
  # :sum and its tier 2 and up by their aggregations. The edges of the tiers
  # and of the prices are split exactly, so the parts add up to the total.
  def influx_sums_by_price
    stop = [timeframe.ending, Time.current].min
    ranges = influx_ranges(timeframe.beginning, stop)
    energy = Sensor::Query::Helpers::Influx::RangeIntegrals.new(fields.keys, ranges, within: timeframe.beginning..stop).call

    energy.each_with_object({}) do |((id, aggregation), values), result|
      (result[id] ||= Hash.new(0.0))[aggregation] = fields.sum { |field, factor| values[field] * factor }
    end
  end

  # { [price_id, aggregation] => [[from, to], ...] }
  def influx_ranges(from, to)
    schedule = Price::Schedule.new
    stored = aggregations.map(&:to_sym)

    price_parts(from, to).each_with_object({}) do |(id, start, finish), result|
      result[[id, :sum]] = [[start, finish]]
      schedule.tier_ranges(price_name, start, finish).except(1).each do |tier, list|
        aggregation = Sensor::SummaryTiers::STORED_TIERS[[price_name, tier]]
        result[[id, aggregation]] = list if stored.include?(aggregation)
      end
    end
  end

  # [[price_id, from, to], ...], the time range split at the start of each
  # price
  def price_parts(from, to)
    prices = Price.where(name: price_name).order(:starts_at).to_a
    starts = prices.map { it.starts_at.in_time_zone }.select { from < it && it < to }
    [from, *starts].zip([*starts, to]).map do |start, finish|
      [prices.rfind { it.starts_at.in_time_zone <= start }&.id, start, finish]
    end
  end

  def summary_sums_by_price
    sql = SummaryValue.sanitize_sql_array([<<~SQL.squish, price_name.to_s, fields.keys.map(&:to_s), aggregations, timeframe.effective_beginning_date, timeframe.effective_ending_date])
      WITH pb AS (
        SELECT id, starts_at, LEAD(starts_at, 1, 'infinity'::date) OVER (ORDER BY starts_at) AS next_start
        FROM prices
        WHERE name = ?
      )
      SELECT pb.id, sv.field, sv.aggregation, SUM(sv.value)
      FROM summary_values sv
      LEFT JOIN pb ON sv.date >= pb.starts_at AND sv.date < pb.next_start
      WHERE sv.field IN (?) AND sv.aggregation IN (?) AND sv.date BETWEEN ? AND ?
      GROUP BY pb.id, sv.field, sv.aggregation
    SQL

    SummaryValue.connection.select_all(sql).cast_values.each_with_object({}) do |(id, field, aggregation, sum), result|
      values = (result[id] ||= Hash.new(0.0))
      values[aggregation.to_sym] += sum.to_f * fields[field.to_sym]
    end
  end

  def aggregations = ['sum', *Sensor::SummaryTiers.in_use.filter_map { |(name, _), aggregation| aggregation.to_s if name == price_name }]
end
