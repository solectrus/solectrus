# The tiers of an electricity price or of the grid fee in its form (see
# PriceTiers): a row with the name and the amount of each tier, a button for
# one more tier, and the times of the tiers as a grid of quarter hours for
# each type of day (see Price::TierSchedule). The controller beside it shows
# the rows of the number of tiers, draws the grid and lets the pointer or the
# keyboard paint a tier over it.
#
#   = render Price::Tiers::Component.new(form: f, price:)
class Price::Tiers::Component < ViewComponent::Base
  # The color of each tier, on the swatch of its row and in the grid. Tier 1
  # is the rest of the day, so it has the quiet color.
  COLORS = {
    1 => 'bg-faint',
    2 => 'bg-tag-indigo',
    3 => 'bg-tag-amber',
  }.freeze
  public_constant :COLORS

  # The look of the parts that the controller draws, so the look of the grid
  # stays in one place: the time beside the pointer, the switch of the
  # seasons, a month of a season and the bar of a day. The current season and
  # a chosen month take their look from aria-selected and aria-pressed.
  LOOKS = {
    tip: 'rounded-sm bg-raised shadow ring-1 ring-raised-ring',
    switch: 'rounded-tile bg-fill',
    season: 'rounded-segment text-muted aria-selected:bg-control-thumb aria-selected:text-fg aria-selected:shadow-sm',
    month: 'rounded-control bg-fill text-fg-secondary enabled:hover:bg-fill-strong ' \
           'aria-pressed:bg-fg aria-pressed:text-surface aria-pressed:enabled:hover:bg-fg-secondary',
    bar: 'rounded-control',
  }.freeze
  public_constant :LOOKS

  def initialize(form:, price:)
    super()
    @form = form
    @price = price
  end

  attr_reader :form, :price

  def tiers = 1..PriceTiers::MAX_TIERS

  def tier_count = price.tier_count_choice

  # The kind of a price that can also be dynamic switches between one tier
  # and more (see Price::Kind::Component)
  def switched? = price.dynamicable?

  # With such a switch, one tier offers no button for another
  def add_tier_hidden? = switched? && tier_count == 1

  # The title of the amounts: the energy price, or the grid fee
  def amount_title = t(".amount.#{price.name}")

  # The grid fee adds the difference of a tier to its tier 1, which the
  # electricity price holds already (see PriceTiers)
  def amount_footer = (t('.grid_fee_footer') if price.grid_fee?)

  # The label of tier 1 alone: the grid fee names it the standard, the one
  # of its price sheet
  def single_label = t(price.grid_fee? ? '.standard_per_kwh' : '.per_kwh')

  def amount_label(tier) = t(".amount_of.#{price.name}", tier:)

  # Tier 1 is the column `value`, the other tiers the list `tier_amounts`
  def amount_name(tier)
    tier == 1 ? 'price[amount_per_kwh]' : 'price[tier_amounts][]'
  end

  def amount_id(tier)
    tier == 1 ? 'price_amount_per_kwh' : "price_tier_amount_#{tier}"
  end

  def amount_value(tier)
    Currency.input_value(price.amount_of(tier))
  end

  # The errors of the amount of a tier (see PriceTiers#validate_tier_amounts)
  def amount_errors(tier)
    return price.errors.full_messages_for(:amount_per_kwh) if tier == 1

    price.errors.where(:tier_amounts, tier:).map(&:full_message)
  end

  def schedule_errors
    price.errors.full_messages_for(:tier_windows) + price.errors.full_messages_for(:season_amounts)
  end

  def schedule_json
    price.tier_schedule.to_json
  end

  # The texts that the controller writes into the form
  def texts
    {
      dayTypes: Price::Window::DAY_TYPES.index_with { t(".day_types.#{it}") },
      months: I18n.t('date.abbr_month_names').drop(1),
      allYear: t('.all_year'),
      restMonths: t('.rest_months'),
      noRestMonths: t('.no_rest_months'),
      pickMonths: t('.pick_months'),
      restShort: t('.rest_short'),
      noMonths: t('.no_months'),
      seasons: t('.seasons'),
      seasonAmounts: t('.season_amounts'),
      seasonAmountsHint: t('.season_amounts_hint'),
      seasonAmountOf: t('.season_amount_of'),
      currency: Currency.symbol,
      suggestions: t(".suggestions.#{price.name}"),
      # The forms of the count, with the placeholder of the number. The
      # label of an amount of a season keeps its placeholder of the tier.
      holidaysCount: t('.holidays_count'),
    }
  end

  # The holidays of the form (see PriceHolidays#holiday_choice)
  def holidays = @holidays ||= price.holiday_choice

  # The known holidays of the country, and any other that the price has
  def offered_holidays
    offered = Price::Holiday.offered
    Price::Holiday::KNOWN.select { |name, rule| offered.key?(name) || holidays.include?(rule) }
  end

  def holiday_errors
    price.errors.full_messages_for(:holidays)
  end
end
