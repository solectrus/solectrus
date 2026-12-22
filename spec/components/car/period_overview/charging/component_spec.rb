describe Car::PeriodOverview::Charging::Component, type: :component do
  subject(:html) { render_inline(described_class.new(report:, all: true, timeline:)) }

  def sums(count: 0, **) = ChargingSession::Sums.empty.with(count:, rows: count, **)

  def card = html.at_css(%(section[aria-label="Charging"]))

  def bar = card.at_css('[data-stacked-bar]')

  # The share of the width of each source in the bar
  def bar_styles = bar.css('> span').pluck('style')

  # The tooltip of the bar, which names the sources
  def bar_tooltip = Nokogiri::HTML.fragment(bar.ancestors('a').first.at_css('[data-tooltip-target="html"]').inner_html)

  # The label, the energy and the share of each source in the tooltip of the bar
  def source_rows = bar_tooltip.css('.tooltip-group').first.css('.label-value-row').map { it.text.squish }

  # The tooltip of the cost
  def cost_tooltip = card.at_css('[data-stats-with-chart--component-sensor-name-param="car_charging_costs"] [data-tooltip-target="html"]').text.squish

  # The charts that a click on a figure loads
  def charts = html.css('[data-stats-with-chart--component-sensor-name-param]').pluck('data-stats-with-chart--component-sensor-name-param').uniq

  let(:wallbox) { sums(count: 12, kwh: 1924.0, kwh_grid: 767.0, cost: 312.0, cost_grid: 214.0) }
  let(:offsite) { sums(count: 7, kwh: 154.0, cost: 60.0) }
  let(:timeline) { nil }
  let(:report) do
    instance_double(
      Car::Report,
      timeframe: Timeframe.new('2025'),
      bonus: {},
      guest_sessions: sums,
      proposal_count: 0,
      unassigned_sessions: sums,
    )
  end

  before do
    stub_feature(:power_splitter)
    allow(report).to receive(:sessions) { |kind = nil, **| { wallbox:, offsite:, nil => ChargingSession::Sums.sum([wallbox, offsite]) }[kind] }
    allow(report).to receive(:sources) { Car::Report.sources_of(wallbox, offsite, parts: wallbox.wallbox_parts) }
  end

  it 'leads with the charged energy, and below it the cost and the link to the sessions' do
    expect(card.text.squish).to include('2,078 kWhCharged energy')
    expect(card.at_css('a[href*="/charging_sessions/"]').text.squish).to eq('Charging sessions')
  end

  it 'shows each source as wide as its energy, and names it with its share for a screen reader' do
    expect(bar_styles).to eq(['flex: 55.679 1 0%', 'flex: 36.91 1 0%', 'flex: 7.411 1 0%'])
    expect(bar['aria-label']).to eq('Photovoltaics 56 %, Grid 37 %, Offsite charging 7 %')
  end

  # Flex grows with a sum below 1 would leave a part of the bar empty
  context 'with less than 1 kWh charged' do
    let(:wallbox) { sums(count: 1, kwh: 0.848, kwh_grid: 0.128, cost: 0.1, cost_grid: 0.1) }
    let(:offsite) { sums }

    it 'fills the bar with the sources' do
      expect(bar_styles).to eq(['flex: 84.906 1 0%', 'flex: 15.094 1 0%'])
    end
  end

  # The cost of the grid is already lower by the bonus of the supplier
  context 'with a bonus of the supplier' do
    let(:wallbox) { sums(count: 12, kwh: 1924.0, kwh_grid: 767.0, cost: 78.0, cost_grid: -20.0) }

    before { allow(report).to receive(:bonus).and_return({ grid: 234.0 }) }

    it 'names the bonus beside the energy costs of the tariff' do
      expect(cost_tooltip).to start_with('Energy cost of chargingLost feed-in revenue98 €Energy costs+ 214 €Bonus− 234 €Offsite charging+ 60 €Total= 138 €')
    end

    it 'shows a total below zero with the same minus' do
      allow(report).to receive(:sessions).with(no_args).and_return(sums(count: 12, kwh: 1924.0, cost: -50.0))
      allow(report).to receive(:sources).and_return(Car::Report.sources_of(sums(count: 12, kwh: 1924.0, kwh_grid: 1924.0, cost: -50.0, cost_grid: -50.0), sums, parts: %i[pv grid]))

      expect(cost_tooltip).to include('Energy costs184 €Bonus− 234 €Total= −50 €')
    end

    context 'with the grid alone' do
      let(:wallbox) { sums(count: 1, kwh: 50.0, kwh_grid: 50.0, cost: 3.0, cost_grid: 3.0) }
      let(:offsite) { sums }

      before { allow(report).to receive(:bonus).and_return({ grid: 12.0 }) }

      it 'splits its cost too' do
        expect(cost_tooltip).to include('Energy costs15.00 €Bonus− 12.00 €Total= 3.00 €')
      end
    end

    context 'without the power splitter' do
      let(:wallbox) { sums(count: 12, kwh: 1924.0, cost: 78.0, kwh_unsplit: 1924.0, cost_unsplit: 78.0) }

      before { allow(report).to receive(:bonus).and_return({ wallbox: 234.0 }) }

      it 'splits the cost of the wallbox' do
        expect(cost_tooltip).to include('Energy costs312 €Bonus− 234 €Offsite charging+ 60 €Total= 138 €')
      end
    end

    # The power splitter started within the month of the bonus
    context 'with the power splitter for a part of the sessions' do
      let(:wallbox) { sums(count: 2, kwh: 1000.0, kwh_grid: 500.0, cost: 200.0, cost_grid: 100.0, kwh_unsplit: 500.0, cost_unsplit: 100.0) }
      let(:offsite) { sums }

      before { allow(report).to receive(:bonus).and_return({ grid: 50.0, wallbox: 50.0 }) }

      it 'gives each source its part of the bonus' do
        expect(cost_tooltip).to include('Energy costs150 €Bonus− 50 €Energy costs+ 150 €Bonus− 50 €Total= 200 €')
      end
    end
  end

  # A negative price of the spot market turns a cost into a credit
  context 'with a negative cost of the grid' do
    let(:wallbox) { sums(count: 12, kwh: 1924.0, kwh_grid: 767.0, cost: 78.0, cost_grid: -20.0) }

    it 'subtracts it' do
      expect(cost_tooltip).to include('Lost feed-in revenue98 €Grid import costs− 20 €Offsite charging+ 60 €Total= 138 €')
    end
  end

  # A month of PV energy alone takes the bonus of the supplier off its grid cost
  context 'with a cost of the grid without its energy' do
    let(:wallbox) { sums(count: 1, kwh: 30.0, kwh_grid: 0.0, cost: 1.4, cost_grid: -1.0) }
    let(:offsite) { sums }

    it 'names it in the tooltip of the cost, but not in the bar' do
      expect(bar_styles.size).to eq(1)
      expect(cost_tooltip).to include('2.40', '1.00', '1.40')
    end
  end

  # The tooltip of the cost has the cost of each source
  it 'names the energy and the share of each source in the tooltip of the bar' do
    expect(bar_tooltip.text.squish).to eq('Charged energyPhotovoltaics1,157 kWh56 %Grid767 kWh37 %Offsite charging154 kWh7 %')
  end

  # The chart of the charged energy shows the sources
  it 'loads the chart of the charged energy from the bar' do
    expect(bar.ancestors('a').first['data-stats-with-chart--component-sensor-name-param']).to eq('car_charging')
  end

  # The cost of each source as a sum, and the cost below them. The color
  # names the source, the label what its cost is.
  it 'adds up the cost of each source in the tooltip of the cost' do
    expect(cost_tooltip).to start_with('Energy cost of chargingLost feed-in revenue98 €Grid import costs+ 214 €Offsite charging+ 60 €Total= 372 €')
  end

  # The bar names the sources, and the cost stands beside the energy
  it 'gives the charged energy of a wider screen no tooltip' do
    energy = card.at_css('> div.hidden > a[data-stats-with-chart--component-sensor-name-param="car_charging"]')

    expect(energy.at_css('[data-tooltip-target="html"]')).to be_nil
  end

  it 'names the energy and the share of each source and the cost in the sheet of a phone' do
    expect(card.at_css('button [data-tooltip-target="html"]').text.squish).to eq('ChargingPhotovoltaics1,157 kWh56 %Grid767 kWh37 %Offsite charging154 kWh7 %Charged energy2,078 kWhEnergy cost372 €')
  end

  # The sheet of a phone loads the chart of the cost (see tooltipSheet.ts)
  it 'links both figures to their charts from the charging sheet' do
    template = card.at_css('button template')

    expect(Nokogiri::HTML.fragment(template.inner_html).css('a.tooltip-link').pluck('href')).to eq(%w[/cars/car_charging/2025 /cars/car_charging_costs/2025])
  end

  it 'opens the sources with their colors in a sheet on a phone' do
    button = card.at_css('button[data-tooltip-touch-value="true"]')
    expect(card.css('button[data-tooltip-touch-value="true"]').size).to eq(1)
    expect(button.at_css('.tooltip-title').text).to eq('Charging')
    rows = button.css('template .tooltip-group').first.css('.label-value-row')
    expect(rows.map { it.at_css('.label-value-swatch')['style'] }).to eq(['background: var(--color-car-pv)', 'background: var(--color-car-grid)', 'background: var(--color-car-offsite)'])
  end

  it 'loads the chart of each figure' do
    expect(charts).to eq(%w[car_charging car_charging_costs])
  end

  # A small source must not round to 0 kWh beside its share
  context 'with a source below 1 kWh' do
    let(:wallbox) { sums(count: 1, kwh: 2.0, kwh_grid: 0.04, cost: 0.2, cost_grid: 0.01) }
    let(:offsite) { sums }

    it 'shows its energy in Wh' do
      expect(source_rows).to eq(['Photovoltaics2.0 kWh98 %', 'Grid40 Wh2 %'])
    end
  end

  # A session without a price has no cost, so the sum is the least cost
  context 'with a session without a price' do
    let(:offsite) { sums(count: 7, kwh: 154.0, cost: 60.0, uncosted: 1) }

    it 'marks the cost as a minimum and tells why' do
      sheet = card.at_css('button [data-tooltip-target="html"]').text.squish

      expect(card.text.squish).to include('≥ 372 €')
      expect([cost_tooltip, sheet]).to all(include(I18n.t('charging_sessions.cost_incomplete')))
    end
  end

  context 'without charging' do
    let(:wallbox) { sums }
    let(:offsite) { sums }

    it 'says so alone' do
      expect(card.text.squish).to eq('No charging sessions')
    end

    it 'loads no chart and links no list' do
      expect(charts).to be_empty
      expect(html.css('a[href*="/charging_sessions/"]')).to be_empty
    end

    # The admin adds a charge that no detection found
    context 'when the admin is logged in' do
      before { allow(vc_test_controller).to receive(:admin?).and_return(true) }

      it 'offers a new offsite session, which goes back to the list of the period' do
        links = card.css('a[href*="/charging_sessions/new"]')

        expect(card.text.squish).to eq('No charging sessions')
        expect(links.pluck('aria-label')).to eq(['New charging session'] * 2)
        expect(links.map { CGI.unescape(it['href']) }).to eq(
          [
            '/cars/charging_sessions/new?return_to=/cars/charging_sessions/offsite/2025',
            '/cars/charging_sessions/new?return_to=/cars/charging_sessions/offsite/2025?sheet=1&sheet=1',
          ],
        )
        expect(links.pluck('data-turbo-frame')).to eq(%w[modal modal])
      end

      context 'with a day whose readings rule out a charge' do
        let(:timeline) { instance_double(Car::DayTimeline, charge_ruled_out?: true) }

        it 'offers no new session' do
          expect(card.text.squish).to eq('No charging sessions')
          expect(card.css('a[href*="/charging_sessions/new"]')).to be_empty
        end
      end
    end

    # The link names the sessions that the numbers leave out
    context 'with sessions without a car' do
      before { allow(report).to receive(:unassigned_sessions).and_return(sums(count: 2)) }

      it 'keeps the figures and the link, with the text in the place of the bar' do
        expect(card.text.squish).to include('0 kWhCharged energy', 'No charging sessions', 'Charging sessions')
      end
    end
  end

  # Without the power splitter, the wallbox has no PV and grid
  context 'without the power splitter' do
    let(:wallbox) { sums(count: 12, kwh: 1924.0, cost: 312.0, kwh_unsplit: 1924.0, cost_unsplit: 312.0) }

    it 'shows the wallbox and the offsite sessions' do
      expect(source_rows).to eq(['Wallbox1,924 kWh93 %', 'Offsite charging154 kWh7 %'])
    end
  end

  # The power splitter writes its split some minutes after the power
  context 'with a running charge without a split' do
    let(:wallbox) { sums(count: 13, kwh: 1944.0, kwh_grid: 767.0, cost: 318.0, cost_grid: 214.0, kwh_unsplit: 20.0, cost_unsplit: 6.0) }

    it 'keeps PV and grid, and shows the charge as a part of its own' do
      expect(source_rows).to eq(['Photovoltaics1,157 kWh55 %', 'Grid767 kWh37 %', 'Wallbox20 kWh1 %', 'Offsite charging154 kWh7 %'])
      expect(cost_tooltip).to include('Lost feed-in revenue98.00 €Grid import costs+ 214.00 €Wallbox+ 6.00 €Offsite charging+ 60.00 €Total= 378.00 €')
    end
  end

  # "all" leaves out the sessions without a car, so the link to the list
  # names them
  context 'with sessions without a car' do
    before { allow(report).to receive(:unassigned_sessions).and_return(sums(count: 2)) }

    it 'names them at the link to the list of all sessions' do
      link = html.at_css('div.max-lg\:hidden > a[href*="/charging_sessions/"]')

      expect(link['href']).to include('/charging_sessions/2025')
      expect(link.text).to include(I18n.t('car_breakdown.unassigned', count: 2))
    end

    # A phone opens the list in a sheet over the car page (see SheetPage)
    it 'opens the list in a sheet on a phone' do
      link = html.at_css('div.lg\:hidden > a[href*="/charging_sessions/"]')

      expect(link['href']).to include('/charging_sessions/2025?sheet=1')
      expect(link['data-turbo-frame']).to eq('modal')
    end
  end
end
