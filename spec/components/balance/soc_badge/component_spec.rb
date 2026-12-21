describe Balance::SocBadge::Component, type: :component do
  subject(:html) do
    render_inline(described_class.new(data:, car: Car.new(id: 1), car_connected:, timeframe: Timeframe.now))
  end

  let(:car_connected) { true }
  let(:data) { Sensor::Data::Single.new({ battery_soc: 75.0, car_battery_soc_1: 12.0 }, timeframe: Timeframe.now) }
  let(:car_icon_classes) { html.css('.soc-icon').last[:class].split }

  it 'shows both states of charge in the color of their level' do
    expect(html.css('.soc-value').map { it.text.squish }).to eq(['75 %', '12 %'])
    expect(html.css('.soc-value').last[:class]).to include('text-signal-warning')
  end

  it 'loads the chart of the car into the power balance' do
    link = html.at_css("a[href='/car_battery_soc_1/now']")

    expect(link['data-stats-with-chart--component-chart-url-param']).to eq('/charts/car_battery_soc_1/now')
    expect(link['data-turbo-frame']).to be_nil
  end

  context 'with the car at the plug' do
    it 'shows the car icon in full color' do
      expect(car_icon_classes).to include('text-muted')
    end
  end

  context 'without the car at the plug' do
    let(:car_connected) { false }

    it 'fades the car icon' do
      expect(car_icon_classes).to include('text-faint')
    end
  end
end
