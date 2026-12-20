describe 'Settings bonuses' do
  before do
    stub_feature(:heatpump, :car, :power_splitter)
    travel_to Time.zone.local(2025, 3, 10, 12)
  end

  it 'forbids the list to a visitor' do
    get settings_bonuses_path

    expect(response).to have_http_status(:forbidden)
  end

  context 'when logged in as admin' do
    before { login_as_admin }

    def period_of(form) = %w[period_start period_end].map { form.at_css("input[name='bonus[#{it}]']")['value'] }

    it 'introduces the bonuses without one, below the tariffs' do
      get settings_bonuses_path

      expect(response.body).to include('No bonus yet')
      expect(response.parsed_body.css("a[href='#{settings_bonuses_path}']")).to be_present
    end

    it 'says that no bonus matches the filter' do
      create_bonus(:battery, Date.new(2025, 2, 1), 30.33)

      get settings_bonuses_path(category: ['contract'])

      list = response.parsed_body.at_css('#list').text
      expect(list).to include('No bonus matches this filter')
      expect(list).not_to include('30.33')
    end

    it 'lists the month and the consumer of a bonus' do
      create_bonus(:battery, Date.new(2025, 2, 1), 30.33)

      get settings_bonuses_path

      expect(response.parsed_body.at_css('#list').text.squish).to include('February 2025', 'Battery', '30.33')
    end

    context 'with a bonus of an AI client' do
      let!(:bonus) { create_bonus(:battery, Date.new(2025, 2, 1), 30.33).tap { it.update!(origin: :mcp) } }

      it 'marks it in the list until the admin saves it' do
        get settings_bonuses_path
        expect(response.parsed_body.at_css('#list [aria-label="Entered by AI"]')).to be_present

        patch settings_bonus_path(bonus), params: { bonus: { note: 'Checked' } }
        expect(bonus.reload.origin).to eq('user')

        get settings_bonuses_path
        expect(response.body).not_to include('Entered by AI')
      end

      it 'names it in the head of the modal, else in the form' do
        form = "form[action='#{settings_bonus_path(bonus)}']"

        get edit_settings_bonus_path(bonus), headers: { 'Turbo-Frame' => 'modal' }
        expect(response.body).to include('Entered by AI')
        expect(response.parsed_body.at_css(form).text).not_to include('Entered by AI')

        get edit_settings_bonus_path(bonus)
        expect(response.parsed_body.at_css(form).text).to include('Entered by AI')
      end
    end

    context 'with several cars' do
      let(:cars) { Car.configured }

      before do
        Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_3' => 'car3:odometer'))
        cars.first.update!(name: 'Wagon', short_name: 'WAG')
        create_bonus(:car, Date.new(2025, 2, 1), 38.52, car: cars.first)
        create_bonus(:car, Date.new(2025, 2, 1), 11.11, car: cars.last)
        create_bonus(:battery, Date.new(2025, 2, 1), 30.33)
      end

      after { Sensor::Config.setup(ENV) }

      it 'shows the car beside the consumer, with a filter of its own' do
        get settings_bonuses_path

        list = response.parsed_body.at_css('#list')
        expect(list.text).to include('WAG', 'Electric vehicle', 'Battery')
        expect(list.text).not_to include('Electric vehicle (')
        expect(list.css("a[href='#{settings_bonuses_path(car: cars.first.id)}']")).to be_present
      end

      it 'narrows the list to a car, and a new bonus takes it' do
        get settings_bonuses_path(car: cars.first.id)
        list = response.parsed_body.at_css('#list').text
        expect(list).to include('38.52')
        expect(list).not_to match(/11\.11|30\.33/)
        expect(response.body).to include('Wagon')

        get new_settings_bonus_path(return_to: settings_bonuses_path(car: cars.first.id))
        expect(response.parsed_body.at_css('select[name="bonus[assignment]"] option[selected]')['value']).to eq("car_#{cars.first.id}")
      end
    end

    it 'offers the contract first, with a year from the last month on' do
      get new_settings_bonus_path

      form = response.parsed_body
      expect(period_of(form)).to eq(%w[2025-02-01 2026-01-31])
      expect(form.css('select[name="bonus[assignment]"] option').pluck('value')).to eq(%w[contract car_1 heatpump battery])
      expect(form.at_css('select[name="bonus[assignment]"] option[selected]').text).to eq('Contract')
    end

    it 'offers the last month that is over for a consumer' do
      get new_settings_bonus_path(return_to: settings_bonuses_path(category: ['battery']))

      expect(period_of(response.parsed_body)).to eq(%w[2025-02-01 2025-02-28])
    end

    it 'adds, changes and deletes a bonus' do
      post settings_bonuses_path, params: { bonus: { assignment: 'car_1', period_start: '2025-02-01', period_end: '2025-02-28', amount: '38.52', note: 'Smart charging' } }
      bonus = Bonus.sole
      expect(bonus).to have_attributes(category: 'car', car_id: 1, period_start: Date.new(2025, 2, 1), period_end: Date.new(2025, 2, 28), amount: 38.52, note: 'Smart charging')

      get edit_settings_bonus_path(bonus)
      expect(response.parsed_body.at_css('select[name="bonus[assignment]"] option[selected]')['value']).to eq('car_1')

      patch settings_bonus_path(bonus), params: { bonus: { assignment: 'battery' } }
      expect(bonus.reload).to have_attributes(category: 'battery', car_id: nil)

      delete settings_bonus_path(bonus)
      expect(Bonus.count).to eq(0)
    end

    it 'refuses a period that is not over' do
      post settings_bonuses_path, params: { bonus: { assignment: 'battery', period_start: '2025-03-01', period_end: '2025-03-31', amount: '10' } }, as: :turbo_stream

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('must be in the past')
      expect(Bonus.count).to eq(0)
    end

    it 'lists the period of a bonus, with its months if they are whole' do
      create_bonus(:heatpump, Date.new(2025, 2, 1), 15)
      create_bonus(:contract, Date.new(2025, 3, 1), 120, period_end: Date.new(2026, 2, 28))
      create_bonus(:battery, Date.new(2025, 1, 12), 10, period_end: Date.new(2025, 2, 11))
      create_bonus(:battery, Date.new(2025, 1, 5), 1, period_end: Date.new(2025, 1, 5))

      get settings_bonuses_path

      periods = response.parsed_body.css('#list a[href*="/edit"]').map { it.text.squish.split(' · ').first }
      expect(periods).to eq(['Mar 2025 – Feb 2026', 'February 2025', '2025-01-12 – 2025-02-11', '2025-01-05'])
    end

    it 'refuses a bonus without a consumer or with an unknown one' do
      ['', 'pool', 'car_99'].each do |assignment|
        post settings_bonuses_path, params: { bonus: { assignment:, period_start: '2025-02-01', amount: '10' } }, as: :turbo_stream

        expect(response).to have_http_status(:unprocessable_content)
      end
      expect(Bonus.count).to eq(0)
    end
  end
end
