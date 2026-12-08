describe 'Settings of a dynamic price' do
  before { login_as_admin }

  let!(:price) { Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.32) }

  def kind(body, name) = body.at_css("input[type=radio]#price_kind_#{name}")

  describe 'GET /settings/prices/:id/edit' do
    it 'offers the kinds with the tiers behind them' do
      get "/settings/prices/#{price.id}/edit"

      body = response.parsed_body
      expect(body.css('input[type=radio][name="price[kind]"]').pluck('value')).to eq(%w[fixed tiered dynamic])
      expect(kind(body, :fixed).key?('checked')).to be true
      expect(kind(body, :dynamic).key?('disabled')).to be false
      expect(body.at_css('[data-price-kind-target="other"] [data-controller="price--tiers--component"]')).to be_present
    end

    it 'checks time-variable for a price with tiers' do
      price.update!(tier_amounts: [0.22], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])

      get "/settings/prices/#{price.id}/edit"

      expect(kind(response.parsed_body, :tiered).key?('checked')).to be true
    end

    it 'hides the tiers of a dynamic price' do
      price.update!(dynamic: true)

      get "/settings/prices/#{price.id}/edit"

      body = response.parsed_body
      expect(kind(body, :dynamic).key?('checked')).to be true
      expect(body.at_css('[data-price-kind-target="other"]').key?('hidden')).to be true
    end

    it 'offers the price of PublicGrid without a sensor of a supplier' do
      allow(Sensor::Config).to receive(:configured?).and_call_original
      allow(Sensor::Config).to receive(:configured?).with(:feed_in_price_1).and_return(false)
      feed_in = Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)

      get "/settings/prices/#{feed_in.id}/edit"

      body = response.parsed_body
      expect(body.css('input[type=radio][name="price[kind]"]').pluck('value')).to eq(%w[fixed dynamic])
      expect(kind(body, :dynamic).key?('disabled')).to be false
      expect(body.css('select#price_spot_sensor option').map(&:text)).to eq(['Exchange price'])
    end

    it 'gives the prices of each price sensor and the other entries' do
      allow(Price::SensorCoverage).to receive(:of).with('electricity').and_return(
        1 => Price::SensorCoverage.new(Time.zone.local(2026, 3, 1), Time.zone.local(2026, 5, 31, 23)),
      )
      Price.create!(name: :electricity, starts_at: '2026-06-01', amount_per_kwh: 0.3)
      price.update!(dynamic: true)

      get "/settings/prices/#{price.id}/edit"

      status = response.parsed_body.at_css('.label-hint [data-controller="price--sensor-status--component"]')
      values = ->(name) { JSON.parse(status["data-price--sensor-status--component-#{name}-value"]) }
      expect(values.call(:sensors)).to eq('1' => { 'first' => '2026-03-01', 'last' => '2026-05-31', 'current' => false, 'from' => '2026-03-01', 'to' => '2026-05-31' })
      expect(values.call(:starts)).to include('date' => '2026-06-01', 'end' => '2026-05-31')
      expect(values.call(:texts)['from']).to start_with('Prices available only from ')
    end

    # The save needs the variable, so the form names it before
    it 'names the variable of a saved sensor that is not configured' do
      price.update!(dynamic: true)
      price.update_columns(spot_sensor: 3) # rubocop:disable Rails/SkipsModelValidations

      get "/settings/prices/#{price.id}/edit"

      body = response.parsed_body
      status = body.at_css('[data-controller="price--sensor-status--component"]')
      expect(JSON.parse(status['data-price--sensor-status--component-variables-value'])).to include('3' => 'INFLUX_SENSOR_ELECTRICITY_PRICE_3')
      expect(body.at_css('select#price_spot_sensor option[selected]')['value']).to eq('3')
    end

    context 'with another currency than euro' do
      before do
        allow(Rails.application.config.x).to receive(:currency).and_return('CHF')
        Sensor::Config.setup(ENV)
      end

      after { Sensor::Config.setup(ENV) }

      it 'offers the sensors of a supplier alone' do
        get "/settings/prices/#{price.id}/edit"

        body = response.parsed_body
        expect(kind(body, :dynamic)).to be_present
        expect(body.css('select#price_spot_sensor option').pluck('value')).to eq(%w[1 2])
      end

      it 'offers no kinds without a sensor of a supplier' do
        feed_in = Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)
        allow(Sensor::Config).to receive(:configured?).and_call_original
        allow(Sensor::Config).to receive(:configured?).with(:feed_in_price_1).and_return(false)

        get "/settings/prices/#{feed_in.id}/edit"

        expect(response.parsed_body.at_css('input[type=radio][name="price[kind]"]')).to be_nil
      end
    end

    it 'offers no kinds for the grid fee' do
      grid_fee = Price.create!(name: :grid_fee, starts_at: '2026-01-01', amount_per_kwh: 0.08)

      get "/settings/prices/#{grid_fee.id}/edit"

      expect(response.parsed_body.at_css('input[type=radio][name="price[kind]"]')).to be_nil
    end
  end

  describe 'GET /settings/prices/:id/edit with the terms of the rate' do
    it 'shows the factor and the surcharge only for a dynamic price' do
      get "/settings/prices/#{price.id}/edit"

      part = response.parsed_body.at_css('[data-price-kind-target="dynamic"]')
      expect(part.at_css('#price_spot_factor')).to be_present
      expect(part.key?('hidden')).to be true
    end

    it 'shows the factor and the surcharge only for the price of PublicGrid' do
      price.update!(dynamic: true, spot_sensor: 2)

      get "/settings/prices/#{price.id}/edit"

      part = response.parsed_body.at_css('[data-controller="price-kind"]')
      expect(part['data-price-kind-public-grid-value']).to eq('0')
      expect(part.at_css('[data-price-kind-target="terms"]').key?('hidden')).to be true
    end

    # The test configuration has two sensors of the electricity price
    it 'offers the price of PublicGrid and each configured sensor of the price' do
      price.update!(dynamic: true, spot_sensor: 2)

      get "/settings/prices/#{price.id}/edit"

      select = response.parsed_body.at_css('[data-price-kind-target="dynamic"] select#price_spot_sensor')
      expect(select.css('option').map(&:text)).to eq(['Exchange price', 'Dynamic electricity price 1 (my-prices:amount)', 'Dynamic electricity price 2 (other-prices:amount)'])
      expect(select.at_css('option[selected]')['value']).to eq('2')
    end

    it 'names the sensors of the feed-in price as well' do
      feed_in = Price.create!(name: :feed_in, starts_at: '2026-01-01', dynamic: true)

      get "/settings/prices/#{feed_in.id}/edit"

      select = response.parsed_body.at_css('select#price_spot_sensor')
      expect(select.css('option').map(&:text)).to eq(['Exchange price', 'Dynamic feed-in price 1 (my-prices:feed_in)'])
    end
  end

  describe 'PATCH /settings/prices/:id' do
    it 'saves the factor and the surcharge of a dynamic price' do
      patch "/settings/prices/#{price.id}", params: { price: { starts_at: '2026-01-01', kind: 'dynamic', spot_factor: '1.19', spot_surcharge: '0.15' } }

      expect(price.reload).to have_attributes(spot_factor: 1.19, spot_surcharge: 0.15)
    end

    it 'saves the sensor of a dynamic price' do
      patch "/settings/prices/#{price.id}", params: { price: { starts_at: '2026-01-01', kind: 'dynamic', spot_sensor: '2' } }

      expect(price.reload).to have_attributes(spot_sensor: 2, price_sensor: :electricity_price_2)
    end

    # The form keeps a sensor that is no longer configured as the choice
    it 'names a sensor that is not configured' do
      patch "/settings/prices/#{price.id}", params: { price: { starts_at: '2026-01-01', kind: 'dynamic', spot_sensor: '3' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.at_css('#price_spot_sensor').ancestors('.ui-form-group').text).to include('INFLUX_SENSOR_ELECTRICITY_PRICE_3')
    end

    # A number without a sensor of its own has no label in the select
    it 'refuses a number without a sensor' do
      patch "/settings/prices/#{price.id}", params: { price: { starts_at: '2026-01-01', kind: 'dynamic', spot_sensor: '9' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.css('select#price_spot_sensor option').pluck('value')).not_to include('9')
    end

    it 'makes the price dynamic and drops its amount' do
      patch "/settings/prices/#{price.id}", params: { price: { starts_at: '2026-01-01', kind: 'dynamic', amount_per_kwh: '0.32', amount_per_month: '12' } }

      expect(price.reload).to have_attributes(dynamic: true, amount_per_kwh: nil, amount_per_month: 12)
    end

    it 'makes the price fixed again' do
      price.update!(dynamic: true)

      patch "/settings/prices/#{price.id}", params: { price: { starts_at: '2026-01-01', kind: 'fixed', amount_per_kwh: '0.30' } }

      expect(price.reload).to have_attributes(dynamic: false, amount_per_kwh: 0.30)
    end
  end
end
