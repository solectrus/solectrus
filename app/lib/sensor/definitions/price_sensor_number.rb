module Sensor
  module Definitions
    # A sensor of the final price of a supplier with a number (see
    # PriceDynamic). The registry makes a definition for each number up to
    # MAX, like electricity_price_1. A dynamic price entry picks one of them or
    # the exchange price of PublicGrid (see Sensor::Definitions::PublicGridPrice).
    module PriceSensorNumber
      MAX = 5
      public_constant :MAX

      # The sensor of a role with a number, like :electricity_price_2
      def self.sensor_name(role, number) = :"#{role}_#{number}"

      def initialize(number)
        @number = number
        super()
      end

      attr_reader :number

      # The sensor without its number, for example :electricity_price
      def price_role
        self.class.name.demodulize.underscore.to_sym
      end

      def name
        @name ||= PriceSensorNumber.sensor_name(price_role, number)
      end

      def display_name(_format = :long)
        Setting.sensor_names[name].presence || "#{I18n.t("sensors.#{price_role}")} #{number}"
      end

      def description
        I18n.t("sensor_descriptions.#{price_role}")
      end
    end
  end
end
