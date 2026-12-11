# The home pages: power balance, house, heat pump, inverter and car. Which
# page shows a sensor is a property of the sensor (`home_pages` in its
# definition), so this module only collects the answers.
#
# Three questions read them. A controller asks "does my page show this
# sensor?" to reject a foreign name in the URL (see
# HomePageController#supported_sensor?), SensorPathHelper asks "which page
# shows this sensor?" to build a link, and the chart dropdown of a page asks
# "which sensors are mine?". A link can therefore not point at a page that
# sends the user away again.
#
# Three more questions are about the page itself. The settings can switch it
# off, the configuration can have nothing for it, and `available?` answers
# for the controller and for a link alike. A sponsorship can be what opens
# it, and `permitted?` answers that. `hours?` says whether the page offers
# the hours view. The insights combine all three: `shown?` tells whether a
# page that the user may open renders the sensor.
module Sensor::HomePage
  # What holds a page back: the setting that switches it off, the condition
  # of the configuration, and the feature a sponsorship opens it with. The
  # power balance is the start page and has none of them. A key is the prefix
  # of the route helper of the page, so SensorPathHelper can build a path from
  # it. The car page has no hours view, because its numbers come from full
  # days, no chart in its live view, because its sensors report far less
  # often, and no way forward into the outlook.
  PAGES = {
    balance: {},
    heatpump: {
      setting: :enable_heatpump,
      feature: :heatpump,
    },
    inverter: {
      setting: :enable_multi_inverter,
      feature: :multi_inverter,
    },
    house: {
      setting: :enable_custom_consumer,
      feature: :custom_consumer,
    },
    cars: {
      setting: :enable_car,
      # Without a car, the page and its menu items stay away
      configured: -> { Sensor::Cars.configured_numbers.any? },
      feature: :car,
      hours: false,
      live_chart: false,
      outlook: false,
    },
  }.freeze
  private_constant :PAGES

  class << self
    def all = PAGES.keys

    # The chart the start page shows first: the power balance, if a
    # sponsorship opens it. Else the current production, or the house
    # consumption at night, when there is no production to show.
    def balance_default_sensor
      if ApplicationPolicy.power_balance_chart?
        :power_balance
      else
        Sensor::Query::DayLight.active? ? :inverter_power : :house_power
      end
    end

    # Whether the settings switch this page on, and the configuration has
    # something for it.
    def available?(key)
      setting, configured = page(key).values_at(:setting, :configured)

      (setting.nil? || Setting.public_send(setting)) && (configured.nil? || configured.call)
    end

    # Whether the page offers the hours view. Without it, the page sends an
    # hours timeframe to today, and the timeframe select hides it.
    def hours?(key) = page(key).fetch(:hours, true)

    # Whether the timeframe navigation leads from today into the outlook
    def outlook?(key) = page(key).fetch(:outlook, true)

    # Whether the live view of the page has a chart. Without one, the address
    # of the live view has no sensor. A page that is no home page has its
    # chart: the navigation asks on every page.
    def live_chart?(key) = PAGES.dig(key, :live_chart) != false

    # The feature a sponsorship opens this page with, or nothing when the page
    # is free. The upsell of the page names it as well, see
    # DemoLink::Component.
    def feature(key) = page(key)[:feature]

    # Whether a sponsorship opens this page. The page renders an upsell in
    # place of its data without one, and its frames answer nothing (see
    # SponsoredFrame).
    def permitted?(key)
      feature(key).nil? || granted?
    end

    # Whether the update server opened the sponsor features. A page reads its
    # answer on its own and does not ask ApplicationPolicy, like every layer
    # that holds a sponsor feature back.
    def granted?
      UpdateCheck::Grant.active?
    end

    # Whether the page shows its data: the settings switch it on and a
    # sponsorship opens it
    def open?(key) = available?(key) && permitted?(key)

    # Whether a page that the settings switch on and the user may open
    # renders this sensor
    def shown?(sensor_name)
      all.any? { |key| open?(key) && accepts?(key, sensor_name) }
    end

    # The sensors of a page, in the order the installation lists them. The
    # menu of the page arranges them, see ChartDropdown::Logic.
    def sensor_names(key)
      page(key) # rejects a page that does not exist

      Sensor::Config.chart_sensors.filter_map do |sensor|
        sensor.name if sensor.home_pages.include?(key)
      end
    end

    # The page a link for this sensor has to point at. A sensor names its
    # pages in the order it prefers them, and a page the settings switched off
    # is skipped, because it would only redirect to the start page. If the
    # settings switched every page of the sensor off, the power balance takes
    # the sensor over, so a link cannot dead-end.
    def page_for(sensor_name) = target_page(pages_for(sensor_name))

    # Whether this page renders the sensor: it either lists the sensor, or it
    # is the page a link for the sensor points at. A name no sensor claims
    # gets no page, so a hand-edited URL still cannot pick one.
    def accepts?(key, sensor_name)
      pages = pages_for(sensor_name)
      return false if pages.empty?

      pages.include?(key) || target_page(pages) == key
    end

    private

    def target_page(pages) = pages.find { available?(it) } || :balance

    # What holds this page back, empty for the start page. An unknown key comes
    # from the code, never from a request, so it raises.
    def page(key)
      PAGES.fetch(key) { raise ArgumentError, "Unknown home page: #{key}" }
    end

    # A name a page never offers has no pages. A half of a combined chart is
    # such a name and still has to answer, so the lookup hands it to the chart
    # that offers it, see Sensor::Config#chart_sensor_by_name.
    def pages_for(sensor_name)
      Sensor::Config.chart_sensor_by_name[sensor_name]&.home_pages || []
    end
  end
end
