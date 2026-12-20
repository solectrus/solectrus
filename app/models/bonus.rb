# A bonus of the electricity supplier, which the user enters with its amount, its
# period and its kind, the category (see docs/tariffs.md):
#
# - The bonus of a consumer takes the same amount off each kWh of grid energy of
#   this consumer in the period (see Bonus::Daily for the sensors,
#   Bonus::SessionDiscount for the charges of a car).
# - The bonus of the contract, like one for new customers, does not follow the
#   energy. It lowers the base fee of each day in the period (see BaseFee).
#
# A bonus is no payment (see Payment): it changes the costs of the days in its
# period, like a price.
# == Schema Information
#
# Table name: bonuses
#
#  id           :bigint           not null, primary key
#  amount       :decimal(10, 2)   not null
#  category     :string           not null
#  note         :string
#  origin       :string           default("user"), not null
#  period_end   :date             not null
#  period_start :date             not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  car_id       :integer
#
# Indexes
#
#  index_bonuses_on_car_id  (car_id)
#
# Foreign Keys
#
#  fk_rails_...  (car_id => cars.id)
#
class Bonus < ApplicationRecord
  include Origin

  belongs_to :car, optional: true, inverse_of: :bonuses

  # The sensor with the grid energy that shares the bonus of a consumer out, by
  # category
  ENERGY_SENSORS = {
    car: :wallbox_power_grid,
    heatpump: :heatpump_power_grid,
    battery: :battery_charging_power_grid,
  }.freeze
  public_constant :ENERGY_SENSORS

  CATEGORIES = [*ENERGY_SENSORS.keys.map(&:to_s), 'contract'].freeze
  public_constant :CATEGORIES

  # The usual period: a supplier settles the bonus of a consumer each month, and
  # most bonuses of a contract are for the first year
  CONSUMER_MONTHS = 1
  CONTRACT_MONTHS = 12
  public_constant :CONSUMER_MONTHS, :CONTRACT_MONTHS

  enum :category, CATEGORIES.index_with(&:itself), prefix: :for, validate: true

  # The list filters by the start and groups by its year (see ListFilter and
  # Ui::YearGroups)
  alias_attribute :date, :period_start

  scope :ordered, -> { order(period_start: :desc, id: :desc) }
  scope :for_consumers, -> { where.not(category: 'contract') }

  # The bonuses whose period has a day of the given dates
  scope :overlapping, ->(dates) { where(period_start: ..dates.end, period_end: dates.begin..) }

  normalizes :note, with: -> { it.strip.presence }

  validates :amount, presence: true, numericality: { greater_than: 0, less_than: 100_000_000 }
  validates :assignment, presence: true
  validates :assignment, inclusion: { in: ->(_) { assignments }, allow_blank: true }, if: -> { category_changed? || car_id_changed? }
  # A period can start with the month of the installation, before its day, but
  # it needs a day with data, so it ends on the day of the installation or later.
  # The amount of a consumer needs its grid energy, so its period must be over.
  validates :period_start, comparison: { greater_than_or_equal_to: ->(_) { Rails.configuration.x.installation_date.beginning_of_month }, message: :too_early, allow_nil: true }, if: :period_start_changed?
  validates :period_start, comparison: { less_than_or_equal_to: ->(_) { Date.current }, message: :in_future, allow_nil: true }, if: :period_start_changed?
  validates :period_start, :period_end, presence: true
  validates :period_end, comparison: { greater_than_or_equal_to: :period_start, message: :before_start, allow_nil: true }, if: :period_start
  validates :period_end, comparison: { greater_than_or_equal_to: ->(_) { Rails.configuration.x.installation_date }, message: :too_early, allow_nil: true }, if: :period_end_changed?
  validates :period_end, comparison: { less_than: ->(_) { Date.current }, message: :not_over, allow_nil: true, unless: :for_contract? }, if: -> { period_end_changed? || category_changed? }
  validate :car_in_use, if: -> { period && car }

  # A build of the summaries writes charging sessions, so the change of their
  # cost and the build wait for each other (see Price::Invalidation.lock)
  before_save { Price::Invalidation.lock }
  before_destroy { Price::Invalidation.lock }
  after_destroy :costs_changed
  after_save :costs_changed

  # Whether there is a bonus of a consumer. Every SQL query of the finance
  # sensors asks, and without a bonus it stays as it is.
  def self.in_use? = consumers_in_use.any?

  # The consumers with a bonus, like :car
  def self.consumers_in_use = (categories_in_use - ['contract']).map(&:to_sym)

  # Alike for a bonus of the contract, which the base fee asks for
  def self.contract_in_use? = categories_in_use.include?('contract')

  def self.categories_in_use = Current.bonus_categories ||= distinct.pluck(:category)
  private_class_method :categories_in_use

  # The sensors with the amount of the bonuses that there are
  def self.sensor_names
    [*(%i[grid_bonus wallbox_bonus heatpump_bonus] if in_use?), *(:contract_bonus if contract_in_use?)]
  end

  # Whether a bonus of a consumer has a day of the dates in its period
  def self.any_in?(dates) = in_use? && for_consumers.overlapping(dates).exists?

  # The dates, with the whole period of each bonus of a consumer that they touch. It
  # counts only with a summary for each day of its period (see Bonus::Daily), so
  # a figure over the dates needs these days as well. A page that shows the
  # bonus of one consumer alone names its bonuses.
  def self.days_to_build(dates, bonuses: for_consumers)
    return dates unless in_use?

    first, last = bonuses.overlapping(dates).pick(arel_table[:period_start].minimum, arel_table[:period_end].maximum)
    return dates unless first

    first = [first, Rails.configuration.x.installation_date].max
    [dates.begin, first].min..[dates.end, last].max
  end

  # What the form offers: the contract, which a new bonus starts out with, and
  # each consumer of the installation.
  # Only the pages of the grid shares need a sponsorship, so this does not ask
  # for their permission.
  def self.assignments
    consumers = ENERGY_SENSORS.select { |_, sensor_name| Sensor::Config.exists?(sensor_name, check_policy: false) }.keys
    ['contract', *consumers.flat_map { it == :car ? car_assignments : it.to_s }]
  end

  # { category => [assignment, ...] }, with one for each car
  def self.assignments_by_category = assignments.group_by { it.split('_').first }

  # A wallbox without a configured car is a consumer as well
  def self.car_assignments = Car.configured.map { "car_#{it.id}" }.presence || ['car']
  private_class_method :car_assignments

  # The days of the bonus, nil while the form leaves one end open
  def period = (period_start..period_end if period_start && period_end)

  # The list then names the months and not the days
  def whole_months? = period_start == period_start.beginning_of_month && period_end == period_end.end_of_month

  # The category as one value for the form, with the number of the car
  def assignment = [category, car_id].compact.join('_').presence

  def assignment=(value)
    self.category, self.car_id = value.to_s.split('_')
  end

  # The name of the category, with the one of the car while there are several
  def assignment_name
    name = self.class.human_enum_name(:category, category)
    for_car? && car && Car.configured.many? ? "#{name} (#{car.display_name})" : name
  end

  private

  def car_in_use
    errors.add(:period_start, :inactive) unless car.active_during?(period)
  end

  # The wallbox sessions store their cost, so those of the period get a new one,
  # before and after a change. The sensors calculate theirs on each query.
  def costs_changed
    Current.bonus_categories = nil
    return if [category, category_before_last_save].exclude?('car')

    before = (period_start_before_last_save..period_end_before_last_save if period_start_before_last_save)
    [period, before].compact.uniq.each { ChargingSession.reprice(it) }
  end
end
