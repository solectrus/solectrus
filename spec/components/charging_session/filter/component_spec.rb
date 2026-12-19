describe ChargingSession::Filter::Component, type: :component do
  subject(:html) { render_inline(described_class.new(selection:, kinds:, kind: current[:kind], review_counts: { 'wallbox' => 0, 'offsite' => 1 }, car_path: ->(id) { "/cars/#{id}" }, kind_path: ->(kind) { "/#{kind}" })) }

  let(:cars) { [Car.create!(id: 1, name: 'Trabant', short_name: 'Trabi'), Car.create!(id: 2, name: 'Wartburg', short_name: 'Wart')] }
  let(:current) { {} }
  let(:selection) do
    car = current[:car]
    instance_double(CarSelection, offered: cars, car:, guest?: current[:guest].present?, guest_offered?: true, to_param: current[:guest] ? 'guest' : car&.id&.to_s)
  end
  let(:kinds) { %w[wallbox offsite] }

  def button = html.at_css('button[aria-expanded]')
  def desktop_text = button.at_css('.max-lg\\:hidden').text
  def phone_text = button.at_css('.lg\\:hidden').text

  it 'offers the car and the place in one menu' do
    expect(desktop_text).to eq('All cars · Everywhere')
    expect(phone_text).to eq('All')
    expect(button.at_css('svg')['data-icon']).to eq('filter')
    expect(html.css('[role=group] a').map { it.text.squish }).to eq(['All cars', 'Trabant', 'Wartburg', 'Guest', 'Everywhere', 'Wallbox', 'Offsite, 1 unconfirmed'])
  end

  context 'with a car and a kind' do
    let(:current) { { car: cars.first, kind: 'wallbox' } }

    it 'names both on the button' do
      expect([desktop_text, phone_text]).to all(eq('Trabi · Wallbox'))
      expect(button['aria-label']).to eq('Filter: Trabi · Wallbox')
    end
  end

  context 'with a car alone' do
    let(:current) { { car: cars.first } }

    it 'names the place on the desktop too' do
      expect(desktop_text).to eq('Trabi · Everywhere')
      expect(phone_text).to eq('Trabi')
    end
  end

  # The guest charges at the wallbox alone
  context 'with the guest' do
    let(:current) { { guest: true, kind: 'wallbox' } }

    it 'shows the wallbox as a fixed choice' do
      expect(desktop_text).to eq('Guest · Wallbox')
      expect(html.css('[role=group] a').map { it.text.squish }).to eq(['All cars', 'Trabant', 'Wartburg', 'Guest'])
      expect(html.css('[aria-disabled=true]').map { it.text.squish }).to eq(%w[Everywhere Wallbox Offsite])
      expect(html.css('[aria-disabled=true][aria-current]').map { it.text.squish }).to eq(['Wallbox'])
    end
  end

  context 'with one car and one kind' do
    let(:cars) { [Car.create!(id: 1, name: 'Trabant', short_name: 'Trabi')] }
    let(:kinds) { ['offsite'] }

    before { allow(selection).to receive(:guest_offered?).and_return(false) }

    it 'shows nothing' do
      expect(html.to_html).to be_empty
    end
  end
end
