describe 'Settings of the price tiers' do
  before { login_as_admin }

  let!(:price) { Price.create!(name: :electricity, starts_at: '2026-01-01', amount_per_kwh: 0.32) }

  def schedule_of(body)
    JSON.parse(body.at_css('input#price_tier_schedule')['value'])
  end

  describe 'GET /settings/prices/:id/edit' do
    it 'offers the tiers for the electricity price' do
      get "/settings/prices/#{price.id}/edit"

      body = response.parsed_body
      expect(body.at_css('input#price_tier_count')['value']).to eq('1')
      expect(body.at_css('[data-price--tiers--component-target="times"]').key?('hidden')).to be true
      expect(body.at_css('[data-price--tiers--component-target="row"][data-tier="2"]').key?('hidden')).to be true
      expect(schedule_of(body)['seasons'].size).to eq(1)
    end

    it 'shows the times of a price with tiers' do
      price.update!(
        tier_amounts: [0.22],
        tier_labels: %w[HT NT],
        windows: [{ tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' }],
      )

      get "/settings/prices/#{price.id}/edit"

      body = response.parsed_body
      expect(body.at_css('input#price_tier_count')['value']).to eq('2')
      expect(body.at_css('[data-price--tiers--component-target="times"]').key?('hidden')).to be false
      expect(body.at_css('input#price_tier_label_2')['value']).to eq('NT')
      expect(body.at_css('input#price_tier_amount_2')['value']).to eq('0.22')
      expect(schedule_of(body).dig('seasons', 0, 'days', 'weekday')).to eq("#{'1' * 88}#{'2' * 8}")
    end

    it 'offers no tiers for the feed-in price' do
      feed_in = Price.create!(name: :feed_in, starts_at: '2026-01-01', amount_per_kwh: 0.08)

      get "/settings/prices/#{feed_in.id}/edit"

      body = response.parsed_body
      expect(body.at_css('[data-controller="price--tiers--component"]')).to be_nil
      expect(body.at_css('input#price_amount_per_kwh')['value']).to eq('0.08')
    end
  end

  describe 'PATCH /settings/prices/:id' do
    let(:tier_schedule) do
      {
        seasons: [
          { months: [], days: { weekday: ('2' * 24) + ('1' * 72), saturday: '1' * 96, sunday: '2' * 96 } },
          { months: [1, 2], days: { weekday: '1' * 96, saturday: '1' * 96, sunday: '2' * 96 } },
        ],
      }.to_json
    end

    it 'saves the tiers and their times' do
      patch "/settings/prices/#{price.id}",
            params: { price: { tier_count: '2', tier_amounts: ['0.22'], tier_labels: %w[HT NT], tier_schedule: } }

      price.reload
      expect(price.tier_amounts).to eq([0.22])
      expect(price.tier_labels).to eq(%w[HT NT])
      expect(price.tier_windows).to eq(
        [
          { 'tier' => 2, 'day_type' => 'weekday', 'from' => '00:00', 'to' => '06:00', 'months' => (3..12).to_a },
          { 'tier' => 2, 'day_type' => 'sunday', 'from' => '00:00', 'to' => '24:00', 'months' => (3..12).to_a },
          { 'tier' => 2, 'day_type' => 'sunday', 'from' => '00:00', 'to' => '24:00', 'months' => [1, 2] },
        ],
      )
    end

    it 'saves the amounts of a season' do
          winter = { weekday: ('2' * 24) + ('1' * 72) }
          schedule = { seasons: [{ months: [], days: winter }, { months: [11, 12], days: winter, amounts: ['0.4', ''] }] }.to_json

          patch "/settings/prices/#{price.id}",
                params: { price: { tier_count: '2', tier_amounts: ['0.22'], tier_schedule: schedule } }

          expect(price.reload.season_amounts).to eq('11' => [0.4], '12' => [0.4])

          get "/settings/prices/#{price.id}/edit"

          expect(schedule_of(response.parsed_body)['seasons'].map { it.values_at('months', 'amounts') }).to eq([[[], []], [[11, 12], [0.4]]])
    end

    it 'drops the tiers above the chosen number' do
      price.update!(tier_amounts: [0.22], windows: [{ tier: 2, day_type: 'weekday', from: '22:00', to: '24:00' }])

      patch "/settings/prices/#{price.id}",
            params: { price: { tier_count: '1', tier_amounts: ['0.22'], tier_schedule: } }

      price.reload
      expect(price.tier_count).to eq(1)
      expect(price.tier_windows).to eq([])
    end

    it 'shows the form again when tier 2 has no times' do
      empty = { seasons: [{ months: [], days: {} }] }.to_json

      patch "/settings/prices/#{price.id}",
            params: { price: { tier_count: '2', tier_amounts: ['0.22'], tier_schedule: empty } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.at_css('input#price_tier_count')['value']).to eq('2')
      expect(price.reload.tier_count).to eq(1)
    end

    it 'keeps the name of the price' do
      patch "/settings/prices/#{price.id}", params: { price: { name: 'grid_fee', note: 'Checked' } }

      price.reload
      expect(price.name).to eq('electricity')
      expect(price.note).to eq('Checked')
    end
  end

  describe 'holidays' do
    let(:tier_schedule) { { seasons: [{ months: [], days: { weekday: ('1' * 88) + ('2' * 8) } }] }.to_json }

    it 'offers the holidays of all of Germany to a price without tiers' do
      get "/settings/prices/#{price.id}/edit"

      body = response.parsed_body
      expect(body.css("input[type='checkbox'][name='price[known_holidays][]'][checked]").pluck('value')).to eq(Price::Holiday.default)
      expect(body.at_css("[data-price--tiers--component-target='holidayCount']").text).to eq('9 chosen')
    end

    it 'saves the holidays of the price with its tiers' do
      patch "/settings/prices/#{price.id}",
            params: {
              price: {
                tier_count: '2',
                tier_amounts: ['0.22'],
                tier_schedule:,
                known_holidays: ['', '12-25', '01-01'],
                extra_holidays: '24.12., 17.6.',
              },
            }

      expect(price.reload.holidays).to eq(%w[01-01 12-24 12-25 06-17])
    end

    it 'names a further day that is no date' do
      patch "/settings/prices/#{price.id}",
            params: { price: { tier_count: '2', tier_amounts: ['0.22'], tier_schedule:, extra_holidays: '24.12., 31.2.' } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.at_css('#price_extra_holidays + p').text).to include('31.2.')
      expect(price.reload.holidays).to eq([])
    end
  end

  describe 'the grid fee' do
    let(:tier_schedule) { { seasons: [{ months: [], days: { weekday: ('1' * 88) + ('2' * 8) } }] }.to_json }

    it 'lists no entry yet' do
      get '/settings/prices/grid_fee'

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('No special grid fee')
    end

    it 'offers its tiers with a note on tier 1, and no base fee' do
      get '/settings/prices/new', params: { price: { name: 'grid_fee' } }

      body = response.parsed_body
      expect(body.at_css('input#price_tier_count')).to be_present
      expect(body.at_css('input#price_amount_per_month')).to be_nil
      expect(response.body).to include('Standard is the usual grid fee')
      texts = JSON.parse(body.at_css('[data-controller="price--tiers--component"]')['data-price--tiers--component-texts-value'])
      expect(texts['suggestions']).to eq('2' => %w[Standard Off-peak], '3' => %w[Standard Off-peak Peak])
    end

    it 'saves a grid fee with its tiers' do
      post '/settings/prices',
           params: { price: { name: 'grid_fee', starts_at: '2026-01-01', amount_per_kwh: '0.08', tier_count: '2', tier_amounts: ['0.02'], tier_labels: %w[ST NT], tier_schedule: } }

      grid_fee = Price.grid_fee.sole
      expect(grid_fee.tier_amounts).to eq([0.02])
      expect(grid_fee.windows_of(2).map(&:to_h)).to eq([{ 'tier' => 2, 'day_type' => 'weekday', 'from' => '22:00', 'to' => '24:00', 'months' => [] }])
    end

    it 'saves a flat reduction alone and lists it' do
      post '/settings/prices', params: { price: { name: 'grid_fee', starts_at: '2026-01-01', reduction_per_year: '121', amount_per_kwh: '', tier_count: '1', tier_amounts: ['', ''] } }
      expect(Price.grid_fee.sole).to have_attributes(reduction_per_year: 121, amount_per_kwh: nil)
      Price.create!(name: :grid_fee, starts_at: '2027-01-01', reduction_per_year: 130)

      get '/settings/prices/grid_fee'
      expect(response.body).to include('121.00', '130.00 per year')

      get "/settings/prices/#{Price.grid_fee.first.id}/edit"
      expect(response.parsed_body.at_css('input#price_reduction_per_year')['value']).to eq('121.00')
      expect(response.parsed_body.at_css('input#price_amount_per_kwh')['value']).to be_blank
    end

    it 'deletes the last grid fee' do
      grid_fee = Price.create!(name: :grid_fee, starts_at: '2026-01-01', amount_per_kwh: 0.08)

      delete "/settings/prices/#{grid_fee.id}"

      expect(Price.grid_fee).to be_empty
    end
  end
end
