# The car days of a date range, read at once: for each car and day the
# distance, the maximum range and the state of charge at its end from the
# daily summaries, and the sums of its charging sessions. The wallbox
# sessions without a car, the guest sessions and the sessions that are not
# assigned, are days without a car.
# With `guest: true` the sessions also hold the guest sessions: "all" adds
# them to the cars, and the selection of the guest has no cars.
#
# Each number of the car page and of its charts is a sum over these days (see
# Car::Report), so a column of a chart and the tile of the same period agree.
# Two queries read all days, one for the summaries and one for the sessions.
class Car::Ledger
  # The sessions of a car, or of no car, of one guest mark and kind on a day
  Row = Data.define(:date, :car_id, :guest, :kind, :sums)
  private_constant :Row

  def initialize(cars, dates, guest: false)
    @cars = cars
    @dates = dates
    @guest = guest
  end

  attr_reader :cars, :dates

  # The Sums of the sessions of the cars and, with `guest`, of the guest on
  # the given dates, of one kind or of each kind
  def sessions(dates, kind: nil, guest: @guest)
    ids = cars.map(&:id)
    kind = kind&.to_s
    sum_rows(dates) { (ids.include?(it.car_id) || (guest && guest_row?(it))) && (kind.nil? || it.kind == kind) }
  end

  # The Sums of the guest sessions on the given dates
  def guest_sessions(dates)
    sum_rows(dates) { guest_row?(it) }
  end

  # The Sums of the wallbox sessions on the given dates that are not assigned
  def unassigned_sessions(dates)
    sum_rows(dates) { it.car_id.nil? && !it.guest }
  end

  # The distance (km) of the cars on the given dates, nil without a value
  def distance(dates, cars: self.cars)
    values = cars.flat_map { |car| values_on(dates, car, :distance) }
    values.sum if values.any?
  end

  # The average of the daily maximum range of a car, nil without a value
  def max_range(car, dates)
    values = values_on(dates, car, :max_range)
    values.sum / values.size if values.any?
  end

  # The distance (km) of a car on a day, 0 without a value
  def daily_distance(car, date)
    summaries.dig([car.id, :distance], date) || 0.0
  end

  # The first date with a distance of a car, nil without one. The odometer
  # gives each day from its first reading a distance, 0 too, so a day before
  # it has no distance, not one of 0.
  def distance_since(car)
    sorted_summaries[[car.id, :distance]].first&.first
  end

  # The state of charge (%) of a car at the end of a day, nil without a value
  def daily_soc(car, date)
    summaries.dig([car.id, :soc], date)
  end

  # The Sums of a day without a session. A day asks for it often, so it is
  # one object.
  NO_SESSIONS = ChargingSession::Sums.empty
  private_constant :NO_SESSIONS

  # The Sums of the sessions of a car on a day
  def daily_sessions(car, date)
    by_car_and_date.fetch([car.id, date], NO_SESSIONS)
  end

  # The Sums of the sessions of a car of one kind on a day
  def daily_kind_sessions(car, date, kind)
    by_car_date_and_kind.fetch([car.id, date, kind], NO_SESSIONS)
  end

  # { source => [kWh, cost] } of the sessions of a car on a day, by the
  # sources of Car::EnergySources. They add up to the energy and the cost of
  # #daily_sessions.
  def daily_sources(car, date)
    wallbox = daily_kind_sessions(car, date, 'wallbox')
    offsite = daily_kind_sessions(car, date, 'offsite')
    {
      pv: [wallbox.kwh - wallbox.kwh_grid, wallbox.cost - wallbox.cost_grid],
      grid: [wallbox.kwh_grid, wallbox.cost_grid],
      offsite: [offsite.kwh, offsite.cost],
    }
  end

  # { source => bonus } of the supplier (see Bonus) that the cost of the
  # wallbox sessions on the given dates is already lower by: of the grid, and
  # of the wallbox for the sessions without a grid share. A session without a
  # price has no cost that could hold it.
  def bonus(dates)
    rows = Bonus.in_use? ? rows_on(dates) : []
    rows.each_with_object({ grid: 0.0, wallbox: 0.0 }) do |row, result|
      sums = row.sums
      next unless row.car_id && row.kind == 'wallbox' && sums.costed?

      result[:grid] += discount.call(row.car_id, row.date, sums.kwh - sums.kwh_unsplit, sums.kwh_grid)
      result[:wallbox] += discount.call(row.car_id, row.date, sums.kwh_unsplit, sums.kwh_unsplit)
    end
  end

  # The bonus of the wallbox sessions of a car on a day, which their cost is
  # lower by. The energy of a session without a grid share counts as grid
  # energy, as in Bonus::SessionDiscount. Each day of the driving asks, so
  # without a bonus it groups no sessions.
  def daily_bonus(car, date)
    return 0.0 unless Bonus.in_use?

    wallbox = daily_kind_sessions(car, date, 'wallbox')
    return 0.0 if wallbox.none?

    discount.call(car.id, date, wallbox.kwh, wallbox.kwh_grid + wallbox.kwh_unsplit)
  end

  # The charged energy (kWh) of a percentage point of a car, nil without
  # enough sessions (see ChargingSession.kwh_per_percent). It comes from all
  # sessions up to `max_date` and not from the dates of the ledger, so it is
  # the same for each timeframe.
  def kwh_per_percent(car, max_date:)
    (@kwh_per_percent ||= {})[max_date] ||= ChargingSession.kwh_per_percent(cars, max_date:)
    @kwh_per_percent[max_date][car.id]
  end

  # The same ledger as if the grid gave all the energy of the wallbox (see
  # Car::Ledger::WithoutPv)
  def without_pv = @without_pv ||= Car::Ledger::WithoutPv.new(self)

  private

  def discount = @discount ||= Bonus::SessionDiscount.new(dates)

  def guest_row?(row) = row.car_id.nil? && row.guest

  # The sum of the rows on the given dates for which the block is true
  def sum_rows(dates)
    ChargingSession::Sums.sum(rows_on(dates).filter_map { it.sums if yield(it) })
  end

  # The rows on the given dates. The rows are sorted by date, so a binary
  # search finds the first and the last of them.
  def rows_on(dates)
    first = rows.bsearch_index { it.date >= dates.begin } || rows.size
    last = rows.bsearch_index { it.date > dates.end } || rows.size
    rows[first...last]
  end

  # The rows of all days, sorted by date. A session belongs to the local date
  # of its start (see ChargingSession#date).
  def rows
    @rows ||=
      ChargingSession
        .where(car: cars)
        .or(ChargingSession.wallbox.where(car_id: nil))
        .effective
        .on_dates(dates)
        .daily_sums
        .map { |(car_id, guest, date, kind), sums| Row.new(date:, car_id:, guest:, kind:, sums:) }
        .sort_by(&:date)
  end

  def by_car_and_date
    @by_car_and_date ||=
      rows.select(&:car_id).group_by { [it.car_id, it.date] }.transform_values { ChargingSession::Sums.sum(it.map(&:sums)) }
  end

  def by_car_date_and_kind
    @by_car_date_and_kind ||=
      rows.select(&:car_id).group_by { [it.car_id, it.date, it.kind] }.transform_values { ChargingSession::Sums.sum(it.map(&:sums)) }
  end

  # The daily values of a car on the given dates. A binary search finds the
  # first and the last of them, like #rows_on, so a value of each of many
  # periods costs no pass over all days.
  def values_on(dates, car, key)
    series = sorted_summaries[[car.id, key]]
    first = series.bsearch_index { it.first >= dates.begin } || series.size
    last = series.bsearch_index { it.first > dates.end } || series.size
    series[first...last].map(&:last)
  end

  # { [car id, key] => [[date, value], ...] }, sorted by date
  def sorted_summaries
    @sorted_summaries ||= Hash.new { |hash, key| hash[key] = summaries.fetch(key, {}).sort_by(&:first) }
  end

  SUMMARY_FIELDS = { car_odometer: %i[distance sum], car_max_range: %i[max_range avg], car_battery_soc: %i[soc last] }.freeze
  private_constant :SUMMARY_FIELDS

  # { [car id, :distance, :max_range or :soc] => { date => value } }
  def summaries
    @summaries ||=
      SummaryValue
        .where(date: dates, field: summary_fields.keys.map(&:first), aggregation: summary_fields.keys.map(&:last).uniq)
        .pluck(:field, :aggregation, :date, :value)
        .each_with_object(Hash.new { |hash, key| hash[key] = {} }) do |(field, aggregation, date, value), result|
          key = summary_fields[[field, aggregation]]
          result[key][date] = value if key
        end
  end

  # { [field, aggregation] => [car id, key] }
  def summary_fields
    @summary_fields ||=
      cars.each_with_object({}) do |car, result|
        SUMMARY_FIELDS.each { |role, (key, aggregation)| result[[car.sensor_name(role).to_s, aggregation.to_s]] = [car.id, key] }
      end
  end
end
