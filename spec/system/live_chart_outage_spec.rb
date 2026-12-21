describe 'Live chart with one source offline' do
  # The seed ends at noon. From then on, one source alone delivers.
  let(:outage_start) { Time.zone.local(2022, 6, 21, 12, 0, 0) }
  let(:delivering) { { name: measurement_heatpump_power, fields: { field_heatpump_power => 400 } } }

  before { travel_to outage_start + outage }

  # The seed serves all system specs
  after do
    [measurement_heatpump_power, measurement_house_power].each do |name|
      InfluxClient.delete(outage_start + 1.second, outage_start + 1.hour, predicate: %(_measurement="#{name}"))
    end
  end

  # The source that still delivers
  def deliver
    influx_batch do
      (5..(Time.current - outage_start).to_i).step(5) do |seconds|
        add_influx_point(name: delivering[:name], fields: delivering[:fields], time: outage_start + seconds)
      end
    end
  end

  # The newest value of each curve, and the time of the newest point
  def newest_point
    page.evaluate_script(<<~JS)
      (() => {
        const chart = window.Chart.getChart(document.querySelector('canvas#chart-now'));
        if (!chart) return null;
        const values = chart.data.datasets.map((dataset) => [dataset.id, dataset.data.at(-1)]);
        return { time: chart.data.labels.at(-1) / 1000, ...Object.fromEntries(values) };
      })()
    JS
  end

  def wait_for_point
    page.document.synchronize(Capybara.default_max_wait_time, errors: [Capybara::ExpectationNotMet]) do
      point = newest_point
      raise Capybara::ExpectationNotMet, point.inspect unless point && yield(point)

      point
    end
  end

  # Loads the page, then lets one live update add a point
  def newest_point_after_live_update(path = '/power_balance/now')
    deliver
    visit path
    expect(page).to have_css('canvas#chart-now')
    loaded = wait_for_point { true }

    travel 1.minute
    deliver
    travel_js(5.seconds)

    wait_for_point { it['time'] > loaded['time'] }
  end

  # The chart that the server draws carries the last value for 5 minutes. The
  # tiles show it for 15 minutes.
  context 'when the last values are older than the chart carries them' do
    let(:outage) { 8.minutes }

    it 'adds the values of the other source only' do
      expect(newest_point_after_live_update).to include(
        'heatpump_power' => -400,
        'grid_import_power' => 0,
        'inverter_power' => 0,
        'house_power' => 0,
      )
    end

    it 'leaves the outage out of the mean when a reading returns' do
      expect(newest_point_after_live_update).to include('house_power' => 0)

      travel 5.seconds
      deliver
      add_influx_point(name: measurement_house_power, fields: { field_house_power => 900 })
      travel_js(5.seconds)

      expect(wait_for_point { it['house_power'].nonzero? }).to include('house_power' => -500)
    end

    it 'adds no electrical share of the heat without a reading of the heat' do
      expect(newest_point_after_live_update('/heatpump/heatpump_heating_power/now')).to include(
        'heatpump_power' => nil,
        'heatpump_power_env' => nil,
      )
    end
  end

  # house_power is lower by the last value of the heat pump, as long as the
  # tiles show it. So both curves must keep it together.
  context 'when a consumer outside of house_power is offline' do
    let(:outage) { 10.minutes }
    let(:delivering) { { name: measurement_house_power, fields: { field_house_power => 900 } } }

    it 'keeps the sum of the house and the consumer' do
      expect(newest_point_after_live_update).to include('house_power' => -500, 'heatpump_power' => -400)
    end
  end

  context 'when the last values are recent' do
    let(:outage) { 1.minute }

    it 'still carries them' do
      expect(newest_point_after_live_update).to include(
        'heatpump_power' => -400,
        'grid_import_power' => 10,
        'house_power' => -500,
      )
    end
  end
end
