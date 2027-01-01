# The driving of the cars: each day drives its distance at the rates of a
# window around it, the day plus MARGIN_DAYS on each side (docs/cars.md).
#
# The battery sits between charging and driving, so the car drives on energy
# that it charged on other days, and a day alone gives a wrong rate. In the
# past, the window sits in the center, so a winter day keeps winter data.
#
# The driving of a period is the sum of its days, so the driving cost and
# the driven energy add up: the days give the month, and the months give the
# year. A rate of a period is this sum divided by its distance. Several cars
# add up, each day of a car at the rates of its own window.
#
# The battery holds more at the end of a window than at its start, or less.
# The charged energy of the window is that much too high, or too low, so the
# change of the state of charge corrects it (see #driven_share).
#
# A window with less than MIN_DISTANCE or without charged energy gives no
# rate, because a single charge would decide it. The window then widens by
# MARGIN_DAYS on each side, up to MAX_MARGIN_DAYS, so a day between two
# charges far apart gets the rate of these charges. Without a rate in the
# widest window, the day has no driving cost, and its distance does not
# count for a rate. A window with a session without a cost gives no cost
# rate, because its cost is too small.
#
# A window reaches into the months around a day, so the days of a month do
# not hold the balance of the month. A past calendar month therefore scales
# its days to its balance: the charged energy less the energy that the
# battery holds more at the end of the month than at the end of the month
# before, and the cost less the value of this energy (see #month_factors).
# So a month and a year count the state of charge at their own ends, and
# the days still add up to them. Without the state of charge, the past
# months of a year scale together to their charged energy and their
# charging cost (see #year_factors).
#
# The bonus of the supplier (see Bonus::SessionDiscount) can lower the cost of
# a month to zero or less, and a factor of such a cost says nothing about
# missing data. So the rates and the factors hold the cost before the bonus.
# Each driven Wh then takes off the bonus that a charged Wh of its month got
# on average, but a month never more than its bonus (see #bonus_per_wh).
#
# On Car::Ledger#without_pv, the cost is the cost without the PV system. The
# comparison with a combustion car shows it (see Car::Comparison).
class Car::Driving # rubocop:disable Metrics/ClassLength
  # Long enough that the change of the battery content is a small error,
  # short enough to keep the season and to fix a recent rate soon
  MARGIN_DAYS = 14
  public_constant :MARGIN_DAYS

  # The margin of the widest window, for a car that drives little and
  # charges seldom
  MAX_MARGIN_DAYS = 3 * MARGIN_DAYS
  public_constant :MAX_MARGIN_DAYS

  MIN_DISTANCE = 100
  public_constant :MIN_DISTANCE

  # A factor of a month outside these bounds hints at missing data, like a
  # charge that a collector did not report. The month then keeps its days.
  FACTORS = 0.5..2.0
  private_constant :FACTORS

  NO_FACTORS = [1.0, 1.0].freeze
  private_constant :NO_FACTORS

  # The dates that the driving of the given dates reads: the windows of
  # their calendar years, for the factors of their months (see
  # #month_factors)
  def self.reach(dates, min_date:, max_date:) = window_reach(dates.begin.beginning_of_year..dates.end.end_of_year, min_date:, max_date:)

  # The dates that the windows of the given dates read, enough for #rate:
  # MAX_MARGIN_DAYS more on each side, from the first date of the
  # installation to `max_date`, which is today or earlier. The day before the
  # first window gives the state of charge at its start.
  def self.window_reach(dates, min_date:, max_date:)
    [dates.begin - MAX_MARGIN_DAYS - 1, min_date].compact.max..[dates.end + MAX_MARGIN_DAYS, max_date].min
  end

  # The ledger must hold the reach of each date to ask for. No window holds a
  # day after `max_date`, so the rates of a visitor tell nothing about the days
  # that only the admin sees (see Car::AdminOnlyDays).
  def initialize(ledger, min_date:, max_date:)
    @ledger = ledger
    @min_date = min_date
    @max_date = max_date
  end

  # The driving of the given cars of the ledger on the given dates. A car
  # drives only on the dates inside its bounds.
  def totals(dates, cars: ledger.cars)
    Totals.sum(cars.flat_map { |car| in_bounds(car, dates)&.filter_map { day(car, it) } || [] })
  end

  # [[date, Totals], ...] of a car: each of the given dates inside its bounds
  # with a distance and a rate
  def days(car, dates)
    in_bounds(car, dates)&.filter_map { |date| day(car, date)&.then { [date, it] } } || []
  end

  # The distance (km) of a car on the given dates inside its bounds, also on
  # the days without a rate
  def distance(car, dates) = in_bounds(car, dates)&.then { sum(car, it, :distance) } || 0.0

  # The given dates inside the bounds of a car, nil without one
  def in_bounds(car, dates)
    from = [dates.begin, bounds(car).begin].max
    to = [dates.end, bounds(car).end].min
    from..to if from <= to
  end

  # The given dates inside the period of use of a car, from the first date
  # of the installation to today, nil without one. Unlike #in_bounds, they
  # do not wait for the first distance, so they fit a cost that is due for
  # the time, like a tax.
  def in_use(car, dates)
    from = [dates.begin, min_date, car.active_from].compact.max
    to = [dates.end, Date.current, car.active_until].compact.min
    from..to if from <= to
  end

  # The rates of a car per km at the window of a date: the energy (Wh), and
  # the cost before the bonus of the supplier, nil without a cost rate. Nil
  # without an energy rate, also in the widest window. The window and the
  # factor per km that turns its sums into the rates give the sources of a
  # day (see #sources).
  Rate = Data.define(:energy_wh, :cost, :window, :per_km)
  public_constant :Rate

  def rate(car, date)
    memo(:rate, car.id, date) do
      MARGIN_DAYS.step(MAX_MARGIN_DAYS, MARGIN_DAYS).lazy.filter_map { rate_of(car, window(car, date, it)) }.first
    end
  end

  # The Car::EnergySources of a car on a date (see Car::Ledger#daily_sources),
  # nil without a distance or a cost rate: the sums of each source in the
  # window at the rate of the day, scaled like the day (see #day). The source
  # with the bonus takes the rest of the cost, so the sources add up to the
  # energy and the cost of the day. Each day is computed once.
  def sources(car, date)
    memo(:sources, car.id, date) do
      day = day(car, date)
      next unless day&.cost_rated?

      rate = rate(car, date)
      share = day.distance * rate.per_km
      energy, cost = month_factors(car, date.beginning_of_month)
      sources = Car::EnergySources.members.index_with do |source|
        Car::EnergySources::Source.new(
          energy_wh: sum(car, rate.window, [source, :kwh]) * 1000.0 * share * energy,
          cost: sum(car, rate.window, [source, :cost]) * share * cost,
        )
      end
      key = bonus_source(car, date, rate.window)
      rest = day.cost - sources.except(key).values.sum(&:cost)
      Car::EnergySources.new(**sources, key => sources[key].with(cost: rest))
    end
  end

  private

  attr_reader :ledger, :min_date, :max_date

  # [energy, cost]: the factors that scale the days of a calendar month. A
  # past month inside the bounds of the car scales to its balance with the
  # state of charge at both ends (see #balance_factors), and without it
  # together with the other such months of its year (see #year_factors).
  # Otherwise both factors are 1.
  def month_factors(car, month)
    memo(:month_factors, car.id, month) do
      dates = month.all_month
      next NO_FACTORS unless anchored?(car, dates)

      ends = battery_ends(car, dates)
      ends ? balance_factors(car, dates, ends) : year_factors(car, month.year)[month]
    end
  end

  # The sum of a daily value of a car over a range of the ledger (see
  # Car::Driving::Sums)
  def sum(car, range, key)
    sums = (@sums ||= {})[car.id] ||= Sums.new(ledger, car)
    sums.call(key, range)
  end

  # The rates of a window, nil without enough distance or charged energy
  def rate_of(car, window)
    window_distance = sum(car, window, :distance)
    charged_wh = sum(car, window, :energy_wh)
    return if window_distance < MIN_DISTANCE || !charged_wh.positive?

    per_km = driven_share(car, window, charged_wh) / window_distance
    cost = (sum(car, window, :cost) * per_km if costed?(car, window))
    Rate.new(energy_wh: charged_wh * per_km, cost:, window:, per_km:)
  end

  # The driving of a car on a date, scaled to the balance of its month, less
  # the bonus of its energy
  def day(car, date)
    day = window_day(car, date)
    return unless day

    month = date.beginning_of_month
    energy, cost = month_factors(car, month)
    energy_wh = day.energy_wh * energy
    bonus = day.cost_rated? ? energy_wh * bonus_per_wh(car, month) : 0.0
    day.with(energy_wh:, cost: (day.cost * cost) - bonus)
  end

  # The bonus of the sessions of a car in a month for each Wh that they
  # charged. The energy decides and not the distance, so a month that charges
  # for the next one, or whose distance is missing, takes only its part. A
  # month that drives on more energy than it charged shares the bonus out over
  # its driven energy, so its days never take more than the bonus.
  def bonus_per_wh(car, month)
    memo(:bonus_per_wh, car.id, month) do
      dates = in_bounds(car, month.all_month)
      bonus = dates ? sum(car, dates, :bonus) : 0.0
      next 0.0 unless bonus.positive?

      driven_wh = month_window(car, dates).energy_wh * month_factors(car, month).first
      bonus / [sum(car, dates, :energy_wh), driven_wh].max
    end
  end

  # The source that holds the bonus of a day: the grid, or without a grid
  # share the whole wallbox, which counts as PV (see Car::Ledger#daily_sources).
  # The bonus comes from the month, so the month decides, and without a bonus
  # the window of the day.
  def bonus_source(car, date, window)
    month = in_bounds(car, date.all_month)
    range = month && sum(car, month, :bonus).round(2).nonzero? ? month : window
    %i[kwh cost].any? { sum(car, range, [:grid, it]).round(2).nonzero? } ? :grid : :pv
  end

  # The driving of a car on a date at the rates of its window, before the
  # bonus, or nil without a rate. The balance of the month asks for each of its
  # days, so each day is computed once.
  def window_day(car, date)
    memo(:window_day, car.id, date) do
      distance = ledger.daily_distance(car, date)
      rate = rate(car, date) if distance.positive?
      next unless rate

      cost_distance = rate.cost ? distance : 0.0
      Totals.new(distance:, energy_wh: distance * rate.energy_wh, cost_distance:, cost: cost_distance * rate.cost.to_f)
    end
  end

  # The share of the charged energy of the window that the car drove on: the
  # charged energy less the energy that the battery holds more at the end of
  # the window. The cost takes the same share, so the energy in the battery
  # has the average price of the window. Without the states of charge at the
  # start and the end of the window, or without the energy of a percent, the
  # share is 1.
  def driven_share(car, window, charged_wh)
    wh_per_percent, soc_start, soc_end = battery_ends(car, window)
    return 1.0 unless wh_per_percent

    driven_wh = charged_wh - ((soc_end - soc_start) * wh_per_percent)
    driven_wh.positive? ? driven_wh / charged_wh : 1.0
  end

  # Whether a calendar month is past and inside the bounds of the car, with
  # the day before it for the state of charge at its start
  def anchored?(car, dates) = dates.end < Date.current && bounds(car).cover?((dates.begin - 1)..dates.end)

  # The factors to the balance of a month: the charged energy and its cost
  # less the energy that the battery holds more at the end of the month than
  # at the end of the month before, and its value, before the bonus
  def balance_factors(car, dates, ends)
    wh_per_percent, soc_start, soc_end = ends
    energy_wh = sum(car, dates, :energy_wh) - ((soc_end - soc_start) * wh_per_percent)
    cost = balance_cost(car, dates, *ends)
    window = month_window(car, dates)
    [
      (factor(energy_wh, window.energy_wh) if rated?(car, dates, :distance)),
      (factor(cost, window.cost) if cost && rated?(car, dates, :cost_distance)),
    ].map { it || 1.0 }
  end

  # { month => [energy, cost] } of the past months of a year without the
  # state of charge at their ends. Together they scale to their charged
  # energy and their charging cost, because the change of the battery is
  # unknown. Over many charges, this change is a small error. A month that
  # does not hold each kilometer stays out of the energy, and a month with a
  # session without a cost stays out of the cost. The current year takes
  # its past months, so its factors change at the end of each month.
  def year_factors(car, year)
    memo(:year_factors, car.id, year) do
      months = (1..12).map { Date.new(year, it).all_month }.select { anchored?(car, it) && !battery_ends(car, it) }
      energy = group_factors(car, months.select { rated?(car, it, :distance) }, :energy_wh)
      cost = group_factors(car, months.select { rated?(car, it, :cost_distance) && costed?(car, it) }, :cost)
      months.to_h { [it.begin, [energy.fetch(it.begin, 1.0), cost.fetch(it.begin, 1.0)]] }
    end
  end

  # { month => factor }: one factor that scales the windows of the months
  # together to their charged energy or charging cost (`key`), empty
  # outside FACTORS
  def group_factors(car, months, key)
    value = factor(months.sum { sum(car, it, key) }, months.sum { month_window(car, it).public_send(key) })
    value ? months.to_h { [it.begin, value] } : {}
  end

  def factor(balance, window)
    value = balance / window if window.positive?
    value if value && FACTORS.cover?(value)
  end

  # The days of a month at the rates of their windows
  def month_window(car, dates)
    memo(:month_window, car.id, dates.begin) { Totals.sum(dates.filter_map { window_day(car, it) }) }
  end

  # Whether the days of a month hold each of its kilometers, in their
  # distance or in their cost distance
  def rated?(car, dates, member) = month_window(car, dates).public_send(member) >= sum(car, dates, :distance) - 0.5

  # [Wh of a percent, state of charge at the day before the dates, at their
  # last day], nil without one of them. A percent is k of the energy (see
  # ChargingSession.kwh_per_percent).
  def battery_ends(car, dates)
    ends = [ledger.kwh_per_percent(car, max_date:)&.*(1000), ledger.daily_soc(car, dates.begin - 1), ledger.daily_soc(car, dates.end)]
    ends if ends.all?
  end

  # The cost of the month less the value of the energy in the battery: the
  # energy at each end has the price of the window there (see #price). Nil
  # with a session without a cost or without a price at an end.
  def balance_cost(car, dates, wh_per_percent, soc_start, soc_end)
    start_price, end_price = [dates.begin - 1, dates.end].map { price(car, it) }
    return unless start_price && end_price && costed?(car, dates)

    sum(car, dates, :cost) - (wh_per_percent * ((soc_end * end_price) - (soc_start * start_price)))
  end

  # The price of a Wh in the window of a date, nil without a cost rate. The
  # share of the state of charge cancels out.
  def price(car, date) = rate(car, date)&.then { it.cost / it.energy_wh if it.cost }

  # The days that a window of the car can hold: from the first date of the
  # installation to `max_date`, inside the period of use of the car. So the rate
  # of a new car holds no energy of the car before it. A window starts at
  # the first distance too, because the charges before an odometer have no
  # kilometers.
  def bounds(car)
    (@bounds ||= {})[car.id] ||= [min_date, car.active_from, ledger.distance_since(car)].compact.max..[max_date, car.active_until].compact.min
  end

  def window(car, date, margin)
    [date - margin, bounds(car).begin].max..[date + margin, bounds(car).end].min
  end

  # Whether each session of a car on the dates has a cost
  def costed?(car, dates) = sum(car, dates, :uncosted).zero?

  # The days, the months and the years ask for the same values more than
  # once, so each is computed once per key. A nil is kept, too. The values
  # nest by name and car, because a hash of an array key costs more, and
  # each day asks for several values.
  def memo(name, car_id, key)
    values = ((@memo ||= {})[name] ||= {})[car_id] ||= {}
    return values[key] if values.key?(key)

    values[key] = yield
  end
end
