# A dynamic price (#2150, #4947): an electricity price or a feed-in price
# whose amount changes every 15 minutes with the spot market. The amounts
# come from a price sensor in InfluxDB (see Price::SpotPrices), so a dynamic
# entry has no amount per kWh, no tiers and no seasons. Its amount is nil,
# never zero, because zero is a real spot price. An electricity price keeps
# its base fee, and the grid fee stays a layer on top (see PriceTiers).
#
# An entry reads the sensor number `spot_sensor`. Number 0 is the exchange
# price of PublicGrid, which every installation has (see
# Sensor::Definitions::PublicGridPrice).
# The numbers 1 to 5 are the configured sensors of its name with the final
# price of a supplier (see Sensor::Definitions::PriceSensorNumber). So the
# past can read the exchange price, and the future the price of the supplier.
#
# The rate of a quarter hour is the spot price times `spot_factor` plus
# `spot_surcharge`. Only the net exchange price takes them: a factor of 1.19
# adds the VAT, the surcharge holds the other parts of the price per kWh,
# gross. A feed-in price can take a negative surcharge, like the fee of a
# direct marketer. The price of a supplier is the final price already, so its
# entry keeps a factor of 1 and a surcharge of 0. The summaries store the
# money at the spot price alone, so a new factor or surcharge needs no build
# (see Price::SpotTerms).
#
# The summaries store the money of a dynamic day, because a day has 96
# prices (see Sensor::SummaryDynamic).
module PriceDynamic
  extend ActiveSupport::Concern

  # The price sensor of each name that can be dynamic, without its number
  SENSORS = { 'electricity' => :electricity_price, 'feed_in' => :feed_in_price }.freeze
  public_constant :SENSORS

  # The sensor number of the exchange price of PublicGrid
  PUBLIC_GRID_SENSOR = 0
  public_constant :PUBLIC_GRID_SENSOR

  # The range of the factor of a spot price
  SPOT_FACTORS = (0.5..2)
  public_constant :SPOT_FACTORS

  # The largest surcharge per kWh, either way. Only the exchange price takes
  # one, and it is in euros, so the limit holds for every installation. It
  # catches a surcharge typed in cents, like 20 for 0.20.
  MAX_SPOT_SURCHARGE = 1
  public_constant :MAX_SPOT_SURCHARGE

  included do
    validates :dynamic, absence: { unless: :dynamicable? }
    validate :validate_price_sensor, if: :dynamic_entry?

    # The form disables the fields of the other kind, so the record holds
    # their saved values, which are valid. They go only on save, so a failed
    # save gives the form back what it had, and a switch to the other kind
    # finds its values again.
    before_save :drop_fixed_amounts, if: :dynamic_entry?
    before_save :drop_spot_terms, unless: :dynamic_entry?
    before_save :reset_spot_terms, if: -> { dynamic_entry? && !public_grid_price? }

    # The factor holds the VAT and a percentage of the supplier, or a share
    # of the market value. The range catches a percentage typed as such,
    # like 19 or 0.19 for 1.19. It holds for every currency.
    validates :spot_factor, numericality: { in: SPOT_FACTORS }
    validates :spot_sensor, numericality: { only_integer: true, in: PUBLIC_GRID_SENSOR..Sensor::Definitions::PriceSensorNumber::MAX }
    # The surcharge of an electricity price holds its fees and levies, never
    # a credit. A feed-in price takes a negative one for a fee.
    validates :spot_surcharge, numericality: { in: -MAX_SPOT_SURCHARGE..MAX_SPOT_SURCHARGE }
    validates :spot_surcharge, numericality: { greater_than_or_equal_to: 0 }, if: -> { name == 'electricity' }
  end

  class_methods do
    # The names with a dynamic entry, like ['electricity']. The build of the
    # summaries and the SQL of the finance sensors read the money of a
    # dynamic day only while a price of its name is dynamic, so the queries
    # of a fixed tariff stay as they were. Read once per request or job.
    def dynamic_names
      Current.dynamic_names ||= where(dynamic: true).distinct.pluck(:name)
    end

    def dynamic_in_use?(name = nil)
      name ? dynamic_names.include?(name.to_s) : dynamic_names.any?
    end

    # A dynamic entry never has an amount (see #drop_fixed_amounts). An older
    # version knows no dynamic entry and saves an amount into it. That amount
    # is the last input of the user, so the entry becomes a fixed one. The save
    # deletes the summaries of its days and prices its sessions again, like
    # any switch of the kind. Runs on each start, so it must not stop the boot.
    def adopt_rollback_amounts!
      where(dynamic: true).where.not(amount_per_kwh: nil).find_each do |price|
        next if price.update(dynamic: false)

        Rails.logger.warn "Price #{price.id} keeps its dynamic kind: #{price.errors.full_messages.to_sentence}"
      rescue ActiveRecord::ActiveRecordError => e
        Rails.logger.warn "Price #{price.id} keeps its dynamic kind: #{e.message}"
      end
    end

    # The sensor of the spot prices of a name with its number, like
    # :electricity_price_2, or :public_grid_price for number 0
    def price_sensor_of(name, number)
      return :public_grid_price if number == PUBLIC_GRID_SENSOR

      Sensor::Definitions::PriceSensorNumber.sensor_name(SENSORS[name.to_s], number)
    end

    # { number => sensor } of the price of PublicGrid and of the configured
    # sensors of the spot prices of a name
    def price_sensors(name)
      (PUBLIC_GRID_SENSOR..Sensor::Definitions::PriceSensorNumber::MAX).index_with { price_sensor_of(name, it) }.select { |_, sensor| Sensor::Config.configured?(sensor) }
    end
  end

  # Whether the price can be dynamic
  def dynamicable? = name.in?(SENSORS.keys)

  # Whether the entry is a dynamic one of a price that can be dynamic
  def dynamic_entry? = dynamic? && dynamicable?

  # The sensor of the spot prices of this price
  def price_sensor
    self.class.price_sensor_of(name, spot_sensor) if dynamicable?
  end

  # Whether this price reads the exchange price of PublicGrid
  def public_grid_price? = dynamicable? && spot_sensor == PUBLIC_GRID_SENSOR

  private

  # A fixed price takes no part of a spot price
  def drop_spot_terms
    reset_spot_terms
    self.spot_sensor = PUBLIC_GRID_SENSOR
  end

  # The price of a supplier applies as it is
  def reset_spot_terms
    self.spot_factor = 1
    self.spot_surcharge = 0
  end

  # The holidays go with the tiers (see PriceHolidays)
  def drop_fixed_amounts
    self.amount_per_kwh = nil
    self.tier_count = nil
    self.tier_amounts = []
    self.tier_labels = []
    self.tier_windows = []
    self.season_amounts = {}
    self.holidays = []
  end

  # The days before the collector started get no cost, which the form says.
  # Without the sensor, no day gets one. PublicGrid has no variable, it is
  # there for the currency EUR alone (see Sensor::Config). The select of the
  # sensor shows the error.
  def validate_price_sensor
    return if Sensor::Config.configured?(price_sensor)
    return errors.add(:spot_sensor, :public_grid_currency) if public_grid_price?

    errors.add(:spot_sensor, :price_sensor, sensor: "INFLUX_SENSOR_#{price_sensor.upcase}")
  end
end
