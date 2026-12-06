# The time windows of a price (see Price::Window) as the form edits them: a
# grid of quarter hours for each type of day, whose cells hold the number of
# their tier. A cell of tier 1 is no window, because tier 1 is the rest of the
# day.
#
# A grid belongs to a season of months. The first season holds the months that
# no other season names, which is the whole year while it is the only one. So
# the seasons split the year, and their windows cannot overlap.
#
# The form sends the grids as JSON (see the controller of
# Price::Tiers::Component), a row as a string of one digit for each quarter
# hour:
#
#   { "seasons": [{ "months": [], "days": { "weekday": "2222...1111", ... } }, ...] }
#
# A season besides the first one can have amounts of its own, one for each
# tier, nil where the amount of the price applies (see PriceSeasons):
#
#   { "months": [11, 12], "days": { ... }, "amounts": ["0.34", null] }
class Price::TierSchedule
  STEP = Price::Window::STEP
  private_constant :STEP

  CELLS = Price::Window::MINUTES_PER_DAY / STEP
  public_constant :CELLS

  MONTHS = (1..12).to_a.freeze
  private_constant :MONTHS

  Season = Data.define(:months, :days, :amounts)
  private_constant :Season

  # A window for all year applies in the months of every season, so each
  # season gets it as well. The months with amounts of their own (see
  # PriceSeasons#seasons) are a season, also without windows of their own.
  def self.from_windows(windows, priced = [])
    groups = windows.group_by(&:months)
    all_year = groups.delete([])
    add_priced(groups, priced)
    amounts = amounts_of_groups(groups.keys, priced)
    rest = all_year || rest_group(groups, amounts)
    seasons = [build_season([], rest)] + groups.sort.map { |months, list| build_season(months, list + all_year.to_a, amounts[months]) }
    new(seasons)
  end

  # The months with amounts of their own and without windows of their own.
  # PriceSeasons#seasons joins the months of two seasons with the same
  # amounts, so only the months without a group of windows get one.
  def self.add_priced(groups, priced)
    priced.each do |(months, _)|
      rest = months - groups.keys.flatten
      groups[rest] ||= [] if rest.any?
    end
  end
  private_class_method :add_priced

  # The amounts of each group, by its months: the amounts that all of its
  # months share, else none
  def self.amounts_of_groups(keys, priced)
    by_month = priced.flat_map { |months, list| months.map { [it, list] } }.to_h
    keys.index_with do |months|
      lists = months.map { by_month[it] }.uniq
      lists.size == 1 && lists.first ? lists.first : []
    end
  end
  private_class_method :amounts_of_groups

  # Without a window for all year, the group with the most months becomes the
  # first season, as long as the groups split the whole year. It then gets
  # the same months back as the rest. A group with amounts of its own stays a
  # season, because the first season has the amounts of the price.
  def self.rest_group(groups, amounts)
    return [] unless groups.keys.flatten.sort == MONTHS

    rest = groups.keys.select { amounts[it].empty? }.max_by(&:size)
    rest ? groups.delete(rest) : []
  end
  private_class_method :rest_group

  def self.from_json(text)
    data = JSON.parse(text.to_s)
    return unless data.is_a?(Hash)

    seasons = Array(data['seasons']).filter_map.with_index { |season, index| parse_season(season, first: index.zero?) if season.is_a?(Hash) }
    new(seasons.presence || [build_season([], [])])
  rescue JSON::ParserError
    nil
  end

  # A season of the JSON. Another season than the first needs months.
  def self.parse_season(season, first:)
    months = Array(season['months']).map(&:to_i).select { MONTHS.include?(it) }.uniq.sort
    return if !first && months.empty?

    days = Price::Window::DAY_TYPES.index_with { parse_row(season.dig('days', it)) }
    amounts = first ? [] : Array(season['amounts']).first(PriceTiers::MAX_TIERS).map { parse_amount(it) }
    Season.new(months: first ? [] : months, days:, amounts:)
  end
  private_class_method :parse_season

  # An amount of the JSON, nil for an empty one. A text that is no number
  # stays, so the price fails to validate.
  def self.parse_amount(value)
    return if value.blank?

    number = Float(value.to_s, exception: false)
    number ? number.round(5) : value.to_s
  end
  private_class_method :parse_amount

  def self.build_season(months, windows, amounts = [])
    days =
      Price::Window::DAY_TYPES.index_with do |day_type|
        row = Array.new(CELLS, 1)
        windows.select { it.day_type == day_type && it.valid_times? }.each { row.fill(it.tier, (it.from / STEP)...(it.to / STEP)) }
        row
      end
    Season.new(months:, days:, amounts:)
  end
  private_class_method :build_season

  # A row of the JSON, unknown digits as tier 1
  def self.parse_row(text)
    cells = text.to_s[0...CELLS].chars.map { it.to_i.between?(1, PriceTiers::MAX_TIERS) ? it.to_i : 1 }
    cells + Array.new(CELLS - cells.size, 1)
  end
  private_class_method :parse_row

  def initialize(seasons)
    @seasons = seasons
  end

  attr_reader :seasons

  def windows
    seasons.each_with_index.flat_map do |season, index|
      months = index.zero? ? rest_months : season.months
      next [] if index.zero? && seasons.size > 1 && months.empty?

      season.days.flat_map { |day_type, row| windows_of_row(row, day_type, months) }
    end
  end

  def to_json(*)
    {
      seasons:
        seasons.map do |season|
          { months: season.months, days: season.days.transform_values(&:join), amounts: season.amounts }
        end,
    }.to_json(*)
  end

  # Whether two seasons besides the first one name the same month. The amounts
  # of the later one would replace the ones of the earlier one in that month.
  def overlapping_months?
    months = seasons.drop(1).flat_map(&:months)
    months.size != months.uniq.size
  end

  # The amounts of the months of the seasons besides the first one:
  # { "11" => [0.34, nil], ... } (see PriceSeasons)
  def season_amounts
    seasons.drop(1).each_with_object({}) do |season, result|
      next if season.amounts.compact.empty?

      season.months.each { result[it.to_s] = season.amounts }
    end
  end

  private

  # The months of the first season: all that no other season names. Empty
  # while it is the only one, as a window without months applies all year.
  def rest_months
    named = seasons.drop(1).flat_map(&:months)
    named.empty? ? [] : MONTHS - named
  end

  # A window for each run of cells of tier 2 and up
  def windows_of_row(row, day_type, months)
    row.each_with_index.chunk_while { |(tier, _), (other, _)| tier == other }.filter_map do |run|
      tier = run.first.first
      next if tier == 1

      Price::Window.new(tier:, day_type:, from: run.first.last * STEP, to: (run.last.last + 1) * STEP, months:)
    end
  end
end
