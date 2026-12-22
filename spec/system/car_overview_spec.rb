describe 'Car overview (mobile)' do
  let(:day) { Date.new(2022, 6, 20) }
  # A day has the timeline of the day in place of the charts, so a month
  let(:month) { '2022-06' }

  before do
    # A tap on a card opens its sheet, which needs a touch screen
    driven_by :playwright_touch

    Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer'))
    allow(Car::Report).to receive(:pending_days).and_return([])

    # A late request of the example before can create the car again after
    # its cleanup (see Car.configured)
    Car.find_or_initialize_by(id: 1).update!(name: 'Trabant')
    Summary.find_or_create_by!(date: day)
    SummaryValue.create!(date: day, field: :car_odometer_1, aggregation: :sum, value: 150)
    start = day.in_time_zone.change(hour: 12)
    ChargingSession.create!(kind: :wallbox, origin: :detection, car_id: 1, started_at: start, ended_at: start + 1.hour, kwh: 30, kwh_grid: 10, cost: 5)
  end

  # A system spec runs without a transaction. The summaries come from the seed.
  after do
    ChargingSession.delete_all
    SummaryValue.where(field: :car_odometer_1).delete_all
    Car.delete_all
    Sensor::Config.setup(ENV)
  end

  # The one chart of the page
  def chart(sensor_name) = find("turbo-frame[src*='/cars/charts/#{sensor_name}/']")

  # A tap on a card opens its sheet, and a row of the sheet loads its chart
  # in place (see tooltipSheet.ts)
  def tap_chart(card, sensor_name)
    find("section[aria-label='#{card}'] button").click
    within('dialog#tooltip-sheet[open]') { find("a[href='/cars/#{sensor_name}/#{month}']").click }
  end

  # The figures of a day load the timeline of the day beside them. The day is
  # yesterday, which only the admin sees (see Car::AdminOnlyDays).
  it 'shows the timeline of a day in place of the charts' do
    login_as_admin
    visit "/cars/#{day}"

    expect(page).to have_css('canvas[role="img"]')
    expect(page).to have_css('li', text: /12:00[[:space:]]–[[:space:]]13:00/, visible: :all)
    expect(page).to have_no_css("turbo-frame[src*='/cars/charts/']", visible: :all)
  end

  # The timeline has no frame of its own, so the zoom marks its box. Only a
  # chart with a state of charge has the zoom, which the seed has for today.
  it 'shows the timeline of a day in the whole window and back' do
    login_as_admin
    visit '/cars/2022-06-21'
    find('[data-chart-zoom-target="maximizeBtn"]').click
    expect(page).to have_css('[data-zoom-root][data-zoomed] canvas')

    find('[data-action="chart-zoom#minimize"]').click
    expect(page).to have_css('[data-zoom-root]:not([data-zoomed]) canvas')
  end

  # Only the admin sees the day
  it 'shows the chart of a tapped row of a sheet' do
    login_as_admin
    visit "/cars/car_distance/#{month}"
    expect(chart('car_distance')).to be_visible

    tap_chart('Laden', 'car_charging')

    expect(page).to have_current_path("/cars/car_charging/#{month}")
    expect(chart('car_charging')).to be_visible
  end

  # Only the chart of the address renders the navigation, and the address
  # comes as the referer of the chart. So a tap must change the address
  # before its chart loads (see Cars::FrameNavigation).
  it 'keeps the chart of the tap in the navigation' do
    login_as_admin
    visit "/cars/car_distance/#{month}"
    expect(page).to have_css("section[aria-label='Fahren'] button")
    expect(page).to have_link(href: '/cars/car_distance/2022-05', visible: :all)

    tap_chart('Laden', 'car_charging')

    expect(page).to have_link(href: '/cars/car_charging/2022-05', visible: :all)
    expect(page).to have_no_link(href: '/cars/car_distance/2022-05', visible: :all)
  end

  # The menu of a chart offers the charts of both columns
  it 'shows a chart of the other column from the menu' do
    visit "/cars/car_distance/#{month}"
    expect(chart('car_distance')).to be_visible

    find('select[name="sensor-selector"] option[value*="/car_charging/"]', visible: :all).select_option

    expect(chart('car_charging')).to be_visible
  end
end
