module MainNavigation # rubocop:disable Metrics/ModuleLength
  extend ActiveSupport::Concern

  included do # rubocop:disable Metrics/BlockLength
    private

    helper_method def desktop_primary_items
      [
        root_item,
        (inverter_item if Setting.enable_multi_inverter),
        (forecast_item if forecast_enabled?),
        (house_item if Setting.enable_custom_consumer),
        (heatpump_item if Setting.enable_heatpump),
        (car_item if Sensor::HomePage.available?(:cars)),
        essentials_item,
        top10_item,
        amortization_item,
      ].compact
    end

    helper_method def all_mobile_items
      @all_mobile_items ||= build_mobile_items
    end

    # First the views of the energy, in the order of their importance. All but
    # the forecast share the timeframe, which looks ahead instead. Then the
    # other pages. A phone shows the first of them in its tab bar, the primary
    # items, and lists the rest, the secondary items, in the page More.
    def build_mobile_items
      views = [
        root_item,
        (house_item if Setting.enable_custom_consumer),
        (heatpump_item if Setting.enable_heatpump),
        (car_item if Sensor::HomePage.available?(:cars)),
        (inverter_item if Setting.enable_multi_inverter),
        (forecast_item if forecast_enabled?),
      ].compact.map { it.merge(view: true) }

      views + [
        essentials_item,
        top10_item,
        amortization_item,
      ].compact
    end

    # The items that do not fit into the tab bar of a phone. A view among
    # them stays a view: it shows no title bar, and the tab More marks it.
    helper_method def secondary_items
      @secondary_items ||= all_mobile_items.drop(Nav::Bottom::Component::MAX_BAR_ITEMS)
    end

    # The pages of the page More with a title bar on a phone: the secondary
    # items but the views, the appearance and the notifications. A secondary
    # item stands on its own, like a tab, so only the appearance and the
    # notifications lead `back` to More. The settings have a title bar of
    # their own.
    helper_method def more_child_items
      @more_child_items ||= [
        *secondary_items.reject { it[:view] },
        appearance_item.merge(back: true),
        notifications_item&.merge(back: true),
      ].compact
    end

    # The item of the current page, if the page is one of them
    helper_method def more_child_item
      more_child_items.find { it[:current] }
    end

    # The tab More stands for the page More, for the secondary items and for
    # each page below it
    helper_method def more_current?
      helpers.controller.is_a?(MoreController) ||
        secondary_items.any? { it[:current] } || more_child_item.present? ||
        helpers.controller_namespace == 'settings'
    end

    # The logo of the page More, which is the brand of the app
    helper_method def more_logo
      helpers.vite_asset_path('images/logo-full.svg')
    end

    def forecast_enabled?
      return @forecast_enabled if defined?(@forecast_enabled)

      @forecast_enabled =
        Setting.enable_forecast &&
          Sensor::Config.exists?(:inverter_power_forecast)
    end

    helper_method def desktop_secondary_items
      @desktop_secondary_items ||=
        [
          *cars_group,
          helios_item,
          settings_item,
          registration_item,
          notifications_item,
          locale_switcher_item,
          ___,
          expand_item,
          compress_item,
          ___,
          about_item,
          ___,
          session_item,
        ].compact
    end

    # The components that show this count get it from here. They never ask the
    # database themselves.
    helper_method def unread_notifications_count
      notification_stats.last
    end

    # Up to five places on a page ask for the stats, so the request reads the
    # cache once and keeps the answer. An action that changes notifications
    # must do so before the first read. The views read only when they render.
    def notification_stats
      @notification_stats ||= Notification.stats
    end

    # The tab More of a phone carries a dot while HELIOS needs the user. The
    # menu of the desktop has asked HELIOS already.
    helper_method def helios_dot?
      desktop_secondary_items.any? { it[:dot] }
    end

    def ___
      { name: '-' }
    end

    def locale_switcher_item
      { component: LocaleSelector::Component }
    end

    def root_item
      {
        name: t('layout.balance'),
        href: balance_home_path(**root_params),
        current: helpers.controller_namespace == 'balance',
        data: {
          controller: 'tooltip force-reload',
          action: 'click->force-reload#perform',
        },
      }
    end

    # From another view, the start page keeps the timeframe but shows its own
    # default chart, because the view has shown the details already. From the
    # start page itself and from the other pages, the link leads to the start.
    def root_params
      namespace = helpers.controller_namespace
      return {} if namespace == 'balance' || Sensor::HomePage.all.exclude?(namespace.to_sym)

      { sensor_name: Sensor::HomePage.balance_default_sensor, timeframe: computed_timeframe }
    end

    def inverter_item
      {
        name: t('layout.inverter'),
        icon: 'solar-panel',
        icon_only: true,
        href: inverter_home_path(sensor_name: 'inverter_power', timeframe: computed_timeframe),
        current: helpers.controller_namespace == 'inverter',
      }
    end

    def house_item
      {
        name: t('layout.house'),
        icon: 'house-crack',
        icon_only: true,
        href: house_home_path(sensor_name: 'house_power', timeframe: computed_timeframe),
        current: helpers.controller_namespace == 'house',
      }
    end

    def heatpump_item
      {
        name: t('layout.heatpump'),
        icon: 'fan',
        icon_only: true,
        href:
          heatpump_home_path(sensor_name: 'heatpump_heating_power', timeframe: computed_timeframe),
        current: helpers.controller_namespace == 'heatpump',
      }
    end

    # A period of the car page without charts, the live view and a day, has
    # no sensor in its address (see Car::Section.charts?)
    def car_item
      timeframe = computed_timeframe
      charts = timeframe.is_a?(Timeframe) && Car::Section.charts?(timeframe)

      {
        name: t('layout.car'),
        icon: 'car',
        icon_only: true,
        href:
          cars_home_path(sensor_name: (car_sensor_name if charts), timeframe:, car: nil),
        current: helpers.controller_namespace == 'cars',
      }
    end

    # From the wallbox on the start page, the car page shows the chart of the
    # charging, so the topic stays. Else the first chart of each column.
    def car_sensor_name
      'car_charging' if helpers.controller_namespace == 'balance' && params[:sensor_name] == 'wallbox_power'
    end

    # The data of the menu stands apart from the configuration below it
    def cars_group
      items = car_items
      [*items, ___] if items.any?
    end

    # The items of the menu for the pages of the cars, apart from the views,
    # and only with a car (see Sensor::HomePage.open?). Each link starts
    # without the car and the kind of the current page. The page More lists
    # none of them: a phone opens them from the car page.
    #
    # A visitor sees the charging sessions without the open tasks and the
    # forms. The link starts in the timeframe of the views, or in the whole
    # time from the live view. Without fuel prices, there is no comparison
    # (see Car::Comparison.available?).
    def car_items
      return [] unless Sensor::HomePage.open?(:cars)

      timeframe = computed_timeframe
      timeframe = 'all' if timeframe.nil? || timeframe.try(:now?)

      [
        {
          name: t('layout.charging_sessions'),
          icon: 'charging-station',
          href: cars_charging_sessions_path(car: nil, kind: nil, timeframe:),
          current: helpers.controller.is_a?(Cars::ChargingSessionsController),
        },
        (if Car::Comparison.available?
           {
             name: t('layout.car_comparison'),
             icon: 'scale-unbalanced',
             href: cars_savings_path(car: nil, timeframe: nil),
             current: helpers.controller.is_a?(Cars::SavingsController),
           }
         end),
      ].compact
    end

    def amortization_item
      # Shown to everyone (not just admins) so the feature is discoverable;
      # non-admins land on a hint to log in when the calculation isn't public.
      return unless AmortizationVisibility.enabled?

      {
        name: t('layout.amortization'),
        icon: 'sack-dollar',
        icon_only: true,
        href: amortization_path,
        current: helpers.controller_namespace == 'amortization',
      }
    end

    def essentials_item
      {
        name: t('layout.essentials'),
        icon: 'grip',
        icon_only: true,
        href: essentials_path,
        current: helpers.controller.is_a?(EssentialsController),
      }
    end

    def top10_item
      {
        name: t('layout.top10'),
        icon: 'trophy',
        icon_only: true,
        href:
          top10_path(
            sensor_name:
              if helpers.respond_to?(:sensor_name) &&
                   helpers.sensor_name.in?(
                     Sensor::Config.top10_sensors.map(&:name),
                   )
                helpers.sensor_name
              else
                'inverter_power'
              end,
            period: corresponding_top10_period,
            sort: 'desc',
            calc: 'sum',
          ),
        current: helpers.controller.is_a?(Top10Controller),
      }
    end

    def forecast_item
      {
        name: t('layout.forecast'),
        icon: 'wand-magic-sparkles',
        icon_only: true,
        href: forecast_path,
        current: helpers.controller_namespace == 'forecast',
      }
    end

    def computed_timeframe
      if helpers.controller_namespace == 'forecast'
        'day'
      elsif helpers.respond_to?(:timeframe)
        helpers.timeframe
      end
    end

    def corresponding_top10_period
      return 'day' unless helpers.respond_to?(:timeframe)

      case helpers.timeframe&.id
      when :week, :month, :year
        helpers.timeframe.id
      else
        :day
      end
    end

    def about_item
      {
        name: t('layout.about'),
        href:
          SolectrusLink.url(
            'https://solectrus.de',
            campaign: 'main-nav',
            content: 'about',
          ),
        icon: 'circle-info',
      }
    end

    def registration_item
      return unless helpers.admin?

      {
        name:
          (
            if UpdateCheck.prompt?
              t('layout.registration_and_sponsoring')
            else
              t('layout.registration')
            end
          ),
        href: registration_path,
        icon: 'id-card',
        data: {
          turbo: 'false',
        },
      }
    end

    def notifications_item
      any, unread_count = notification_stats
      return unless any

      {
        name: t('layout.notifications'),
        href: notifications_path,
        icon: 'message',
        current: helpers.controller.is_a?(NotificationsController),
        badge_count: unread_count,
        badge_data: { notification_badge: true },
      }
    end

    def expand_item
      {
        name: t('layout.fullscreen_on'),
        icon: 'expand',
        data: {
          'fullscreen-btn' => 'on',
          :action => 'click->fullscreen#on',
        },
      }
    end

    def compress_item
      {
        name: t('layout.fullscreen_off'),
        icon: 'compress',
        data: {
          'fullscreen-btn' => 'off',
          :action => 'click->fullscreen#off',
        },
      }
    end

    # Without HELIOS, the item leads the admin to its installation (see
    # HeliosController). A visitor cannot install it.
    def helios_item
      return unless HeliosCheck.available? || admin?

      {
        name: t('layout.helios'),
        icon: 'sun',
        # Absolute, so the item opens in a new tab like a link to another site
        href: helios_url,
        dot: HeliosCheck.action_required?,
      }
    end

    # The language, the theme, the colors and fullscreen on a phone, for every
    # visitor. The desktop has them in its menu.
    def appearance_item
      {
        name: t('layout.appearance'),
        icon: 'swatchbook',
        href: appearance_path,
        current: helpers.current_page?(appearance_path),
      }
    end

    def settings_item
      {
        name: t('layout.settings'),
        icon: 'gear',
        href: edit_settings_plant_path,
        current: helpers.controller_namespace == 'settings',
      }
    end

    def session_item
      if helpers.admin?
        {
          name: t('layout.logout'),
          icon: 'arrow-right-from-bracket',
          href: session_path(return_to: logout_return_to),
          # Permanent frames (the live stats) can hold admin-only content, the
          # location of a car for example. So the logout drops them, and the
          # "advance" visit renders the page anew instead of morphing it.
          data: {
            'turbo-method': :delete,
            'turbo-action': :advance,
            controller: 'force-reload',
            action: 'click->force-reload#perform',
          },
        }
      else
        {
          name: t('layout.login'),
          icon: 'arrow-right-to-bracket',
          href: new_session_path,
        }
      end
    end

    # Return to the current page after logout - unless it requires admin, in
    # which case the now non-admin user would only hit a 403 there. Fall back
    # to the homepage (via a blank return_to) for those pages.
    def logout_return_to
      return if admin_only_page?

      request.fullpath
    end

    # True when `admin_required!` ran for this action. Asking the callback
    # itself keeps its `only:` and `except:` conditions in the answer - a page
    # a controller opens to visitors is not an admin-only page.
    def admin_only_page?
      @admin_only_page.present?
    end
  end
end
