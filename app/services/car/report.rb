# The numbers of the selected cars in a timeframe of a day or longer: the
# charging of the period, its driving and the distance. The car page and its
# charts read the same report, the page for the whole timeframe and a chart
# for each column.
#
# The charged energy and the charging cost are the sums of the charging
# sessions of the selected cars. A session that is not assigned counts for
# no car, so the selection "all" is not the sum of the wallbox. A guest
# session counts with `guest: true`: "all" adds the guest to the cars, and
# the selection of the guest has no cars, so it has no driving.
#
# The driving cost and the two rates come from the window around each day
# (see Car::Driving), so they read the days around the timeframe too. These
# days need a summary (see .pending_days).
class Car::Report # rubocop:disable Metrics/ClassLength
  # A source of the charged energy with its energy (kWh) and its cost
  Source =
    Data.define(:key, :kwh, :cost) do
      # Whether the source has energy or a cost. The grid can have a cost
      # without energy: the bonus of the supplier in a period of PV energy alone
      # (see Bonus::SessionDiscount).
      def counts? = kwh.positive? || cost.round(2).nonzero?
    end
  public_constant :Source

  # The days that a report of the timeframe reads and that have no fresh
  # summary yet. The running day is stale after the tolerance of the shown
  # timeframe, not of the days it reads, so a day keeps it fresh. A bonus of a
  # car needs its whole period (see Bonus.days_to_build).
  def self.pending_days(timeframe)
    Summary.missing_or_stale_days_for(timeframe, dates: reach(timeframe), bonuses: Bonus.for_car)
  end

  # The days that a report of the timeframe reads
  def self.reach(timeframe) = Car::Driving.reach(timeframe.effective_dates, min_date: timeframe.min_date, max_date: timeframe.max_date)

  # The sources of the Sums of the wallbox and the offsite sessions, from the
  # bottom of a column up: the `parts` of the wallbox (see
  # ChargingSession::Sums#wallbox_parts) and the offsite sessions
  def self.sources_of(wallbox, offsite, parts:)
    values = {
      pv: [wallbox.kwh_pv, wallbox.cost_pv],
      grid: [wallbox.kwh_grid, wallbox.cost_grid],
      wallbox: [wallbox.kwh_unsplit, wallbox.cost_unsplit],
    }
    [*parts.map { Source.new(it, *values[it]) }, Source.new(:offsite, offsite.kwh, offsite.cost)]
  end

  def initialize(timeframe, cars, guest: false)
    @timeframe = timeframe
    @cars = cars
    @guest = guest
    @dates = timeframe.effective_dates
    @ledger = Car::Ledger.new(cars, self.class.reach(timeframe), guest:)
  end

  attr_reader :timeframe, :cars, :dates

  # Whether the guest sessions count
  def guest? = @guest

  # Whether the report is the guest alone, without a car
  def guest_only? = guest? && cars.empty?

  # The one car of the report, or nil for several. "all" of a single car is
  # that car, too.
  def car
    cars.sole if cars.one?
  end

  # The Sums of the sessions of the cars and, with `guest`, of the guest, of
  # a kind (:wallbox, :offsite) or of each kind
  def sessions(kind = nil, dates: self.dates, guest: guest?)
    memo(:sessions, kind, dates, guest) { ledger.sessions(dates, kind:, guest:) }
  end

  # Whether the cars, and with `guest` the guest, charged in the timeframe,
  # and whether a car drove. They read no sums, so the page can ask them
  # before the report loads.
  def charged? = memo(:charged) { sessions_scope.on_dates(dates).exists? }
  def driven? = memo(:driven) { SummaryValue.where(field: odometer_fields, aggregation: 'sum', date: dates).where('value > 0').exists? }

  # The guest sessions belong to no car, so they are the same for each
  # selection, and their cost is a loss for the owner. "all" names them.
  def guest_sessions
    memo(:guest_sessions) { ledger.guest_sessions(dates) }
  end

  # The wallbox sessions without a car. The selection "all" names them,
  # because a number that is too small without a reason is the one error the
  # page must not make.
  def unassigned_sessions
    memo(:unassigned_sessions) { ledger.unassigned_sessions(dates) }
  end

  # The number of the proposals of the cars (see ChargingSession::Proposal).
  # A proposal does not count, so the page only points to it. The page does
  # not wait for the step of the proposals, so the number can be behind.
  def proposal_count
    memo(:proposal_count) { ChargingSession.proposals.where(car_id: cars.map(&:id)).on_dates(dates).count }
  end

  # The sources of the charging of the dates (see .sources_of). The parts of
  # the wallbox come from the timeframe, so each column of a chart has the
  # same sources. The car pages need a sponsorship, like the power splitter,
  # so the split needs no check of its own.
  def sources(dates: self.dates)
    memo(:sources, dates) { self.class.sources_of(sessions(:wallbox, dates:), sessions(:offsite, dates:), parts: sessions(:wallbox).wallbox_parts) }
  end

  # { source => bonus } of the supplier that the cost of the sources is already
  # lower by (see Car::Ledger#bonus)
  def bonus
    memo(:bonus) { ledger.bonus(dates) }
  end

  # Whether a selected car has an odometer. Without one, the period has no
  # distance and no driving cost, but the charging still counts. A car with
  # an odometer and without a value in the period drives nothing (see
  # #distance).
  def driving?
    cars.any? { it.sensor?(:car_odometer) }
  end

  # The distance (km) of the cars, nil without a value
  def distance(dates = self.dates)
    memo(:distance, dates) { ledger.distance(dates) }
  end

  # The distance (km) of each selected car, nil for a car without a value
  def distances
    memo(:distances) { cars.index_with { ledger.distance(dates, cars: [it]) } }
  end

  # The average distance of a day on which a selected car was in use. Only
  # meaningful for more than one day. The cheap checks come first, so a day
  # or a period without a distance counts no days.
  def km_per_day
    memo(:km_per_day) do
      next unless timeframe.days_passed > 1 && distance&.positive?

      days = days_in_use
      distance.fdiv(days) if days > 1
    end
  end

  # The average maximum range of one car. The cars of "all" have batteries of
  # their own, so their average says nothing.
  def max_range(dates = self.dates)
    ledger.max_range(car, dates) if car
  end

  # The driving of the cars on the given dates, day by day at the rates of the
  # window around each day. Several cars are the sum of each car, so a chart
  # with a part for each car does not drive each day twice.
  def driving(dates = self.dates, cars: self.cars)
    memo(:driving, dates, cars.map(&:id)) do
      next rates.totals(dates, cars:) unless cars.many?

      Car::Driving::Totals.sum(cars.map { driving(dates, cars: [it]) })
    end
  end

  # The cost of the distance, the sum of its days. It differs from the
  # charging cost, because the battery holds energy that the car charged on
  # other days. Without a rate there is no driving cost.
  def driving_cost(dates = self.dates)
    driving(dates).cost if distance(dates) && driving(dates).cost_rated?
  end

  # The energy of the distance in Wh, the sum of its days. It differs from
  # the charged energy like the driving cost from the charging cost.
  def driving_energy(dates = self.dates)
    driving(dates).energy_wh if distance(dates) && driving(dates).rated?
  end

  # The comparison of the cars with their combustion cars (see
  # Car::Comparison), nil unless each car has one. A comparison of only some
  # of the cars would leave out the distance of the others.
  def comparison
    memo(:comparison) do
      next if cars.empty? || !cars.all?(&:combustion?)

      Car::Comparison.new(cars, dates, driving: rates, driving_without_pv: rates_without_pv)
    end
  end

  # Whether the car page shows the savings against a combustion car: a
  # timeframe of the comparison (see Car::Comparison.timeframe?) with a
  # drive, and fuel prices for each car.
  def savings?
    Car::Comparison.timeframe?(timeframe) && driven? && comparison.present? && comparison.possible?
  end

  # The value of a chart of the car page for its insights and its trend (see
  # Car::Trend), nil without one. The energy is in Wh, like a column of the
  # chart. Sessions without a price have no cost. `dates` is a part of the
  # timeframe, like a year of the whole time (see Car::YearsOverview).
  def value(sensor_name, dates: self.dates) # rubocop:disable Metrics/CyclomaticComplexity
    case sensor_name
    when :car_distance then distance(dates)
    when :car_charging then sessions(dates:).kwh * 1000
    when :car_charging_costs then sessions(dates:).then { it.cost if it.cost? }
    when :car_driving_energy then driving_energy(dates)
    when :car_driving_costs then driving_cost(dates)
    when :car_cost_rate then driving(dates).cost_per_100km
    when :car_consumption_rate then driving(dates).consumption_per_100km
    when :car_max_range then max_range(dates)
    end
  end

  # The dates of the report in a range for each year or each month, keyed
  # by the year or by the first day of the month. With `from`, they start
  # in the year or in the month of that day.
  def date_ranges(by:, from: nil)
    start = by == :year ? from&.beginning_of_year : from&.beginning_of_month
    days = start ? dates.select { it >= start } : dates
    days.group_by { by == :year ? it.year : it.beginning_of_month }.transform_values { it.first..it.last }
  end

  # [date, value] of the day with the highest distance, charged energy (Wh),
  # energy used (Wh) or driving cost, nil without one
  def maximum(sensor_name)
    case sensor_name
    when :car_distance then max_distance_day
    when :car_charging then max_charging_day
    when :car_driving_energy then max_driving_day { it.energy_wh if it.rated? }
    when :car_driving_costs then max_driving_day { it.cost if it.cost_rated? }
    end
  end

  private

  attr_reader :ledger

  # The components of a page read the same numbers more than once, and each
  # number is a pass over the days, so it is computed once per key. A nil
  # is kept, too.
  def memo(*key)
    @memo ||= {}
    return @memo[key] if @memo.key?(key)

    @memo[key] = yield
  end

  # The daily distance is the sum of the cars on each day, so the database
  # finds the day
  def max_distance_day
    SummaryValue
      .where(field: odometer_fields, aggregation: 'sum', date: dates)
      .group(:date)
      .order(Arel.sql('SUM(value) DESC'))
      .pick(:date, Arel.sql('SUM(value)'))
  end

  # The energy of the sessions of the cars and, with `guest`, of the guest
  def max_charging_day
    date, kwh = sessions_scope.on_dates(dates).max_daily_kwh
    [date, kwh.to_f * 1000] if kwh
  end

  def sessions_scope = ChargingSession.of_cars(cars, guest: guest?).effective

  # The driving of a day comes from the rates of its window (see
  # Car::Driving), so it exists in Ruby only. The block gives the value of
  # the totals of a day, nil without a rate.
  def max_driving_day
    days = dates.filter_map { |date| (value = yield rates.totals(date..date, cars:)) && [date, value] }
    days.max_by(&:last)
  end

  def rates = @rates ||= Car::Driving.new(ledger, min_date: timeframe.min_date, max_date: timeframe.max_date)
  def rates_without_pv = @rates_without_pv ||= Car::Driving.new(ledger.without_pv, min_date: timeframe.min_date, max_date: timeframe.max_date)

  # The daily summary of the odometer of each car holds its distance
  def odometer_fields = cars.map { it.sensor_name(:car_odometer).to_s }

  # The passed days of the period on which a selected car was in use. A car
  # outside its period of use drives nothing, so its days do not count. A
  # car counts from the first value of its odometer, so a later odometer
  # does not spread its distance over the days before it.
  def days_in_use
    passed = timeframe.days_passed
    return 0 if passed.zero?

    first = timeframe.effective_beginning_date
    (first..(first + passed - 1)).count { |date| cars.any? { in_use_with_odometer?(it, date) } }
  end

  def in_use_with_odometer?(car, date)
    since = odometer_since[car.id]
    car.active_on?(date) && since.present? && date >= since
  end

  # { car id => the date of the first value of its odometer }
  def odometer_since
    @odometer_since ||=
      SummaryValue
        .where(field: odometer_fields, aggregation: 'sum')
        .group(:field)
        .minimum(:date)
        .transform_keys { Sensor::Cars.number_of(it) }
  end
end
