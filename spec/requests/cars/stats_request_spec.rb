describe 'Car Stats' do
  describe 'GET /cars/stats' do
    # The car page needs a fresh summary of each day that its report reads
    # (see Car::Report.pending_days). Without one, a request builds the
    # missing summaries first.
    def summarize
      dates = Rails.configuration.x.installation_date..Date.current
      Summary.upsert_all(dates.map { { date: it, updated_at: Time.current } }, unique_by: :date)
    end

    %w[now 2026 2026-09-22].each do |timeframe|
      context "with timeframe #{timeframe}" do
        it 'renders' do
          summarize
          get cars_stats_path(sensor_name: 'car_charging', timeframe:),
              headers: {
                'Turbo-Frame' => 'random-turbo-frame',
              }

          expect(response).to have_http_status(:ok)
        end
      end
    end

    # The page shows a visitor a note instead (see Car::AdminOnlyDays)
    it 'sends a visitor from a day that only the admin sees to the page' do
      get cars_stats_path(sensor_name: 'car_charging', timeframe: Date.current.iso8601), headers: { 'Turbo-Frame' => 'random-turbo-frame' }

      expect(response).to redirect_to(cars_home_path(timeframe: Date.current.iso8601))
    end

    # A page that stays open over the start of a week asks for the new week. The
    # page has no frame of the figures then, so the browser opens it.
    it 'sends a visitor from a new week to the page with the note' do
      stub_feature(:car)
      allow(Car::Report).to receive(:pending_days).and_return([])
      allow(Sensor).to receive(:data?).and_return(true)
      travel_to Time.zone.local(2026, 9, 21, 12)
      get cars_stats_path(sensor_name: 'car_charging', timeframe: 'week'), headers: { 'Turbo-Frame' => 'cars-stats' }
      expect(response).to redirect_to(cars_home_path(timeframe: 'week'))

      follow_redirect!
      expect(response.body).to include('Admin only')
      expect(response.body).not_to include('id="cars-stats')
    end

    # A period of a visitor ends with the latest public day
    context 'with a session of yesterday' do
      before do
        stub_feature(:car)
        car = Car.create!(id: 1, active_from: Date.current - 10)
        allow(Car::Report).to receive(:pending_days).and_return([])
        [[Date.current - 2, 10], [Date.yesterday, 40]].each do |day, kwh|
          ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: day.in_time_zone.change(hour: 12), kwh:, cost: 1)
        end
      end

      def charged = Nokogiri::HTML5.fragment(response.body.gsub(%r{</?template>}, '')).at_css('section[aria-label="Charging"] > button .sensor-value').text.squish

      it 'leaves it out for a visitor' do
        get cars_stats_path(sensor_name: 'car_charging', timeframe: 'all', car: 1), headers: { 'Turbo-Frame' => 'random-turbo-frame' }

        expect(charged).to start_with('10.0 kWh')
      end

      it 'counts it for the admin' do
        login_as_admin
        get cars_stats_path(sensor_name: 'car_charging', timeframe: 'all', car: 1), headers: { 'Turbo-Frame' => 'random-turbo-frame' }

        expect(charged).to start_with('50.0 kWh')
      end
    end

    context 'with live values' do
      before do
        add_influx_point(
          name: Sensor::Config.measurement(:wallbox_power),
          fields: {
            Sensor::Config.field(:wallbox_power) => 7_400,
            Sensor::Config.field(:wallbox_car_connected) => 1,
          },
        )
        add_influx_point(
          name: Sensor::Config.measurement(:car_battery_soc_1),
          fields: {
            Sensor::Config.field(:car_battery_soc_1) => 78,
          },
        )
      end

      it 'shows the charging power and the state of charge' do
        get cars_stats_path(timeframe: 'now'),
            headers: {
              'Turbo-Frame' => 'random-turbo-frame',
            }

        expect(response.body).to include('Charging at 7.4 kW', 'aria-label="SOC 78 %"', 'style="width: 78%"')
      end

      context 'with the plug of the car' do
        before do
          Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_CONNECTED_1' => 'Trabant:plugged'))
          add_influx_point(name: 'Trabant', fields: { 'plugged' => 0 })
        end

        after { Sensor::Config.setup(ENV) }

        it 'shows the plug of the car in place of the plug of the wallbox' do
          get cars_stats_path(timeframe: 'now'),
              headers: {
                'Turbo-Frame' => 'random-turbo-frame',
              }

          expect(response.body).to include(I18n.t('sensors.wallbox_car_disconnected_short'))
          expect(response.body).not_to include(I18n.t('sensors.wallbox_car_connected_short'))
        end
      end

      context 'with the location of the car' do
        before do
          Sensor::Config.setup(
            ENV.to_h.merge(
              'INFLUX_SENSOR_CAR_LATITUDE_1' => 'Trabant:latitude',
              'INFLUX_SENSOR_CAR_LONGITUDE_1' => 'Trabant:longitude',
            ),
          )
          add_influx_point(name: 'Trabant', fields: { 'latitude' => 50.92263, 'longitude' => 1.40706 })
          stub_request(:get, /nominatim/)
        end

        after { Sensor::Config.setup(ENV) }

        def request_live_view
          get cars_stats_path(timeframe: 'now'),
              headers: {
                'Turbo-Frame' => 'random-turbo-frame',
              }
        end

        # The map names the place in a frame of its own, which loads once it
        # shows (see the locations of the cars)
        it 'loads the map of the place to the admin, without waiting for Nominatim' do
          login_as_admin
          request_live_view

          frame = Nokogiri::HTML5.fragment(response.body.gsub(%r{</?template>}, '')).at_css('turbo-frame#car_location_1')

          expect(frame['src']).to start_with(cars_location_path(car: 1))
          expect(frame['loading']).to eq('lazy')
          expect(a_request(:get, /nominatim/)).not_to have_been_made
        end

        it 'shows a sample map to a visitor, without the place' do
          Place.create!(latitude: 50.92265, longitude: 1.4071, name: 'Home')
          request_live_view

          expect(response.body).not_to include('Home', cars_location_path(car: 1))
        end

        it 'hides the location from a visitor' do
          request_live_view

          expect(response.body).not_to include(cars_location_path(car: 1))
        end
      end
    end

    context 'with a driven period' do
      let(:day) { Date.new(2026, 6, 15) }
      let(:headers) { { 'Turbo-Frame' => 'random-turbo-frame' } }
      let(:env) do
        ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer', 'INFLUX_SENSOR_CAR_ODOMETER_2' => 'Wartburg:odometer')
      end

      def wallbox(day, kwh:, kwh_grid:, cost:, car_id: 1, hour: 12)
        start = day.in_time_zone.change(hour:)
        ChargingSession.create!(kind: :wallbox, origin: :detection, car_id:, started_at: start, ended_at: start + 1.hour, kwh:, kwh_grid:, cost:)
      end

      before do
        travel_to Date.new(2026, 9, 23).in_time_zone.change(hour: 12)
        Sensor::Config.setup(env)
        Car.create!(id: 1, name: 'Trabant')
        Car.create!(id: 2, name: 'Wartburg')
        # Only the admin sees the names of the cars
        login_as_admin

        summarize
        SummaryValue.create!(date: day, field: :car_odometer_1, aggregation: :sum, value: 150)
        SummaryValue.create!(date: day, field: :car_odometer_2, aggregation: :sum, value: 50)

        wallbox(day, kwh: 30, kwh_grid: 10, cost: 5)
      end

      after { Sensor::Config.setup(ENV) }

      # A day has the timeline of the day beside its cards, in place of the
      # charts of the columns (see Car::DayTimeline::Component)
      it 'shows the timeline of a day in place of the charts' do
        allow(Sensor).to receive(:data?).and_return(true)
        get cars_home_path(timeframe: day.to_s)

        expect(response.body).to include("id=\"cars-timeline-#{day}\"")
        expect(response.body).not_to include('/cars/charts/')

        get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s), headers:)
        expect(response.body).to include("target=\"cars-timeline-#{day}\"", "target=\"cars-stats-#{day}\"")
      end

      # Where a car was is personal data, in the tooltips as in the lists
      it 'names the places of a day to the admin alone' do
        start = day.in_time_zone
        [[7, 1000], [8, 1020], [9, 1040]].each { |hour, value| add_influx_point(name: 'Trabant', fields: { 'odometer' => value }, time: start.change(hour:)) }
        { 'Startville' => [0, 7], 'Goalville' => [9, 11] }.each_with_index do |(name, (from, to)), index|
          PlaceVisit.create!(date: day, car_id: 1, place: Place.create!(name:, latitude: index + 1.4, longitude: 1.4), started_at: start.change(hour: from), ended_at: start.change(hour: to))
        end
        # A new place, whose name the tooltip can ask for
        PlaceVisit.create!(date: day, car_id: 1, place: Place.create!(latitude: 3.4, longitude: 1.4), started_at: start.change(hour: 15), ended_at: start.change(hour: 16))
        ChargingSession.new(kind: :offsite, origin: :user, car_id: 1, started_at: start.change(hour: 14), ended_at: start.change(hour: 15), kwh: 7, cost: 3, address: 'Station Road 1, Chargeville').save!(validate: false)
        path = cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s)

        get(path, headers:)
        expect(response.body).to include('Startville', 'Goalville', 'Chargeville')

        logout
        get(path, headers:)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('car--day-timeline--component')
        expect(response.body).not_to match(%r{Startville|Goalville|Chargeville|Station Road|/places/\d+/name})
      end

      # A column without a charging session or without a drive shows the
      # state of the car first, and else its first chart with empty axes
      context 'with a period without charging and driving' do
        let(:idle_month) { '2026-07' }

        it 'shows the first chart of the driving without a sensor of the state' do
          allow(Sensor).to receive(:data?).and_return(true)
          get cars_home_path(timeframe: idle_month)

          expect(response.body).to include("/cars/charts/car_distance/#{idle_month}")
          expect(response.body).not_to include('/cars/charts/car_charging/')
        end

        context 'with the state of charge and the range' do
          let(:env) do
            super().merge('INFLUX_SENSOR_CAR_BATTERY_SOC_1' => 'Trabant:soc', 'INFLUX_SENSOR_CAR_RANGE_1' => 'Trabant:range')
          end

          # A link chose the chart on purpose, so the empty chart of the
          # address shows
          it 'shows the chart of the address, also without a value' do
            allow(Sensor).to receive(:data?).and_return(true)
            get cars_home_path(sensor_name: 'car_distance', timeframe: idle_month, car: 1)

            expect(response.body).to include("/cars/1/charts/car_distance/#{idle_month}")
          end

          # The menu offers each chart of the column, also an empty one, so a
          # pick can go back to it
          it 'offers the empty charts in the menu' do
            get(cars_charts_path(sensor_name: 'car_max_range', timeframe: idle_month, car: 1), headers:)

            expect(response.body).to include("/cars/1/car_distance/#{idle_month}")
          end
        end

        # The overview of a period has a card of each column (see
        # Car::PeriodOverview::Component). A card without a value says so
        # alone.
        it 'says so in each card, without the link to the sessions' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: idle_month), headers:)

          cards = Nokogiri::HTML5.fragment(response.body.gsub(%r{</?template>}, '')).css('section[aria-label]')
          expect(cards.pluck('aria-label')).to eq([I18n.t('car_breakdown.driving'), I18n.t('car_breakdown.charging')])
          expect(cards.map { it.text.squish }).to eq(['No drives', 'No charging sessions'])
          expect(cards.css('a[href*="/charging_sessions/"]').pluck('href')).to all(start_with('/cars/charging_sessions/new?'))
          expect(response.body).not_to include('The data is not enough')
        end
      end

      # The page shows the chart of the driving, which has a value
      context 'with a period with a drive but without charging' do
        let(:drive_day) { Date.new(2026, 8, 10) }
        let(:drive_month) { '2026-08' }

        before { SummaryValue.create!(date: drive_day, field: :car_odometer_1, aggregation: :sum, value: 20) }

        it 'shows the distance' do
          allow(Sensor).to receive(:data?).and_return(true)
          get cars_home_path(timeframe: drive_month, car: 1)

          expect(response.body).to include("/cars/1/charts/car_distance/#{drive_month}")
          expect(response.body).not_to include('/cars/1/charts/car_charging/')
        end

        it 'says so in the charging card, and keeps the driving figures' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: drive_month, car: 1), headers:)

          fragment = Nokogiri::HTML5.fragment(response.body.gsub(%r{</?template>}, ''))
          expect(fragment.at_css(%(section[aria-label="#{I18n.t('car_breakdown.charging')}"])).text).to include('No charging sessions')
          expect(fragment.at_css(%(section[aria-label="#{I18n.t('car_breakdown.driving')}"])).text).to include(I18n.t('sensors.car_driving_costs'))
        end
      end

      # Each column of the overview loads its figures (see Car::Section)
      it 'shows the charging cost and the rates of the driving' do
        get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s), headers:)
        expect(response.body).to include(I18n.t('sensors.car_charging_costs'))

        get(cars_stats_path(sensor_name: 'car_distance', timeframe: day.to_s), headers:)
        expect(response.body).to include(I18n.t('sensors.car_cost_rate'), I18n.t('sensors.car_consumption_rate'))
      end

      # The tooltip of a rate has the numbers that give it and what only
      # this rate means, and without a rate what is missing
      it 'explains the rates of the driving' do
        get(cars_stats_path(sensor_name: 'car_distance', timeframe: day.to_s, car: 1), headers:)

        expect(response.body).to include('Energy cost', I18n.t('sensors.car_consumption_rate'), 'includes the charging losses')
        expect(response.body).not_to include('Prices are missing')
      end

      it 'names the missing prices of a cost rate' do
        ChargingSession.update_all(cost: nil) # rubocop:disable Rails/SkipsModelValidations
        get(cars_stats_path(sensor_name: 'car_distance', timeframe: day.to_s, car: 1), headers:)

        expect(response.body).to include('Prices are missing.')
      end

      # The header of a tablet and of a desktop has the select
      it 'offers the select of the car in the header of the page' do
        get cars_home_path(timeframe: day.to_s)

        expect(response.body).to include('name="car"', 'Trabant', 'Wartburg', "/cars/2/#{day}")
      end

      # The live view shows each car in use with its name
      it 'offers no select in the live view' do
        get cars_home_path(timeframe: 'now')

        expect(response.body).not_to include('name="car"')
      end

      # A phone has the choices as chips below the period
      it 'has the select of a phone in the header' do
        get cars_home_path(timeframe: day.to_s)

        expect(response.body).to include("id=\"cars-car-select-chips-#{day}\"")
      end

      # A day has no charts, so a month
      it 'keeps the car in each link of the overview' do
        wallbox(day, kwh: 10, kwh_grid: 5, cost: 2, car_id: 2, hour: 15)
        month = day.strftime('%Y-%m')

        get(cars_stats_path(sensor_name: 'car_charging', timeframe: month, car: 2), headers:)
        expect(response.body).to include(
          cars_home_path(sensor_name: 'car_charging', timeframe: month, car: 2),
          cars_home_path(sensor_name: 'car_charging_costs', timeframe: month, car: 2),
        )

        get(cars_stats_path(sensor_name: 'car_distance', timeframe: month, car: 2), headers:)
        expect(response.body).to include(cars_home_path(sensor_name: 'car_distance', timeframe: month, car: 2))
      end

      it 'keeps the car out of the links to other pages' do
        get cars_home_path(timeframe: day.to_s, car: 2)

        expect(response.body).to include('/cars/2/')
        expect(response.body).not_to match(%r{href="(?:https?://[^/"]+)?/(?!cars/)[^"]*car=2})
      end

      # The live view shows each car in use, so it selects none
      it 'redirects the live view of a car to the live view' do
        get cars_home_path(timeframe: 'now', car: 2)

        expect(response).to redirect_to('/cars/now')
      end

      it 'shows each car in the live view' do
        get(cars_stats_path(timeframe: 'now'), headers:)

        expect(response.body).to include('aria-label="Trabant"', 'aria-label="Wartburg"')
      end

      it 'shows a visitor the cars by their number' do
        logout
        get(cars_stats_path(timeframe: 'now'), headers:)

        expect(response.body).to include('aria-label="Car 1"', 'aria-label="Car 2"')
        expect(response.body).not_to include('Trabant', 'Wartburg')
      end

      # The live view has no select, so a selected car changes nothing
      it 'shows each car in the live view also with a selected car' do
        get(cars_stats_path(timeframe: 'now', car: 2), headers:)

        expect(response.body).to include('aria-label="Trabant"', 'aria-label="Wartburg"')
      end

      context 'with the live view' do
        before { Car.find(1).update!(active_until: Date.yesterday) }

        # The name stands at the gauge, because the live view has no select
        it 'offers only the cars in use today, with the name' do
          get(cars_stats_path(timeframe: 'now'), headers:)

          expect(response.body).to include('aria-label="Wartburg"', '>Wartburg</span>')
          expect(response.body).not_to include('Trabant')
        end

        it 'shows "all" for a car that is not in use today' do
          get(cars_stats_path(timeframe: 'now', car: 1), headers:)

          expect(response.body).to include('aria-label="Wartburg"')
          expect(response.body).not_to include('Trabant', '/cars/1/')
        end

        # The live view has no select, so each other timeframe takes its one
        # car in use
        it 'links a timeframe with one car to that car, otherwise to "all"' do
          get cars_home_path(timeframe: 'now')

          expect(response.body).to include(
            cars_home_path(timeframe: Date.current.to_s, car: 2),
            "#{cars_home_path(timeframe: 'all')}\"",
          )
        end

        # The way back: the live view selects no car
        it 'links to the live view without the car' do
          get cars_home_path(timeframe: day.to_s, car: 2)

          expect(response.body).to include('/cars/now"')
          expect(response.body).not_to include('/cars/2/now')
        end
      end

      context 'with a car outside the timeframe' do
        # The new period removes the summary of the day, and the build makes it
        # again without the second car
        before do
          Car.find(2).update!(active_from: day + 1)
          summarize
          SummaryValue.create!(date: day, field: :car_odometer_1, aggregation: :sum, value: 150)
        end

        it 'offers only the cars in use in the timeframe' do
          get(cars_stats_path(sensor_name: 'car_distance', timeframe: day.to_s), headers:)

          # The distance of the first car alone, 150 km and not 200 km
          expect(response.body).to include('>150</strong>')
          expect(response.body).not_to include('Wartburg', '/cars/2/')
        end

        # "all" adds the guest sessions to the one car
        it 'keeps the select with the one car of the timeframe and "all"' do
          get cars_home_path(timeframe: day.to_s)

          expect(response.body).not_to match(/<select[^>]* disabled[ =>]/)
          expect(response.body).to match(/<option[^>]*selected[^>]*>All cars</)
          # The option of the native select shows the short name
          expect(response.body).to match(/<option[^>]*>#{Car.find(1).short_name}</)
          expect(response.body).not_to include('Wartburg')
        end

        it 'offers both cars in a timeframe that holds both periods' do
          get cars_home_path(sensor_name: 'car_charging', timeframe: '2026-06')

          expect(response.body).to include('name="car"', 'Trabant', 'Wartburg')
          expect(response.body).not_to match(/<select[^>]* disabled[ =>]/)
        end
      end

      # The odometer gives the driving, but the charging does not need it
      context 'with a car without an odometer' do
        let(:env) do
          ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer', 'INFLUX_SENSOR_CAR_BATTERY_SOC_2' => 'Wartburg:soc')
        end

        before { wallbox(day, kwh: 20, kwh_grid: 5, cost: 4, car_id: 2, hour: 15) }

        it 'shows the charging of the car and no driving' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s, car: 2), headers:)

          expect(response.body).to include(I18n.t('car_breakdown.charging'), I18n.t('sensors.car_charging_costs'))
          expect(response.body).not_to include(I18n.t('car_breakdown.driving'), I18n.t('data.car_none_in_use'))
        end

        it 'shows the driving of the car with an odometer' do
          get(cars_stats_path(sensor_name: 'car_distance', timeframe: day.to_s, car: 1), headers:)

          expect(response.body).to include(I18n.t('car_breakdown.driving'))
        end
      end

      # A missing value is no missing sensor, so the cards stay
      context 'with an odometer without a value in the timeframe' do
        before { wallbox(day + 1, kwh: 20, kwh_grid: 5, cost: 4) }

        it 'shows the charging and the driving without a distance' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: (day + 1).to_s, car: 1), headers:)

          expect(response.body).to include(I18n.t('car_breakdown.charging'), I18n.t('car_breakdown.driving'))
          expect(response.body).not_to include(I18n.t('data.car_none_in_use'))
        end
      end

      context 'without a car in the timeframe' do
        before do
          Car.find_each { it.update!(active_from: day + 1) }
          summarize
        end

        it 'renders' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s), headers:)

          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('Trabant', 'Wartburg')

          %w[car_charging car_charging_costs car_distance car_driving_energy car_driving_costs car_cost_rate car_consumption_rate].each do |sensor_name|
            get(cars_charts_path(sensor_name:, timeframe: '2026-W24'), headers:)

            expect(response).to have_http_status(:ok)
          end
        end
      end

      # The stats frame is permanent, so each car needs a frame of its own
      it 'updates the stats frame of the car' do
        get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s, car: 2), headers:)

        expect(response.body).to include(%(target="cars-stats-#{day}-2"))
      end

      # The texts of the chart menu. The menu sits in the template of a Turbo
      # stream, which the HTML5 parser of #parsed_body keeps out of the tree.
      def menu_items
        Nokogiri::HTML4(response.body).css('select[name=sensor-selector] option').map { it.text.strip } # rubocop:disable Rails/ResponseParsedBody
      end

      # The car select above the chart menu selects the car, so the menu
      # names no car. The distance shows each car, and the state of charge
      # needs one car.
      # The overview shows one chart, so its menu offers the charts of both
      # columns (see Car::Section)
      it 'offers the charts of both columns' do
        get(cars_charts_path(sensor_name: 'car_charging', timeframe: '2026-06'), headers:)

        expect(menu_items).to include(
          I18n.t('sensors.car_charging'),
          'Energy cost of charging',
          'Energy cost of driving',
          I18n.t('sensors.car_distance_short'),
        )
      end

      it 'offers the distance and no state of charge in the selection "all"' do
        get(cars_charts_path(sensor_name: 'car_distance', timeframe: '2026-06'), headers:)

        expect(menu_items).to include(I18n.t('sensors.car_distance_short'))
        expect(menu_items).not_to include(I18n.t('sensors.car_battery_soc_short'))
        expect(menu_items.join).not_to include('Trabant', 'Wartburg')
      end

      it 'offers the state of charge of the selected car without its name' do
        get(cars_charts_path(sensor_name: 'car_charging', timeframe: '2026-06', car: 1), headers:)

        expect(menu_items).to include(I18n.t('sensors.car_charging'), I18n.t('sensors.car_battery_soc_short'))
        expect(menu_items.join).not_to include('Trabant')
      end

      it 'sends the state of charge in the selection "all" to the overview' do
        get cars_home_path(sensor_name: 'car_battery_soc', timeframe: day.to_s)

        expect(response).to redirect_to(cars_home_path(sensor_name: nil, timeframe: day.to_s))
      end

      it 'draws the distance of the selected car alone' do
        get(cars_charts_path(sensor_name: 'car_distance', timeframe: '2026-06', car: 2), headers:)
        # The select beside it names each car
        chart = response.body[%r{<turbo-stream action="update" target="cars-chart-2026-06">.*?</turbo-stream>}m]

        expect(chart).to include('Wartburg')
        expect(chart).not_to include('Trabant')
      end

      [5, 9].each do |param|
        it "shows \"all\" for the car #{param}" do
          get(cars_stats_path(sensor_name: 'car_distance', timeframe: day.to_s, car: param), headers:)

          # The distance of both cars
          expect(response.body).not_to include("/cars/#{param}/")
          expect(response.body).to include('>200</strong>')
        end
      end

      context 'with a guest session' do
        before do
          wallbox(day, kwh: 7, kwh_grid: 7, cost: 2.1, car_id: nil, hour: 18).update!(guest: true)
          summarize
        end

        it 'offers the guests in the select' do
          get cars_home_path(timeframe: day.to_s)

          expect(response.body).to include('Guest', "/cars/guest/#{day}")
        end

        # The guests have no car, so no driving and no sessions of a car
        it 'shows the charging of the guest alone, with the link to its page' do
          get(cars_stats_path(timeframe: day.strftime('%Y-%m'), car: 'guest'), headers:)

          expect(response.body).to include('>7</strong>', "/cars/guest/car_charging/#{day.strftime('%Y-%m')}")
          expect(response.body).not_to include(I18n.t('car_breakdown.driving'), I18n.t('data.car_none_in_use'))
        end

        # The charging cost of "all" holds the guest, which its tooltip names
        it 'names the cost of the guest in the tooltip of the charging cost of "all"' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.strftime('%Y-%m')), headers:)

          tooltip = Nokogiri::HTML4(response.body).at_css("a[href*='car_charging_costs'] [data-tooltip-target='html']").text # rubocop:disable Rails/ResponseParsedBody
          expect(tooltip).to include('of which guest', '2.10')
        end

        # The live view shows each car in use and no guests
        it 'goes from the guests to the live view without them' do
          get cars_home_path(timeframe: day.to_s, car: 'guest')

          expect(response.body).to include('/cars/now"')
          expect(response.body).not_to include('/cars/guest/now')
        end

        it 'redirects the live view of the guests to the live view' do
          get '/cars/guest/now'

          expect(response).to redirect_to('/cars/now')
        end

        # A chart loads in place, and each choice of the select keeps it
        it 'renders the select again with the chart that loads' do
          month = '2026-06'
          get(cars_charts_path(sensor_name: 'car_distance', timeframe: month, car: 1), headers:)

          expect(response.body).to include("target=\"cars-car-select-#{month}\"", "target=\"cars-car-select-chips-#{month}\"")
          expect(response.body).to include("/cars/guest/car_distance/#{month}")
        end

        # Each column loads its chart, but only the chart of the address
        # renders the navigation, so its links keep that chart
        it 'renders the navigation only for the chart of the address' do
          month = '2026-06'
          referer = "http://www.example.com/cars/1/car_distance/#{month}"

          get(cars_charts_path(sensor_name: 'car_charging', timeframe: month, car: 1), headers: headers.merge('Referer' => referer))
          expect(response.body).not_to include("target=\"cars-car-select-#{month}\"")

          get(cars_charts_path(sensor_name: 'car_distance', timeframe: month, car: 1), headers: headers.merge('Referer' => referer))
          expect(response.body).to include("target=\"cars-car-select-#{month}\"")

          get(cars_stats_path(sensor_name: 'car_charging', timeframe: month, car: 1), headers: headers.merge('Referer' => referer))
          expect(response.body).not_to include("target=\"cars-car-select-#{month}\"", '/cars/1/car_charging/2026-05')
        end

        # A referer that names no page of the app is like none
        it 'renders the navigation for a referer that is no page' do
          month = '2026-06'

          get(cars_charts_path(sensor_name: 'car_charging', timeframe: month, car: 1), headers: headers.merge('Referer' => 'http://www.example.com/no/such/page'))

          expect(response.body).to include("target=\"cars-car-select-#{month}\"")
        end

        it 'adds the guest to "all", but not to a car' do
          get(cars_stats_path(timeframe: day.to_s), headers:)
          expect(response.body).to include('>37</strong>')

          get(cars_stats_path(timeframe: day.to_s, car: 1), headers:)
          expect(response.body).to include('>30</strong>')
        end

        it 'offers the select also with one car in the installation' do
          Car.find(2).destroy!
          get cars_home_path(timeframe: day.to_s)

          expect(response.body).to include('name="car"', 'All cars', 'Trabant', 'Guest')
        end

        # The guest sessions are rare, so the one car leaves them out, also in
        # a timeframe with a guest session
        it 'links each other timeframe of the live view to the one car' do
          Sensor::Config.setup(env.except('INFLUX_SENSOR_CAR_ODOMETER_2'))
          get cars_home_path(timeframe: 'now')

          expect(response.body).to include(
            cars_home_path(timeframe: Date.current.to_s, car: 1),
            cars_home_path(timeframe: 'all', car: 1),
          )
        end

        it 'has no page of the driving' do
          get cars_home_path(sensor_name: 'car_distance', timeframe: day.to_s, car: 'guest')

          expect(response).to redirect_to(cars_home_path(sensor_name: nil, timeframe: day.to_s, car: 'guest'))
        end
      end

      context 'with a session that is not assigned' do
        before { wallbox(day, kwh: 7, kwh_grid: 7, cost: 2.1, car_id: nil, hour: 18) }

        # The link to the sessions has a dot, which a screen reader reads
        it 'names it in the selection "all", at the link to the sessions' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s), headers:)

          html = Nokogiri::HTML4(response.body) # rubocop:disable Rails/ResponseParsedBody
          link = html.at_css(%(a[href="#{cars_charging_sessions_path(timeframe: day.to_s, car: nil)}"]))
          expect(link.at_css('.sr-only').text).to eq(I18n.t('car_breakdown.unassigned', count: 1))
        end

        # It can be the charge of any car, so the admin sees it for one car too
        it 'names it for one car to the admin alone' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s, car: 1), headers:)
          expect(response.body).to include(I18n.t('car_breakdown.unassigned', count: 1))

          logout
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.to_s, car: 1), headers:)
          expect(response.body).not_to include('not assigned')
        end
      end

      context 'with the power splitter and an offsite session' do
        before do
          stub_feature(:car, :power_splitter)
          Sensor::Config.setup(env)

          ChargingSession.create!(
            kind: :offsite,
            origin: :user,
            car_id: 1,
            started_at: (day - 5).in_time_zone.change(hour: 12),
            kwh: 10,
            cost: 5,
          )
        end

        # The energy sources split the charge, not the drive. The month holds
        # the offsite session, so each source has energy.
        it 'splits the charged energy by source' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.strftime('%Y-%m'), car: 1), headers:)

          expect(response.body).to include(
            I18n.t('car_breakdown.home_pv'),
            I18n.t('car_breakdown.home_grid'),
            I18n.t('car_breakdown.offsite'),
          )
        end

        # The tooltip of the charging cost names the cost of each source by
        # what it is, beside the color of the source
        it 'splits the charging cost by source' do
          get(cars_stats_path(sensor_name: 'car_charging', timeframe: day.strftime('%Y-%m'), car: 1), headers:)

          tooltip = Nokogiri::HTML4(response.body).at_css("a[href*='car_charging_costs'] [data-tooltip-target='html']").text # rubocop:disable Rails/ResponseParsedBody
          expect(tooltip).to include(I18n.t('sensors.opportunity_costs'), I18n.t('sensors.grid_costs'), 'Offsite charging')
        end
      end
    end

    context 'with default request' do
      it 'redirects' do
        get cars_stats_path(timeframe: 'now')

        expect(response).to have_http_status(:redirect)
      end
    end
  end
end
