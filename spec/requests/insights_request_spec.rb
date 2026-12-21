describe 'Insights' do
  subject(:page) { Capybara.string(response.body) }

  before do
    create_summary(
      date: Date.new(2025, 1, 1),
      values: [
        [:inverter_power, :sum, 20_000],
        [:inverter_power_1, :sum, 12_345],
        [:battery_charging_power, :sum, 8000],
        [:battery_charging_power_grid, :sum, 2000],
        [:battery_discharging_power, :sum, 6000],
        [:custom_power_01, :sum, 4000],
        [:custom_power_01_grid, :sum, 1000],
      ],
    )
  end

  def get_insights(sensor_name, timeframe: '2025-01')
    get insights_path(sensor_name:, timeframe:),
        headers: {
          'Turbo-Frame' => 'modal',
        }
  end

  # Everyone sees what the tooltip of a balance segment shows
  context 'without the permission' do
    before { stub_feature }

    it 'shows the values of the tooltip' do
      get_insights('inverter_power')

      expect(page).to have_css('.insights-row', text: /Total\s*20.000 kWh/)
      expect(page).to have_css('.insights-row', text: 'CO₂ reduction')
    end

    it 'shows the teaser in place of the other figures' do
      get_insights('inverter_power')

      expect(page).to have_link(href: sponsoring_path)
      expect(page).to have_no_css('.insights-row', text: 'Minimum')
      expect(page).to have_no_css('.insights-row', text: 'per kWp')
    end

    it 'shows no grid share of the Power Splitter' do
      get_insights('battery_charging_power')

      expect(page).to have_no_css('.splitted-costs-ratio')
    end

    # Only a page with a permission shows these sensors
    %w[custom_power_01 inverter_power_1 heatpump_heating_power].each do |name|
      it "shows no value of #{name}" do
        get_insights(name)

        expect(page).to have_no_css('.insights-row', text: /\A\s*(Total|So far|Average)/)
        expect(page).to have_link(href: sponsoring_path)
      end
    end

    # Only a sponsor has relative periods
    it 'shows no value of a relative period' do
      get_insights('inverter_power', timeframe: 'P30D')

      expect(page).to have_no_css('.insights-row', text: /\A\s*(Total|So far|Average)/)
      expect(page).to have_no_css('.insights-row', text: 'CO₂ reduction')
    end
  end

  context 'with the permission' do
    before { stub_feature(:trends, :power_splitter, :custom_consumer) }

    it 'shows all figures' do
      get_insights('battery_charging_power')

      expect(page).to have_css('.splitted-costs-ratio')
      expect(page).to have_css('.insights-row', text: 'Maximum')
      expect(page).to have_no_link(href: sponsoring_path)
    end

    it 'shows the share of each inverter and the days of the strings' do
      stub_feature(:trends, :multi_inverter)
      create_summary(date: Date.new(2025, 1, 2), values: [[:inverter_power, :sum, 5_000], [:inverter_power_1, :sum, 3_000], [:inverter_power_2, :sum, 2_000]])
      get_insights('inverter_power')

      expect(page).to have_css('.insights-bars')
      expect(page).to have_css('.insights-row', text: 'Maximum')
    end

    it 'shows the outdoor temperature while heating in a row of its own' do
      stub_feature(:trends, :heatpump)
      create_summary(date: Date.new(2025, 1, 1), values: [[:outdoor_temp, :avg, 2.0], [:outdoor_temp, :min, -1.0], [:outdoor_temp, :max, 5.0], [:heatpump_heating_power, :sum, 30_000]])
      create_summary(date: Date.new(2025, 1, 2), values: [[:outdoor_temp, :avg, 14.0], [:outdoor_temp, :min, 10.0], [:outdoor_temp, :max, 18.0], [:heatpump_heating_power, :sum, 0]])
      get_insights('outdoor_temp')

      expect(page.all('.insights-row').last.text.squish).to match(/\AWhile heating\s*2.0 °C\z/)
      expect(page).to have_css('.tooltip-footnote', text: 'weighted by the heat')
    end

    it 'shows the costs and the revenue of the grid' do
      Price.create!(name: :electricity, starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.3)
      Price.create!(name: :feed_in, starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.08)
      create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 3_000], [:grid_export_power, :sum, 5_000]])
      get_insights('grid_power')

      expect(page).to have_css('.text-callout', text: 'Balance')
    end

    it 'shows the price paid per kWh of the grid import' do
      Price.create!(name: :electricity, starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.3)
      create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 3_000]])
      get_insights('grid_import_power')

      expect(page).to have_css('.insights-row', text: %r{Electricity price\s*30.00 ct/kWh})
    end

    # Their charts have no value to add up over a period
    %w[electricity_rate power_balance heatpump_cop_scatter outdoor_temp_forecast].each do |name|
      it "has no insights of #{name}, a sensor without a trend" do
        get_insights(name, timeframe: '2025')

        expect(response).to have_http_status(:not_found)
      end
    end

    describe 'the grid import' do
      def create_price(**)
        Price.create!(name: :electricity, starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.3, **)
      end

      def labels = page.all('.tooltip-group .label-value-row').map { it.first('span, strong').text.squish }

      it 'shows the parts of the costs in place of their sum alone' do
        create_price(amount_per_month: 31)
        create_bonus(:contract, Date.new(2025, 1, 1), 5)
        create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 3_000]])
        get_insights('grid_import_power')

        expect(labels).to match(['Base fee', /Energy costs\z/, /Bonus\z/, /Grid costs\z/])
        expect(page).to have_no_css('.insights-row', text: 'Grid costs')
      end

      it 'shows the costs in one row without a base fee and a bonus' do
        create_price
        create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 3_000]])
        get_insights('grid_import_power')

        expect(labels).to be_empty
        expect(page).to have_css('.sensor-grid-costs', count: 1)
      end

      context 'with tiers of the electricity price' do
        before do
          create_price(amount_per_month: 31, tier_amounts: [0.2], tier_labels: %w[HT NT], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])
          create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 12_345], [:grid_import_power, :sum_tier2, 4_567]])
        end

        it 'shows the energy with its shares first, then the costs with the price' do
          get_insights('grid_import_power')

          expect(page.all('.insights > .tooltip-group').map { it.text.squish }).to match(
            [
              /Total.*12.3 kWh.*NT 37 % HT 63 %.*Ø per day.*Maximum/,
              /Base fee.*Energy costs.*Grid costs.*Electricity price/,
            ],
          )
          expect(page).to have_no_css('.insights-row', text: 'Minimum')
        end

        # Two prices would split the same energy twice
        it 'leaves out the tiers of the grid fee' do
          Price.create!(name: :grid_fee, starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.08, tier_amounts: [0.02], tier_labels: %w[ST GT], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '04:00' }])
          create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 12_345], [:grid_import_power, :sum_tier2, 4_567], [:grid_import_power, :sum_grid_fee_tier2, 3_000]])
          get_insights('grid_import_power')

          expect(page.find('[data-price-tiers]').text.squish).to eq('NT 37 % HT 63 %')
        end
      end

      it 'shows three tiers in the colors of the tariff form' do
        windows = [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }, { tier: 3, day_type: 'weekday', from: '17:00', to: '20:00' }]
        create_price(tier_amounts: [0.2, 0.4], tier_labels: %w[ST NT HT], windows:)
        create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 10_000], [:grid_import_power, :sum_tier2, 3_333], [:grid_import_power, :sum_tier3, 3_333]])
        get_insights('grid_import_power')

        tiers = page.find('[data-price-tiers]')
        expect(tiers.text.squish).to eq('NT 33 % HT 33 % ST 34 %')
        expect(tiers.all('[data-stacked-bar] > span').map { it[:class].split.last }).to eq(%w[bg-tag-indigo bg-tag-amber bg-faint])
      end

      # Rounded alone, the shares read 34, 34, 33 and 0 %, one too many
      it 'never shows a share below zero for a few days without tiers' do
        windows = [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }, { tier: 3, day_type: 'weekday', from: '17:00', to: '20:00' }]
        create_price(starts_at: Date.new(2025, 1, 3), tier_amounts: [0.2, 0.4], tier_labels: %w[ST NT HT], windows:)
        create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 400]])
        create_summary(date: Date.new(2025, 1, 3), values: [[:grid_import_power, :sum, 99_600], [:grid_import_power, :sum_tier2, 33_500], [:grid_import_power, :sum_tier3, 33_500]])
        get_insights('grid_import_power')

        expect(page.find('[data-price-tiers]').text.squish).to eq('NT 33 % HT 34 % ST 33 % Without price tiers 0 %')
      end

      it 'shows no shares without tiers' do
        create_price
        create_summary(date: Date.new(2025, 1, 2), values: [[:grid_import_power, :sum, 3_000]])
        get_insights('grid_import_power')

        expect(page).to have_no_css('[data-price-tiers]')
      end
    end

    it 'shows the grid share of a consumer' do
      get_insights('custom_power_01')

      expect(page.first('.insights > .tooltip-group').text.squish).to match(/Total.*75 % from photovoltaics/)
    end

    it 'shows the costs of a consumer below all figures of its energy' do
      get_insights('custom_power_01')

      expect(page.find('.insights').text.squish).to match(/Total.*75 %.*Ø per day.*Maximum.*Grid costs.*Economic costs/)
    end

    # Without a feed-in price, the PV share has no costs
    it 'shows the grid costs of a consumer without a feed-in price' do
      Price.electricity.create!(starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.3)
      Price.feed_in.delete_all
      get_insights('custom_power_01')

      expect(page).to have_css('.tooltip-total', text: /Economic costs.*0.30/)
    end

    it 'shows the grid share of the battery by the tiers of the price' do
      Price.create!(name: :electricity, starts_at: Date.new(2024, 1, 1), amount_per_kwh: 0.3, tier_amounts: [0.2], tier_labels: %w[HT NT], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])
      create_summary(date: Date.new(2025, 1, 2), values: [[:battery_charging_power, :sum, 5000], [:battery_charging_power_grid, :sum, 3000], [:battery_charging_power_grid, :sum_tier2, 2500]])
      get_insights('battery_charging_power')

      expect(page.all('.insights-row-part').map { it.text.squish }).to match([/NT.*2.5 kWh/, /HT.*0.5 kWh/])
    end

    # A measured value has both ends, an energy only the highest day
    it 'shows the lowest day of a temperature alone' do
      stub_feature(:trends, :heatpump)
      create_summary(date: Date.new(2025, 1, 2), values: [[:outdoor_temp, :avg, 2.0], [:outdoor_temp, :min, -1.0], [:outdoor_temp, :max, 5.0], [:heatpump_power, :sum, 3000]])

      get_insights('outdoor_temp')
      expect(page).to have_css('.insights-row', text: 'Minimum')

      get_insights('heatpump_power')
      expect(Capybara.string(response.body)).to have_css('.insights-row', text: 'Maximum').and have_no_css('.insights-row', text: 'Minimum')
    end

    it 'shows the costs of the heat pump without a second sum' do
      create_summary(date: Date.new(2025, 1, 2), values: [[:heatpump_power, :sum, 10_000], [:heatpump_power_grid, :sum, 2000]])
      get_insights('heatpump_costs')

      expect(page).to have_css('.tooltip-total', text: 'Economic costs')
      expect(page).to have_no_css('.insights-row', text: 'Total')
    end

    context 'with a consumer that is not configured' do
      before { Sensor::Config.setup(ENV.to_h.except('INFLUX_SENSOR_CUSTOM_POWER_02')) }
      after { Sensor::Config.setup(ENV) }

      it 'shows no costs' do
        get_insights('custom_power_02')

        expect(response).to have_http_status(:ok)
        expect(page).to have_no_css('.splitted-costs')
      end
    end

    it 'shows the values of a relative period' do
      get_insights('inverter_power', timeframe: 'P30D')

      expect(page).to have_css('.insights-row', text: /\A\s*(Total|So far)/)
    end

    # The referer names the page that holds the frame, and a day leads to
    # that page
    describe 'the link of a day' do
      def get_insights_from(referer)
        get insights_path(sensor_name: 'inverter_power_1', timeframe: '2025-01'),
            headers: {
              'Turbo-Frame' => 'modal',
              'Referer' => referer,
            }
      end

      it 'leads to the page that holds the frame' do
        get_insights_from('http://www.example.com/inverter/inverter_power_1/2025-01')

        expect(page).to have_link(href: '/inverter/inverter_power_1/2025-01-01')
      end

      it 'leads to the balance for a referer that is no address' do
        get_insights_from('http://www.example.com/inverter/a b')

        expect(page).to have_link(href: '/inverter_power_1/2025-01-01')
      end
    end
  end
end
