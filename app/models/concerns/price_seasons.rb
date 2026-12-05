# The amounts of a price with tiers in some months of the year (#6250), like
# the winter price of a supplier. A season of the form (see
# Price::TierSchedule) can have amounts of its own, besides its time windows.
# Each of its months stores the amount of each tier, nil where the amount of
# the price applies:
#
#   { "11" => [0.34, nil], "12" => [0.34, nil] }
#
# The money is a calculation at the time of the query, so a change of these
# amounts keeps the summaries. A price of one tier has no seasons, as its
# form has none.
module PriceSeasons
  extend ActiveSupport::Concern

  MONTHS = (1..12).map(&:to_s).freeze
  private_constant :MONTHS

  included do
    validate :validate_season_amounts

    # After PriceTiers#drop_unused_tiers, which decides the number of tiers
    before_validation :drop_unused_season_amounts
  end

  class_methods do
    # Whether a price has amounts of its own in some months. The SQL of the
    # finance sensors then reads the amounts by month, otherwise it stays as
    # it was. Read once per request or job.
    def seasons_in_use?
      Current.seasons_in_use = where.not(season_amounts: {}).exists? if Current.seasons_in_use.nil?
      Current.seasons_in_use
    end
  end

  # The amounts of the tiers in a month: [tier 1, tier 2, ...]
  def amounts_in(month)
    own = season_amounts[month.to_s] || []
    (1..tier_count).map { |tier| own[tier - 1]&.to_d || amount_of(tier) }
  end

  # The months with amounts of their own, each group with the same amounts:
  # [[[11, 12, 1], [0.34, nil]], ...]
  def seasons
    season_amounts.group_by { |_, amounts| amounts }.map { |amounts, months| [months.map { it.first.to_i }.sort, amounts] }
  end

  private

  # Fewer tiers drop the amounts of the others. A month without an amount
  # of its own goes.
  def drop_unused_season_amounts
    count = tierable? ? tier_count_choice : 1
    return self.season_amounts = {} if count == 1 || !season_amounts.is_a?(Hash)

    self.season_amounts =
      season_amounts.to_h do |month, amounts|
        [month, Array(amounts).first(count).reverse.drop_while(&:nil?).reverse]
      end.compact_blank
  end

  def validate_season_amounts
    valid = season_amounts.is_a?(Hash) && season_amounts.all? { |month, amounts| month.in?(MONTHS) && valid_amounts?(amounts) }
    errors.add(:season_amounts, :invalid) unless valid
  end

  def valid_amounts?(amounts)
    amounts.is_a?(Array) && amounts.all? { it.nil? || (it.is_a?(Numeric) && !it.negative?) }
  end
end
