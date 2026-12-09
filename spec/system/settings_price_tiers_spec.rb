describe 'Settings of the price tiers' do
  let!(:price) { Price.create!(name: :electricity, starts_at: Date.new(2024, 3, 1), amount_per_kwh: 0.3) }

  before do
    # A save of the price keeps the summaries of the seed (see Price::Invalidation)
    allow(Price::Invalidation).to receive(:price_changed)
    login_as_admin
  end

  # A system spec runs without a transaction
  after { Price.where(id: price.id).delete_all }

  # Drags the mouse over the bar of a day from one hour to another
  def paint(day, from, to)
    bar = find("[data-day='#{day}']")
    # The mouse reaches only what the modal shows
    bar.evaluate_script("this.scrollIntoView({ block: 'center' })")
    box = bar.evaluate_script('this.getBoundingClientRect().toJSON()')
    x = ->(hour) { box['x'] + (box['width'] * hour / 24.0) }
    y = box['y'] + (box['height'] / 2)

    page.driver.with_playwright_page do |pw|
      pw.mouse.move(x.call(from) + 1, y)
      pw.mouse.down
      pw.mouse.move(x.call(to) - 1, y, steps: 5)
      pw.mouse.up
    end
  end

  it 'paints the times of the tiers' do
    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      expect(page).to have_no_field('price_tier_amount_2')
      expect(page).to have_no_button('Weitere Preisstufe')

      find('label', text: 'Zeitvariabel').click
      expect(page).to have_field('price_tier_label_1', with: 'HT')
      expect(page).to have_field('price_tier_label_2', with: 'NT')
      fill_in 'price_tier_amount_2', with: '0.22'

      paint('weekday', 0, 6)
      paint('weekday', 22, 24)
      paint('sunday', 0, 24)
      expect(page).to have_text('NT 0–6, 22–24')

      # A drag on the same tier takes it back
      paint('sunday', 12, 24)
      expect(page).to have_text('NT 0–12')

      click_on 'Speichern'
    end

    expect(page).to have_no_css('dialog[open]')
    expect(page).to have_text('NT 0,22 €')

    price.reload
    expect(price.tier_labels).to eq(%w[HT NT])
    expect(price.windows.map { [it.day_type, it.from_text, it.to_text] }).to eq(
      [%w[weekday 00:00 06:00], %w[weekday 22:00 24:00], %w[sunday 00:00 12:00]],
    )
  end

  it 'paints the times with the keyboard' do
    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      find('label', text: 'Zeitvariabel').click
      fill_in 'price_tier_amount_2', with: '0.22'

      bar = find("[data-day='weekday'][role=slider]")
      expect(bar[:'aria-describedby']).to eq('price_tiers_keys')

      # Space paints the first quarter hour, Shift with the arrow keys the
      # quarter hours up to 01:45
      bar.send_keys(:space)
      7.times { bar.send_keys(%i[shift right]) }
      expect(page).to have_text('NT 0–2')
      expect(bar[:'aria-valuetext']).to eq('01:45, NT')

      # Page Up moves the mark by an hour, the brush of tier 1 erases
      bar.send_keys(:home, :page_up)
      find('[data-price--tiers--component-target=brush][data-tier="1"]').click
      bar = find("[data-day='weekday'][role=slider]")
      bar.send_keys(:space)
      expect(page).to have_text('NT 0–1, 1:15–2')

      click_on 'Speichern'
    end

    expect(page).to have_no_css('dialog[open]')
    expect(price.reload.windows.map { [it.day_type, it.from_text, it.to_text] }).to eq(
      [%w[weekday 00:00 01:00], %w[weekday 01:15 02:00]],
    )
  end

  it 'switches the kind of the price' do
    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      find('label', text: 'Zeitvariabel').click
      fill_in 'price_tier_amount_2', with: '0.22'

      # Fixed hides the tiers, and time-variable brings them back
      find('label', text: 'Fest').click
      expect(page).to have_no_field('price_tier_amount_2')
      find('label', text: 'Zeitvariabel').click
      expect(page).to have_field('price_tier_amount_2', with: '0.22')

      # Without its last but one tier, the price is fixed
      find("button[data-action='price--tiers--component#removeTier'][data-tier='2']").click
      expect(page).to have_checked_field('price_kind_fixed', visible: :all)
      expect(page).to have_no_field('price_tier_amount_2')

      find('label', text: 'Dynamisch').click
      expect(page).to have_field('price_spot_factor')
      expect(page).to have_no_field('price_amount_per_kwh')
    end
  end

  it 'discards a switch of the kind' do
    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      find('label', text: 'Zeitvariabel').click
      fill_in 'price_tier_amount_2', with: '0.22'
      expect(page).to have_button('Speichern', disabled: false)

      find('[type=reset]').click

      expect(page).to have_checked_field('price_kind_fixed', visible: :all)
      expect(page).to have_no_field('price_tier_amount_2')
      expect(page).to have_button('Speichern', disabled: true)
    end
  end

  # The switch to dynamic swaps the fields at the end of its fade
  it 'discards a switch to dynamic' do
    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      find('label', text: 'Dynamisch').click
      expect(page).to have_field('price_spot_factor')
      expect(page).to have_button('Speichern', disabled: false)

      find('[type=reset]').click

      expect(page).to have_field('price_amount_per_kwh')
      expect(page).to have_button('Speichern', disabled: true)
    end
  end

  it 'tells whether the price sensor covers the period' do
    first = Date.current - 60
    allow(Price::SensorCoverage).to receive(:of).with('electricity').and_return(
      0 => Price::SensorCoverage.new(first.in_time_zone, 10.minutes.ago),
      2 => Price::SensorCoverage.new(nil, nil),
    )
    price.update!(dynamic: true, starts_at: first - 30)

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      expect(page).to have_text("Preise erst ab dem #{I18n.l(first, locale: :de)} vorhanden")

      fill_in 'price_starts_at', with: (first + 10).iso8601
      expect(page).to have_text('Preise für den Zeitraum vorhanden')

      select 'Dynamischer Strompreis 2', from: 'price_spot_sensor'
      expect(page).to have_text('Keine Preise für den Zeitraum vorhanden')

      select 'Börsenpreis', from: 'price_spot_sensor'
      fill_in 'price_starts_at', with: (first - 400).iso8601
      expect(page).to have_text("Preise erst ab dem #{I18n.l(first, locale: :de)} vorhanden")

      fill_in 'price_starts_at', with: (Date.current + 10).iso8601
      expect(page).to have_text('Nicht geprüft, der Zeitraum liegt in der Zukunft')
    end
  end

  it 'names the variable of a saved sensor that is not configured' do
    price.update!(dynamic: true)
    price.update_columns(spot_sensor: 3) # rubocop:disable Rails/SkipsModelValidations

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      expect(page).to have_text('Sensor nicht konfiguriert, INFLUX_SENSOR_ELECTRICITY_PRICE_3 fehlt')

      select 'Börsenpreis', from: 'price_spot_sensor'
      expect(page).to have_no_text('Sensor nicht konfiguriert')
    end
  end

  it 'shows the factor and the surcharge only for the price of PublicGrid' do
    price.update!(dynamic: true)

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      expect(page).to have_field('price_spot_factor')

      select 'Dynamischer Strompreis 2', from: 'price_spot_sensor'
      expect(page).to have_no_field('price_spot_factor')

      select 'Börsenpreis', from: 'price_spot_sensor'
      expect(page).to have_field('price_spot_factor')
    end
  end

  # The browser checks no hidden field, which it could not show
  it 'saves with an invalid factor that the sensor hides' do
    price.update!(dynamic: true)

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      fill_in 'price_spot_factor', with: '19'
      select 'Dynamischer Strompreis 2', from: 'price_spot_sensor'
      click_on 'Speichern'
    end

    expect(page).to have_no_css('dialog[open]')
    expect(price.reload).to have_attributes(spot_sensor: 2, spot_factor: 1)
  end

  it 'names the end of a period before the next entry' do
    first = Date.current - 60
    allow(Price::SensorCoverage).to receive(:of).with('electricity').and_return(
      0 => Price::SensorCoverage.new(first.in_time_zone, 10.minutes.ago),
    )
    later = Price.create!(name: :electricity, starts_at: first + 30, amount_per_kwh: 0.3)
    price.update!(dynamic: true, starts_at: first + 10)

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      expect(page).to have_text("Preise bis zum #{I18n.l(first + 29, locale: :de)} vorhanden")

      fill_in 'price_starts_at', with: (first - 10).iso8601
      expect(page).to have_text("Preise nur vom #{I18n.l(first, locale: :de)} bis zum #{I18n.l(first + 29, locale: :de)} vorhanden")
    end
  ensure
    Price.where(id: later&.id).delete_all
  end

  it 'moves the tiers above a removed one down' do
    price.update!(
      tier_amounts: [0.22, 0.40],
      tier_labels: %w[ST NT HT],
      windows: [
        { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
        { tier: 3, day_type: 'weekday', from: '17:00', to: '20:00' },
      ],
    )

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      find("button[data-action='price--tiers--component#removeTier'][data-tier='2']").click

      expect(page).to have_field('price_tier_label_2', with: 'HT')
      expect(page).to have_field('price_tier_amount_2', with: '0.40')
      expect(page).to have_no_field('price_tier_amount_3')
      expect(page).to have_text('HT 17–20')

      click_on 'Speichern'
    end

    expect(page).to have_no_css('dialog[open]')

    price.reload
    expect(price.tier_amounts).to eq([0.40])
    expect(price.tier_labels).to eq(%w[ST HT])
    expect(price.windows.map { [it.tier, it.from_text, it.to_text] }).to eq([[2, '17:00', '20:00']])
  end

  it 'shows one season of months at a time' do
    price.update!(
      tier_amounts: [0.22],
      tier_labels: %w[HT NT],
      windows: [
        { tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' },
        { tier: 2, day_type: 'weekday', from: '17:00', to: '20:00', months: [1, 2, 3, 10, 11, 12] },
      ],
    )

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      expect(page).to have_css('[role=tab]', count: 2)
      expect(page).to have_css('[role=tab][aria-selected=true]', text: 'Q1, Q4')
      # The window for all year applies in these months as well
      expect(page).to have_text('NT 0–6, 17–20')

      find('[role=tab]', text: 'Übrige').click
      expect(page).to have_text('Übrige Monate: Apr–Sep')
      expect(page).to have_text('NT 0–6')
      expect(page).to have_no_text('NT 17–20')

      # A new season shows at once, and its removal brings the switch back
      click_on 'Abweichende Zeiten oder Beträge für einzelne Monate'
      expect(page).to have_css('[role=tab][aria-selected=true]', text: 'Keine Monate')
      find('[data-remove-season]').click
      expect(page).to have_css('[role=tab]', count: 2)
    end
  end

  it 'saves amounts of their own for the months of a season' do
    price.update!(tier_amounts: [0.22], tier_labels: %w[HT NT], windows: [{ tier: 2, day_type: 'weekday', from: '00:00', to: '06:00' }])

    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }

    within('dialog') do
      click_on 'Abweichende Zeiten oder Beträge für einzelne Monate'
      %w[Nov Dez].each { |month| find('[data-month]', text: month).click }

      # An empty field keeps the amount of the tier, its placeholder
      expect(find('[data-season-amount="1"]')[:placeholder]).to eq('0.30')
      find('[data-season-amount="2"]').fill_in(with: '0.15')
      click_on 'Speichern'
    end

    expect(page).to have_no_css('dialog[open]')
    expect(price.reload.season_amounts).to eq('11' => [nil, 0.15], '12' => [nil, 0.15])
  end

  # The dialog keeps its upper edge while the form grows. On a narrow screen
  # the sheet sits at the bottom again.
  it 'lets the sheet go on a narrow screen' do
    visit settings_prices_path(name: 'electricity')
    within('#list') { click_on I18n.l(price.starts_at, locale: :de) }
    within('dialog') { find('label', text: 'Zeitvariabel').click }

    expect(page).to have_css('dialog .bottom-sheet-panel[style*="align-self: flex-start"]')

    page.current_window.resize_to(375, 812)
    expect(page).to have_no_css('dialog .bottom-sheet-panel[style*="align-self"]')
  ensure
    page.current_window.resize_to(1280, 800)
  end
end
