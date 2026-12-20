# The settings group by what they set up: the PV system, the tariffs, the
# sensors, the cars, the access for AI agents and the system. The desktop
# lists the sections at the side of each page (see layouts/settings), a phone
# on a page of their own. A section with several pages shows them below it on
# the desktop and one level down on a phone.
module SettingsNavigation
  extend ActiveSupport::Concern

  included do
    # A layout here replaces the one of turbo-rails, so a request of a frame
    # names its minimal layout itself
    layout -> { turbo_frame_request? ? 'turbo_rails/frame' : 'settings' }

    helper_method def nav_items
      @nav_items ||= [
        {
          name: t('settings.plant.name'),
          href: edit_settings_plant_path,
          icon: 'solar-panel',
          current: controller_name.in?(%w[plants cash_flows]),
          pages: :plant_nav_items,
        },
        # A phone opens the list of the tariffs, the desktop the first one
        {
          name: t('settings.tariffs.name'),
          href: settings_tariffs_path,
          desktop_href: tariff_nav_items.first[:href],
          icon: 'file-invoice',
          current: controller_name.in?(%w[tariffs prices bonuses]),
          pages: :tariff_nav_items,
        },
        # The sensors, the access for AI agents and the system form a group of
        # their own (see nav_groups). A phone opens the list of the sensor groups,
        # the desktop the first one.
        {
          name: t('settings.sensors.name'),
          href: settings_sensors_path,
          desktop_href: section_settings_sensors_path('generators'),
          icon: 'sliders',
          current: controller_name == 'sensors',
          pages: :sensor_sections,
          technical: true,
        },
        (if heatpump_settings?
           {
             name: t('settings.heatpump.name'),
             href: edit_settings_heatpump_path,
             icon: 'fan',
             current: controller_name.in?(%w[heatpumps heatpump_payments]),
             pages: :heatpump_nav_items,
           }
         end),
        (if Sensor::HomePage.available?(:cars)
           {
             name: t('settings.cars.name'),
             href: settings_cars_path,
             icon: 'car',
             current: controller_name.in?(%w[cars places car_payments]),
             pages: :car_nav_items,
           }
         end),
        *system_nav_items,
      ].compact.map { nav_item(it) }
    end

    # The sections in two groups: what the settings set up first, then the
    # sensors, the access for AI agents and the system
    helper_method def nav_groups = nav_items.partition { !it[:technical] }

    # The pages of the PV system: its data, and its cash flows for the
    # amortization
    helper_method def plant_nav_items
      [
        { name: t('settings.plant.data'), title: t('settings.titles.plant_data'), href: edit_settings_plant_path, icon: 'solar-panel' },
        { name: t('settings.cash_flows.name'), title: t('settings.titles.cash_flows'), href: settings_cash_flows_path, icon: 'piggy-bank' },
      ]
    end

    # The pages of the tariffs: the price of the grid, the time-variable grid
    # fee as an optional layer on it (see PriceTiers), the price of the
    # feed-in, and the bonuses of the supplier (see Bonus)
    helper_method def tariff_nav_items
      [
        { name: Price.human_enum_name(:name, :electricity), title: t('settings.titles.electricity'), href: settings_prices_path(name: 'electricity'), icon: 'bolt' },
        { name: Price.human_enum_name(:name, :grid_fee), title: t('settings.titles.grid_fee'), href: settings_prices_path(name: 'grid_fee'), icon: 'plug' },
        { name: Price.human_enum_name(:name, :feed_in), title: t('settings.titles.feed_in'), href: settings_prices_path(name: 'feed_in'), icon: 'hand-holding-dollar' },
        { name: t('settings.bonuses.name'), title: t('settings.titles.bonuses'), href: settings_bonuses_path, icon: 'gift' },
      ]
    end

    # The pages of the heat pump: the fossil heating that it compares with,
    # and its payments
    helper_method def heatpump_nav_items
      [
        { name: t('settings.heatpump.heating_tab'), title: t('settings.titles.heatpump_heating'), href: edit_settings_heatpump_path, icon: 'fire-flame-curved' },
        { name: t('settings.heatpump_payments.name'), title: t('settings.titles.heatpump_payments'), href: settings_heatpump_payments_path, icon: 'hand-holding-dollar' },
      ]
    end

    # The side navigation of the cars: their names, their payments when the
    # comparison has fuel prices (see Car::Comparison.available?), and their
    # places when the cars have a location. Each page has a URL of its own.
    helper_method def car_nav_items
      items = [
        { name: t('settings.cars.vehicles'), title: t('settings.titles.vehicles'), href: settings_cars_path },
        ({ name: t('settings.car_payments.name'), title: t('settings.titles.car_payments'), href: settings_car_payments_path } if Car::Comparison.available?),
      ].compact
      # Without a sponsorship the places show the upsell (see
      # Settings::PlacesController)
      return items unless Sensor::Cars.configured_numbers.any? { Sensor::Cars.located?(it, check_policy: false) }

      items + [{ name: t('settings.places.name'), title: t('settings.titles.places'), href: settings_places_path }]
    end
  end

  private

  # A section without a rule of its own is current on its page. Only the
  # current section loads its pages, by the name of their method.
  def nav_item(item)
    pages = item.delete(:pages)
    item = item.reverse_merge(current: helpers.current_page?(item[:href]))
    item[:current] && pages ? item.merge(items: __send__(pages)) : item
  end

  # The last sections, which set up the app itself: the access for AI agents
  # and the system
  def system_nav_items
    [
      { name: t('settings.ai.name'), href: edit_settings_ai_path, icon: 'robot', technical: true },
      { name: t('settings.system.name'), href: edit_settings_system_path, icon: 'gear', technical: true },
    ]
  end

  # The settings of the heat pump (see Heatpump::Comparison.settings?). The
  # page and the navigation ask both, so the fuel prices load once.
  def heatpump_settings?
    return @heatpump_settings if defined?(@heatpump_settings)

    @heatpump_settings = Heatpump::Comparison.settings?
  end

  # A page of the heat pump settings without them goes to the settings
  def heatpump_settings_required! = (redirect_to(settings_path) unless heatpump_settings?)
end
