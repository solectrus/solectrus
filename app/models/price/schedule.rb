# The tariff: which price and which tier apply on a date or at a time. The
# electricity price and the grid fee can have up to three tiers each (see
# PriceTiers), the feed-in price has one.
#
# Each question names the price, and the tiers of a price come from its own
# windows. A price without windows is tier 1 at any time. A second tariff,
# like the one of a heat pump with a meter of its own, is then a further
# name.
#
# Every part that prices energy by the time of day asks this object: the
# build of the summaries, the hourly totals, the charts and the charging
# sessions. A dynamic tariff can then be a second implementation of the same
# questions.
#
# One query reads all prices with their holidays when the schedule is made,
# so the questions need no database.
#
# A dynamic price (see PriceDynamic) has an amount for each quarter hour from
# its price sensor, which InfluxDB answers (see Price::SpotPrices). Its
# amounts of a date are nil, so a reader that asks for the amount of a day
# finds none. The rate of a quarter hour is its spot price times the factor
# plus the surcharge of the entry (see PriceDynamic).
class Price::Schedule # rubocop:disable Metrics/ClassLength
  # One price entry, newest first in #entries
  Entry = Data.define(:starts_at, :amounts, :windows, :labels, :holidays, :season_amounts, :spot_terms)
  private_constant :Entry

  COLUMNS = %i[name starts_at value tier_amounts tier_windows tier_labels holidays season_amounts dynamic spot_factor spot_surcharge spot_sensor].freeze
  private_constant :COLUMNS

  def initialize
    @entries =
      Price
        .order(starts_at: :desc)
        .pluck(*COLUMNS)
        .map { COLUMNS.zip(it).to_h }
        .group_by { it[:name] }
        .transform_values { |rows| rows.map { entry_of(it) } }
    @windows_on = {}
    @holiday_dates = {}
  end

  # The amounts of the dynamic prices (see Price::SpotPrices), read when a
  # question needs them, each from the sensor of its entry
  def spot_prices = @spot_prices ||= Price::SpotPrices.new(->(name, date) { spot_terms(name, date)&.sensor })

  # The Price::SpotTerms of a dynamic price on the date, nil for a fixed
  # price
  def spot_terms(name, date) = entry(name, date)&.spot_terms

  # Whether the price of the name is dynamic on the date
  def dynamic?(name, date) = !spot_terms(name, date).nil?

  # { name => Price::SpotTerms } of the prices that are dynamic on the date
  def spot_terms_on(date) = PriceDynamic::SENSORS.keys.index_with { spot_terms(it, date) }.compact

  # { date => [name, ...] } of the dates with a dynamic price
  def dynamic_plans(dates) = dates.index_with { spot_terms_on(it).keys }.reject { |_, names| names.empty? }

  # Whether a price of the names is dynamic on a date of the range, like
  # the days of a timeframe
  def dynamic_within?(names, dates)
    names.any? { |name| entries(name).any?(&:spot_terms) } && dates.any? { |date| names.any? { dynamic?(it, date) } }
  end

  # Whether a price of the name applies on the date, a fixed or a dynamic one
  def priced?(name, date) = entry(name, date).present?

  # Price per kWh of tier 1 on the given date, nil before the first price
  # and for a dynamic price
  def at(name, date)
    amounts(name, date)&.first
  end

  # [tier 1, tier 2, ...] per kWh on the given date, nil before the first
  # price. A tier that the price does not have is nil. A month with amounts
  # of its own has them (see PriceSeasons).
  def amounts(name, date)
    entry = entry(name, date)
    entry && (entry.season_amounts[date.month.to_s] || entry.amounts)
  end

  # The amounts of the prices with tiers on the given date:
  # { electricity: [...], grid_fee: [...] }, nil for a price without an entry
  def tier_amounts(date)
    PriceTiers::TIERED_NAMES.to_h { [it.to_sym, amounts(it, date)] }
  end

  # What energy costs at the electricity price of a date, with the grid fee,
  # by the tiers of both (see Sensor::Definitions::FinanceBase.electricity_cost).
  # `tiers` holds the energy of tier 2 and up by its aggregation. Nil before
  # the first price.
  def electricity_cost(date, energy, tiers = {})
    Sensor::Definitions::FinanceBase.electricity_cost(energy, tier_amounts(date).merge(electricity_spot: spot_terms(:electricity, date)), tiers)
  end

  # The windows of tier 2 and up of a price on a date, as minutes after
  # midnight: { 2 => [[from, to], ...], 3 => [...] }. Empty on a date with a
  # price of one tier.
  def windows_on(name, date)
    @windows_on[[name.to_s, date]] ||= begin
      entry = entry(name, date)
      if tiered?(entry)
        type = day_type(date, entry)
        entry
          .windows
          .select { it.day_type == type && it.applies_in?(date.month) }
          .group_by(&:tier)
          .transform_values { |list| list.map { [it.from, it.to] }.sort }
      else
        {}
      end
    end
  end

  # The tier of a price at a time, 1 outside of every window. The windows are
  # wall-clock times, so the minute comes from the clock.
  def tier_at(name, time)
    time = time.in_time_zone
    tier_in(name, time.to_date, (time.hour * 60) + time.min)
  end

  # The name of the tier of a price at a time (see PriceTiers#tier_name),
  # nil while the price has no windows on its date
  def tier_name_at(name, time)
    date = time.in_time_zone.to_date
    Price.tier_name_in(entry(name, date).labels, tier_at(name, time)) if windows_on(name, date).any?
  end

  # The tier of a price at a minute of the clock on a date
  def tier_in(name, date, minute)
    windows_on(name, date).find { |_, ranges| ranges.any? { |from, to| minute.between?(from, to - 1) } }&.first || 1
  end

  # Price per kWh at a time: the amount of the tier of the price at that
  # time, or the amount of its quarter hour for a dynamic price. Nil without
  # a price.
  def amount_at(name, time)
    date = time.in_time_zone.to_date
    return spot_terms(name, date).rate(spot_prices.at(name, time)) if dynamic?(name, date)

    amounts(name, date)&.dig(tier_at(name, time) - 1)
  end

  # The electricity price per kWh at a time, with the difference of the tier
  # of the grid fee to its tier 1 (see PriceTiers)
  def electricity_amount_at(time)
    with_grid_fee(amount_at(:electricity, time), time)
  end

  # The price per kWh of the name for a time range on one day, like the
  # bucket of a chart: the mean of the quarter hours of a dynamic price, the
  # price of the middle otherwise. The electricity price has the grid fee of
  # the middle. A quarter hour without a spot price takes the mean of its
  # day (see Price::SpotPrices#billed). Nil on a day without any price.
  def mean_price(name, from, to)
    spot_price_at(name, from + ((to - from) / 2)) { spot_prices.mean(name, from, to) }
  end

  # The amount of the price of the name at a time, the electricity price
  # with the grid fee
  def price_at(name, time)
    name.to_s == 'electricity' ? electricity_amount_at(time) : amount_at(name, time)
  end

  # The price of the name at a time for the money of an energy: a quarter
  # hour without a spot price takes the mean of its day (see
  # Price::SpotPrices#billed), else like #price_at
  def billed_price_at(name, time)
    spot_price_at(name, time) { spot_prices.billed_at(name, time) }
  end

  # The electricity price per kWh of a spot price at a minute of the clock
  # on a dynamic date, with the grid fee of that minute, like the extreme
  # of the spot prices in a window (see Price::ElectricityRanges)
  def electricity_rate_in(date, minute, spot) = spot_price_at(:electricity, time_of(date, minute)) { spot }

  # Whether a price with tiers has windows on the date
  def tiered_on?(date)
    PriceTiers::TIERED_NAMES.any? { windows_on(it, date).any? }
  end

  # Whether the electricity price with the grid fee changes within a day of
  # the dates: a dynamic price or windows of a tier.
  #
  # An entry can only change where it starts or a month begins, so those
  # dates stand for the days between them. The windows depend on the day,
  # so the days count from the first entry with windows on.
  def variable_electricity_price?(dates)
    starts = change_dates(dates)
    return true if starts.any? { dynamic?(:electricity, it) }

    tiered_from = starts.find { |date| PriceTiers::TIERED_NAMES.any? { tiered?(entry(it, date)) } }
    tiered_from.present? && (tiered_from..dates.last).any? { tiered_on?(it) }
  end

  # Whether the electricity price with the grid fee is the same at any time
  # of the dates: not variable and one amount. A date before the first price
  # has no amount and does not count. Without windows, the grid fee adds
  # nothing to tier 1 (see #with_grid_fee).
  def one_electricity_price?(dates)
    !variable_electricity_price?(dates) && change_dates(dates).filter_map { at(:electricity, it) }.uniq.one?
  end

  # The parts of a time range, each in one tier of a price:
  # [[from, to, tier], ...]. Midnight is the start of a day, 24:00 the start
  # of the next day. The windows belong to local days, so the dates come from
  # the local clock, also for a time in UTC.
  def segments(name, from, to)
    cuts = (from.in_time_zone.to_date..to.in_time_zone.to_date).flat_map do |date|
      windows_on(name, date).flat_map { |tier, ranges| ranges.map { |start, stop| [time_of(date, start), time_of(date, stop), tier] } }
    end

    split(from, to, cuts.sort_by(&:first))
  end

  # The time ranges of each tier of a price in a time range:
  # { tier => [[from, to], ...] }
  def tier_ranges(name, from, to)
    segments(name, from, to).group_by(&:last).transform_values { |list| list.map { it.first(2) } }
  end

  # The time ranges of tier 2 and up of the prices with tiers in a time
  # range, by the aggregation that stores their energy (see
  # Sensor::SummaryTiers::STORED_TIERS): { sum_tier2: [[from, to], ...], ... }
  def stored_ranges(from, to)
    PriceTiers::TIERED_NAMES.each_with_object({}) do |name, result|
      tier_ranges(name, from, to).except(1).each { |tier, list| result[Sensor::SummaryTiers::STORED_TIERS[[name.to_sym, tier]]] = list }
    end
  end

  private

  # An entry of a row of the prices. The amounts of a month fill a tier
  # without an amount of its own from the amounts of the price.
  def entry_of(row)
    amounts = [row[:value], *row[:tier_amounts]].map { it&.to_f }
    season_amounts = row[:season_amounts].transform_values { |list| amounts.each_with_index.map { |amount, index| list[index]&.to_f || amount } }
    windows = row[:tier_windows].map { Price::Window.from_h(it) }
    spot_terms = Price::SpotTerms.new(row[:spot_factor].to_f, row[:spot_surcharge].to_f, Price.price_sensor_of(row[:name], row[:spot_sensor])) if row[:dynamic]
    Entry.new(starts_at: row[:starts_at], amounts:, windows:, labels: row[:tier_labels], holidays: row[:holidays], season_amounts:, spot_terms:)
  end

  # The local time of a minute after midnight. 24:00 is the start of the next
  # day, which on a day with a change of the daylight saving time is not 24
  # hours later.
  #
  # A minute in the gap of the change to summer time, like 02:30, does not
  # exist. The clock jumps from 02:00 to 03:00, so the time is the end of the
  # gap, as #tier_at reads the clock. Without it, 02:30 became 03:30.
  def time_of(date, minute)
    return date.next_day.in_time_zone if minute >= Price::Window::MINUTES_PER_DAY

    time = date.in_time_zone.change(hour: minute / 60, min: minute % 60)
    (time.hour * 60) + time.min == minute ? time : time.change(min: 0)
  end

  # weekday, saturday or sunday. A holiday of the price counts as a Sunday.
  def day_type(date, entry)
    return 'sunday' if date.sunday? || holiday?(date, entry)
    return 'saturday' if date.saturday?

    'weekday'
  end

  # The dates of the holidays of an entry, once for each list and year. Two
  # names can have entries with the same start, so the list is the key.
  def holiday?(date, entry)
    dates = @holiday_dates[[entry.holidays, date.year]] ||=
      entry.holidays.filter_map { Price::Holiday.date(it, date.year) }.to_set
    dates.include?(date)
  end

  def entries(name) = @entries.fetch(name.to_s, [])

  # The rate at a time of the spot price that the block gives, the
  # electricity price with the grid fee. #price_at while the price is not
  # dynamic.
  def spot_price_at(name, time)
    date = time.in_time_zone.to_date
    return price_at(name, time) unless dynamic?(name, date)

    amount = spot_terms(name, date).rate(yield)
    name.to_s == 'electricity' ? with_grid_fee(amount, time) : amount
  end

  # The amount with the difference of the tier of the grid fee to its tier
  # 1 at a time (see PriceTiers)
  def with_grid_fee(amount, time)
    grid_fee = amounts(:grid_fee, time.in_time_zone.to_date)
    return amount unless amount && grid_fee&.first

    amount + grid_fee[tier_at(:grid_fee, time) - 1] - grid_fee.first
  end

  def entry(name, date)
    entries(name).find { it.starts_at <= date }
  end

  # A price has windows only with tier 2 and up (see PriceTiers)
  def tiered?(entry) = entry.present? && entry.windows.any?

  # The first date of the range, the first day of each month in it and the
  # start of each entry in it, in order
  def change_dates(dates)
    months = (dates.first.next_month.beginning_of_month..dates.last).step(1.month)
    starts = PriceTiers::TIERED_NAMES.flat_map { entries(it).map(&:starts_at) }.select { dates.cover?(it) }
    [dates.first, *months, *starts].uniq.sort
  end

  def split(from, to, cuts)
    result = []
    cursor = from
    cuts.each do |start, stop, tier|
      next if stop <= cursor || start >= to

      result << [cursor, start, 1] if start > cursor
      result << [[start, cursor].max, [stop, to].min, tier]
      cursor = [stop, to].min
    end
    result << [cursor, to, 1] if cursor < to
    result
  end
end
