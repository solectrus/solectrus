# The tiers of a price (#6250). A price has one tier or up to MAX_TIERS
# tiers, each with an amount per kWh and an optional label, like HT and NT.
# Tier 1 is the amount of the column `value`, which an older version reads
# alone. The amounts of tier 2 and up follow in `tier_amounts`. Tier 2 and up
# have time windows (see Price::Window), tier 1 is the rest of the day.
#
# Two prices can have tiers: the electricity price of the supplier and the
# grid fee. The grid fee is a layer on top of the electricity price, like the
# time-variable grid fee of section 14a EnWG, module 3. Its tier 1 is the
# standard grid fee, which the electricity price holds already. Each other
# tier adds its difference to tier 1, so a cheap tier lowers the price. The
# feed-in price keeps one tier.
module PriceTiers
  extend ActiveSupport::Concern

  # A limit of each price, from the summaries: each tier above 1 has an
  # aggregation of its own (see Sensor::SummaryTiers), whose enum value
  # cannot be removed again. Three tiers cover the HT and NT of a supplier,
  # and the three tiers of section 14a EnWG, module 3, in the layer of the
  # grid fee.
  MAX_TIERS = 3
  public_constant :MAX_TIERS

  # The tiers with time windows. Tier 1 is the rest of the day.
  TIERS = (2..MAX_TIERS)
  public_constant :TIERS

  # The prices that can have tiers, the electricity price first
  TIERED_NAMES = %w[electricity grid_fee].freeze
  public_constant :TIERED_NAMES

  included do
    validates :tier_amounts, absence: { unless: :tierable? }
    validate :validate_tier_amounts
    validate :validate_windows

    # A label without spaces around it, so the same name makes one row (see
    # Price::TierEnergy)
    normalizes :tier_labels, with: -> { it.map { |label| label.to_s.strip } }

    before_validation :drop_unused_tiers
    # First of all, so a build of the summaries does not write in between
    # (see Price::Invalidation.lock)
    before_save { Price::Invalidation.lock }
    before_destroy { Price::Invalidation.lock }
    after_save :tiers_changed
    after_destroy :tiers_changed

    # The prices with more than one tier
    scope :tiered, -> { where(name: TIERED_NAMES).where('cardinality(tier_amounts) > 0') }
  end

  class_methods do
    # The highest number of tiers of the prices of a name, 1 without tiers.
    # The SQL of the finance sensors reads the energy of these tiers only, so
    # a tariff without tiers keeps its queries. Read once per request or job.
    def tier_count_in_use(name)
      counts = Current.tier_count_in_use ||= where(name: TIERED_NAMES).group(:name).maximum('cardinality(tier_amounts)')
      counts[name.to_s].to_i + 1
    end

    def tiers_in_use? = TIERED_NAMES.any? { tier_count_in_use(it) > 1 }

    # The label of a tier from the labels of a price, or its number
    def tier_name_in(labels, tier)
      labels[tier - 1].presence || I18n.t('settings.tiers.tier', tier:)
    end
  end

  # Whether the price can have tiers
  def tierable? = name.in?(TIERED_NAMES)

  def tier_count = tier_amounts.size + 1

  def tiered? = tier_count > 1

  # The number of tiers that the form chose. Fewer tiers drop the amounts of
  # the others, which drops their windows and labels (see #drop_unused_tiers).
  def tier_count=(count)
    @chosen_tier_count = count.presence&.to_i&.clamp(1, MAX_TIERS)
  end

  # The number of tiers of the form: the choice, until it is saved
  def tier_count_choice = @chosen_tier_count || tier_count

  # The amount per kWh of a tier. Tier 1 can be nil as well, for example in a
  # form that is not filled in yet.
  def amount_of(tier)
    tier == 1 ? amount_per_kwh : tier_amounts[tier - 2]
  end

  def label_of(tier)
    tier_labels[tier - 1].presence
  end

  # The label of a tier, or its number
  def tier_name(tier) = self.class.tier_name_in(tier_labels, tier)

  def windows
    tier_windows.map { Price::Window.from_h(it) }
  end

  # Takes windows or hashes. A window without a time is none.
  def windows=(list)
    self.tier_windows =
      list.filter_map do |item|
        window = item.is_a?(Price::Window) ? item : Price::Window.from_h(item)
        window.to_h unless window.from.nil? && window.to.nil?
      end
  end

  def windows_of(tier)
    windows.select { it.tier == tier }
  end

  # The windows and the amounts of the seasons as the grids of the form (see
  # Price::TierSchedule)
  def tier_schedule
    Price::TierSchedule.from_windows(windows, seasons)
  end

  # The JSON of the form. A text that is no JSON keeps the windows and the
  # amounts of the seasons.
  def tier_schedule=(text)
    schedule = Price::TierSchedule.from_json(text)
    return unless schedule

    @overlapping_seasons = schedule.overlapping_months?
    self.windows = schedule.windows
    self.season_amounts = schedule.season_amounts
  end

  private

  # What Current holds of the prices and the summaries of the days of the price
  # depend on the change
  def tiers_changed
    Current.tier_count_in_use = nil
    Current.seasons_in_use = nil
    Current.dynamic_names = nil
    Current.reduction_in_use = nil
    Price::Invalidation.price_changed(self)
  end

  # The amounts, labels and windows of the tiers above the chosen number go.
  # The feed-in price keeps its amounts, so it fails to validate with tiers.
  def drop_unused_tiers
    self.tier_amounts = tier_amounts.first(tier_count_choice - 1)
    count = tierable? ? tier_count_choice : 1
    self.tier_labels = tier_labels.first(count)
    self.tier_labels = [] if tier_labels.all?(&:blank?)
    self.tier_windows = tier_windows.select { Price::Window.from_h(it).tier.to_i <= count }
  end

  # Each tier needs its amount. The error names its tier, so the form shows
  # it in the row of that tier. The form offers MAX_TIERS at most, so only a
  # request of another client can send more.
  def validate_tier_amounts
    errors.add(:tier_amounts, :too_long, count: MAX_TIERS) if tier_count > MAX_TIERS
    tier_amounts.each.with_index(2) do |amount, tier|
      if amount.nil?
        errors.add(:tier_amounts, :blank, tier:)
      elsif amount.negative?
        errors.add(:tier_amounts, :greater_than_or_equal_to, count: 0, tier:)
      end
    end
    # A chosen tier that has no amount at all keeps its windows otherwise
    ((tier_count + 1)..tier_count_choice).each { |tier| errors.add(:tier_amounts, :blank, tier:) } if tierable?
  end

  # Two seasons of the form with the same month overlap as well, also
  # without windows (see Price::TierSchedule#overlapping_months?)
  def validate_windows
    list = windows
    if list.any? { !it.valid? }
      errors.add(:tier_windows, :invalid)
    elsif @overlapping_seasons || list.combination(2).any? { |one, other| one.overlaps?(other) }
      errors.add(:tier_windows, :overlap)
    elsif (missing = (2..tier_count).reject { |tier| list.any? { it.tier == tier } }).any?
      errors.add(:tier_windows, :blank, tiers: missing.map { tier_name(it) }.to_sentence)
    end
  end
end
