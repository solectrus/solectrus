describe 'Tiles' do
  describe 'GET /tiles/:sensor_name/now' do
    it 'renders a live tile for an ordinary sensor' do
      add_influx_point(
        name: Sensor::Config.measurement(:house_power),
        fields: {
          Sensor::Config.field(:house_power) => 900.0,
        },
      )

      get '/tiles/house_power/now'

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('tile-house_power-now')
    end

    # The sensor name comes straight from the URL, so it could name a power
    # split - which divides a period and has no reading of an instant. The
    # route already refuses it, because it is scoped to chart_enabled? sensors
    # and no power_splitter sensor defines a chart. Pinned here so a chart
    # added to a split later does not silently open a live path to it.
    it 'has no route for a power split' do
      stub_feature(:power_splitter)

      get '/tiles/house_power_grid/now'

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'GET /tiles/:sensor_name/:timeframe' do
    # A tile shows only a sensor of the installation, with its permission
    it 'returns not found for a sensor behind a sponsorship' do
      stub_feature

      get '/tiles/heatpump_heating_power/year'

      expect(response).to have_http_status(:not_found)
    end

    # A percentage has no sum, so the tile has nothing to show
    it 'reports no value for a sensor without a sum' do
      get '/tiles/battery_soc/year'

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('---')
    end

    it 'renders the sensor with the sponsorship' do
      stub_feature(:heatpump)

      get '/tiles/heatpump_heating_power/year'

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'relative timeframes' do
    before do
      travel_to Time.zone.local(2026, 12, 10, 12)
      create_summary(date: Date.new(2026, 12, 9), values: [[:house_power, :sum, 42_000]])
    end

    context 'without the feature' do
      before { stub_feature }

      %w[P7D P1M P1Y P24H].each do |timeframe|
        it "refuses #{timeframe} even for a free sensor" do
          get "/tiles/house_power/#{timeframe}"

          expect(response).to have_http_status(:not_found)
        end
      end

      it 'also refuses a relative timeframe for the admin' do
        login_as_admin

        get '/tiles/house_power/P7D'

        expect(response).to have_http_status(:not_found)
      end

      it 'still serves a fixed timeframe' do
        get '/tiles/house_power/2026-12-09'

        expect(response).to have_http_status(:ok)
        expect(Capybara.string(response.body).text).to include('42.0')
      end
    end

    context 'with the feature' do
      before { stub_feature(:relative_timeframe) }

      it 'serves the value of the relative timeframe' do
        get '/tiles/house_power/P7D'

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('tile-house_power-P7D')
        expect(Capybara.string(response.body).text).to include('42.0')
      end
    end
  end

  # A visitor sees a chart of the car page up to the latest public day (see
  # Car::AdminOnlyDays)
  describe 'a chart of the car page' do
    before do
      travel_to Time.zone.local(2026, 9, 23, 12)
      Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER' => 'Trabant:odometer'))
      Current.cars = nil
    end

    after { Sensor::Config.setup(ENV) }

    %w[day 2026-09-22 week 2026-09].each do |timeframe|
      it "is not found for a visitor with #{timeframe}" do
        get "/tiles/car_distance/#{timeframe}"

        expect(response).to have_http_status(:not_found)
      end
    end

    it 'renders a period before for a visitor' do
      get '/tiles/car_distance/2026-09-21'

      expect(response).to have_http_status(:ok)
    end

    it 'renders today for the admin' do
      login_as_admin
      get '/tiles/car_distance/day'

      expect(response).to have_http_status(:ok)
    end
  end
end
