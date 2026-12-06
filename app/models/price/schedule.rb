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
class Price::Schedule
  # One price entry, newest first in #entries
  Entry = Data.define(:starts_at, :amounts, :windows, :holidays, :season_amounts)
  private_constant :Entry

  COLUMNS = %i[name starts_at value tier_amounts tier_windows holidays season_amounts].freeze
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

  # Price per kWh of tier 1 on the given date, nil before the first price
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
    Sensor::Definitions::FinanceBase.electricity_cost(energy, tier_amounts(date), tiers)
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
    minute = (time.hour * 60) + time.min

    windows_on(name, time.to_date).find { |_, ranges| ranges.any? { |from, to| minute.between?(from, to - 1) } }&.first || 1
  end

  # Price per kWh at a time: the amount of the tier of the price at that time
  def amount_at(name, time)
    amounts(name, time.in_time_zone.to_date)&.dig(tier_at(name, time) - 1)
  end

  # The electricity price per kWh at a time, with the difference of the tier
  # of the grid fee to its tier 1 (see PriceTiers)
  def electricity_amount_at(time)
    amount = amount_at(:electricity, time)
    grid_fee = amounts(:grid_fee, time.in_time_zone.to_date)
    return amount unless amount && grid_fee

    amount + grid_fee[tier_at(:grid_fee, time) - 1] - grid_fee.first
  end

  # Whether a price with tiers has windows on the date
  def tiered_on?(date)
    PriceTiers::TIERED_NAMES.any? { windows_on(it, date).any? }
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
    Entry.new(starts_at: row[:starts_at], amounts:, windows:, holidays: row[:holidays], season_amounts:)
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

  def entry(name, date)
    entries(name).find { it.starts_at <= date }
  end

  # A price has windows only with tier 2 and up (see PriceTiers)
  def tiered?(entry) = entry.present? && entry.windows.any?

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
