# What a visitor gets does not depend on the days that only the admin sees
# (see Car::AdminOnlyDays): each page answers the same, whatever the cars did
# on these days.
describe 'Days of the cars that only the admin sees' do
  let(:notice) { I18n.t('car_breakdown.admin_only_days_left_out') }
  let(:frame) { { 'Turbo-Frame' => 'random-turbo-frame' } }
  let(:sheet) { { 'Turbo-Frame' => 'sheet-page', 'Referer' => 'http://www.example.com/cars/1/2026-09' } }

  let(:requests) do
    timeframes = %w[day week 2026-09-21 2026-09 2026-08 2026 all]
    charts = %w[car_distance car_charging car_charging_costs car_driving_energy car_driving_costs car_cost_rate car_consumption_rate]

    timeframes.flat_map do |timeframe|
      [
        ["/charts/car_battery_soc_1/#{timeframe}", frame],
        ["/cars/1/stats/#{timeframe}", frame],
        ["/cars/1/charging_sessions/wallbox/#{timeframe}", {}],
        ["/cars/1/savings/#{timeframe}", { 'Turbo-Frame' => 'comparison' }],
        ["/trends/#{timeframe}?car=1", sheet],
        *charts.flat_map { [["/cars/1/charts/#{it}/#{timeframe}", frame], ["/insights/#{it}/#{timeframe}?car=1", sheet]] },
      ]
    end
  end

  def record(date, soc:, distance:, kwh:)
    create_summary(date:, values: [[:car_battery_soc_1, :min, soc], [:car_battery_soc_1, :max, soc + 9], [:car_battery_soc_1, :last, soc + (date.day % 7)], [:car_odometer_1, :sum, distance]])
    start = date.in_time_zone.change(hour: 12)
    ChargingSession.create!(kind: :wallbox, origin: :detection, car_id: 1, started_at: start, ended_at: start + 1.hour, kwh:, kwh_grid: kwh / 2, cost: kwh * 0.2, cost_grid: kwh * 0.15, soc_from: 30, soc_to: 55)
  end

  # The answers without the ids that differ with each request
  def answers(requests)
    requests.to_h do |path, headers|
      get(path, headers:)
      [path, [response.status, response.body.gsub(/info-\h{8}/, '').gsub(/(nonce|content|value)="[^"]{20,}"/, '')]]
    end
  end

  before do
    travel_to Time.zone.local(2026, 9, 23, 15)
    allow(Car::Report).to receive(:pending_days).and_return([])
    fuel_prices = instance_double(Car::FuelPrices, any?: true, at: 2.0, cache_version: 1)
    allow(fuel_prices).to receive(:series) { |dates| [[dates.begin, 1.9], [dates.end, 2.1]] }
    allow(Car::FuelPrices).to receive(:new).and_return(fuel_prices)

    Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER' => 'Trabant:odometer'))
    Current.cars = nil
    Car.configured.first.update!(active_from: Date.new(2025, 1, 1), fuel_type: 'petrol', fuel_consumption: 8)

    # A whole month too, which scales to the state of charge at its ends, with
    # charges of a different energy for each percent
    (Date.new(2026, 7, 20)..Date.new(2026, 9, 21)).each { record(it, soc: 40, distance: 30, kwh: (it.yday * 0.01) + 10.0) }
  end

  after { Sensor::Config.setup(ENV) }

  def record_recent_days
    record(Date.new(2026, 9, 22), soc: 3, distance: 777, kwh: 91.0)
    record(Date.new(2026, 9, 23), soc: 5, distance: 555, kwh: 82.0)
  end

  def changed_paths(requests)
    before = answers(requests)
    record_recent_days
    after = answers(requests)
    before.keys.reject { before[it] == after[it] }
  end

  it 'answers a visitor the same, whatever the cars did' do
    expect(changed_paths(requests)).to be_empty
  end

  it 'shows the admin what the cars did' do
    login_as_admin

    paths = %w[/charts/car_battery_soc_1/week /cars/1/stats/week /cars/1/savings/week /cars/1/charts/car_distance/2026-09]
    expect(changed_paths(requests.to_h.slice(*paths))).to match_array(paths)
  end

  # A lock with a tooltip in the corner of the chart
  it 'tells a visitor that a chart of the car page leaves them out' do
    get('/cars/1/charts/car_distance/2026-09', headers: frame)
    expect(response.body).to include(notice, 'fa-lock')

    get('/cars/1/charts/car_distance/2026-08', headers: frame)
    expect(response.body).not_to include(notice)

    login_as_admin
    get('/cars/1/charts/car_distance/2026-09', headers: frame)
    expect(response.body).not_to include(notice)
  end
end
