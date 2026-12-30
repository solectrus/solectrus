# == Schema Information
#
# Table name: prices
#
#  id                 :bigint           not null, primary key
#  amount_per_month   :decimal(8, 2)
#  dynamic            :boolean          default(FALSE), not null
#  holidays           :string           default([]), not null, is an Array
#  name               :string           not null
#  note               :string
#  origin             :string           default("user"), not null
#  reduction_per_year :decimal(8, 2)
#  season_amounts     :jsonb            not null
#  spot_factor        :decimal(6, 4)    default(1.0), not null
#  spot_sensor        :integer          default(0), not null
#  spot_surcharge     :decimal(8, 5)    default(0.0), not null
#  starts_at          :date             not null
#  tier_amounts       :decimal(8, 5)    default([]), not null, is an Array
#  tier_labels        :string           default([]), not null, is an Array
#  tier_windows       :jsonb            not null
#  value              :decimal(8, 5)
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#
# Indexes
#
#  index_prices_on_name_and_starts_at  (name,starts_at) UNIQUE
#
class Price < ApplicationRecord
  include Origin
  include PriceTiers
  include PriceHolidays
  include PriceSeasons
  include PriceDynamic

  # The database column is still called `value`. Renaming it would break older
  # SOLECTRUS versions that a user can roll back to, so the rename waits for a
  # release that no longer needs to be compatible with them.
  alias_attribute :amount_per_kwh, :value

  # A price starts from 2000 and at most two years ahead. A date outside is a
  # typo, like a year of six digits, which the date field of a browser takes.
  EARLIEST_START = Date.new(2000, 1, 1)
  private_constant :EARLIEST_START

  def self.latest_start = Date.current.advance(years: 2)

  validates :name, presence: true
  validates :starts_at, presence: true, uniqueness: { scope: :name }
  validates :starts_at,
            comparison: {
              greater_than_or_equal_to: EARLIEST_START,
              message: :too_early,
              allow_nil: true,
            }
  validates :starts_at,
            comparison: {
              less_than_or_equal_to: -> { latest_start },
              message: :too_far_ahead,
              allow_nil: true,
            }
  # A dynamic price has no amount of its own (see PriceDynamic)
  validates :amount_per_kwh, presence: { unless: -> { dynamic? || amount_optional? } }
  validates :amount_per_kwh,
            numericality: {
              greater_than_or_equal_to: 0,
              allow_nil: true,
            }
  # A base fee belongs to the grid connection, so only the electricity tariff
  # can carry one. It can be negative, like with a monthly credit of the
  # supplier that exceeds the fixed charges.
  validates :amount_per_month,
            numericality: {
              allow_nil: true,
            },
            absence: {
              unless: :electricity?,
            }

  # The flat reduction of the grid fee (section 14a EnWG, module 1). The grid
  # operator sets it for a year, so it belongs to the grid fee and not to the
  # tariff of the supplier. It lowers the base fee of each day of the year (see
  # BaseFee). Zero ends the reduction of an earlier entry.
  validates :reduction_per_year,
            numericality: {
              greater_than_or_equal_to: 0,
              less_than: 1_000_000,
              allow_nil: true,
            },
            absence: {
              unless: :grid_fee?,
            }

  # The grid fee is a layer of tiers on top of the electricity price (see
  # PriceTiers). Without an entry, the electricity price stands alone.
  enum :name, electricity: 'electricity', feed_in: 'feed_in', grid_fee: 'grid_fee'

  scope :list_for, ->(name) { where(name:).order(starts_at: :desc) }

  # The records in force on a date, newest first: the first one is the one that
  # applies.
  scope :in_force_on,
        ->(date) { where(starts_at: ..date).order(starts_at: :desc) }

  after_destroy :reprice_sessions
  after_save :reprice_sessions, if: :repricing_change?

  def self.seed!
    { electricity: 0.2545, feed_in: 0.0832 }.each do |name, amount|
      find_or_create_by!(name:, starts_at: Rails.configuration.x.installation_date) do |price|
        price.amount_per_kwh = amount
      end
    end
  end

  # Whether an entry of the grid fee has a flat reduction. Every SQL query of
  # the base fee asks, and without a reduction it stays as it is. Read once per
  # request or job.
  def self.reduction_in_use?
    Current.reduction_in_use = grid_fee.exists?(reduction_per_year: 0.01..) if Current.reduction_in_use.nil?
    Current.reduction_in_use
  end

  # A tariff always keeps at least one price, so its last one cannot go. The
  # grid fee is optional, so it can go entirely.
  def destroyable?
    persisted? && (grid_fee? || Price.where(name:).many?)
  end

  # The kind of the price, as its form offers it: fixed, time-variable or
  # dynamic. Only dynamic is a column of its own (see PriceDynamic). The number
  # of tiers tells fixed and time-variable apart (see PriceTiers).
  def kind
    if dynamic?
      :dynamic
    elsif tier_count_choice > 1
      :tiered
    else
      :fixed
    end
  end

  # The form sends the kind together with the number of tiers, so the kind
  # sets only whether the price is dynamic.
  def kind=(value)
    self.dynamic = value.to_s == 'dynamic'
  end

  # Get the price valid for a specific date, with the amount of its month
  # (see PriceSeasons). Nil for a dynamic price, whose amount changes every
  # quarter hour (see Price::Schedule).
  def self.at(name:, date:)
    amount, seasons = where(name:).in_force_on(date).pick(:amount_per_kwh, :season_amounts)
    seasons&.dig(date.month.to_s, 0)&.to_d || amount
  end

  private

  # An entry of the grid fee with a flat reduction needs no amount per kWh. Only
  # tiers need one.
  def amount_optional? = grid_fee? && reduction_per_year.present? && tier_count_choice == 1

  # A change of an amount or of the start changes the cost of the
  # sessions. A change of the windows changes their energy per tier, which
  # the build of the days finds again (see Price::Invalidation).
  def repricing_change?
    %w[value tier_amounts season_amounts starts_at dynamic spot_factor spot_surcharge spot_sensor].any? { saved_change_to_attribute?(it) }
  end

  # A wallbox session stores its cost from the prices of its day, so the
  # sessions get a new cost on each day whose price changes (see
  # ChargingSession.reprice). These are the days from the start of the price
  # to the start of the next price of its name, before and after the change.
  def reprice_sessions
    [[name, starts_at], [name_before_last_save, starts_at_before_last_save]].uniq.each do |price_name, start|
      ChargingSession.reprice(days_of(price_name, start)) if price_name && start
    end
  end

  # The days with the price of the given name that starts on the given date
  def days_of(price_name, start)
    next_start = Price.where(name: price_name, starts_at: start.next_day..).minimum(:starts_at)
    start..next_start&.prev_day
  end
end
