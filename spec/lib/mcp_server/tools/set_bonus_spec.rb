describe McpServer::Tools::SetBonus do
  def call(**args)
    response = described_class.call(server_context: nil, **args)
    text = response.content.first[:text]

    response.error? ? [true, text] : [false, JSON.parse(text, symbolize_names: true)]
  end

  def answer(**args)
    error, data = call(**args)
    expect(error).to be(false), "Unexpected error: #{data}"

    data
  end

  def error(**args)
    error, text = call(**args)
    expect(error).to be(true), "Expected an error, got #{text}"

    text
  end

  let(:november) { { from: '2026-11-01', to: '2026-11-30' } }
  let(:battery) { { category: 'battery', amount: 30.33, **november } }

  before { travel_to Time.zone.local(2026, 12, 20, 12) }

  it 'needs the admin to allow writing' do
    expect(described_class.available?).to be(false)

    Setting.mcp_write = true
    expect(described_class.available?).to be(true)
  end

  # The screenshot of #6318: one total, and a part for each consumer
  it 'adds a bonus for each consumer of a document, marked as written over MCP' do
    Car.create!(id: 1)
    car = answer(category: 'car', amount: 38.52, **november)
    answer(**battery)

    expect(car).to include(result: 'created')
    expect(car[:entry]).to eq(id: Bonus.for_car.sole.id, category: 'car', car: 1, from: '2026-11-01', to: '2026-11-30', amount: 38.52, note: nil, origin: 'mcp')
    expect(Bonus.for_battery.sole).to have_attributes(amount: 30.33, car_id: nil, origin: 'mcp')
  end

  it 'adds a bonus of the contract that ends in the future' do
    expect(answer(category: 'contract', amount: 120, from: '2026-07-01', to: '2027-06-30')).to include(result: 'created')
  end

  it 'adds a bonus of the wallbox without a configured car' do
    allow(Car).to receive(:configured).and_return([])
    answer(category: 'car', amount: 38.52, **november)

    expect(Bonus.sole).to have_attributes(category: 'car', car_id: nil)
  end

  context 'with two cars' do
    before { allow(Car).to receive(:configured).and_return([1, 2].map { Car.create!(id: it, name: "Car #{it}") }) }

    it 'asks for the car' do
      expect(error(category: 'car', amount: 38.52, **november)).to include('Missing car', '1 (Car 1), 2 (Car 2)')
      expect(Bonus.count).to eq(0)
    end

    it 'takes the given car' do
      answer(category: 'car', car: 2, amount: 38.52, **november)

      expect(Bonus.sole.car_id).to eq(2)
    end

    it 'keeps the car of the entry when a correction repeats only the category' do
      id = answer(category: 'car', car: 2, amount: 38.52, **november)[:entry][:id]
      answer(id:, category: 'car', amount: 40)

      expect(Bonus.sole).to have_attributes(category: 'car', car_id: 2, amount: 40)
    end

    it 'moves the bonus to the other car by its number alone' do
      id = answer(category: 'car', car: 2, amount: 38.52, **november)[:entry][:id]
      answer(id:, car: 1)

      expect(Bonus.sole).to have_attributes(category: 'car', car_id: 1)
    end

    it 'asks for the car when a correction moves the bonus of another consumer' do
      id = answer(**battery)[:entry][:id]

      expect(error(id:, category: 'car')).to include('Missing car')
    end
  end

  context 'with a bonus for the same consumer and period' do
    let!(:bonus) { create_bonus(:battery, Date.new(2026, 11, 1), 30.33) }

    it 'adds nothing, also with another amount' do
      [30.33, 68.84].each do |amount|
        data = answer(**battery, amount:)

        expect(data).to include(result: 'exists')
        expect(data[:entry]).to include(id: bonus.id, amount: 30.33, origin: 'user')
      end
      expect(Bonus.sole).to eq(bonus)
    end

    it 'does not change the entry of the admin by its id' do
      expect(error(id: bonus.id, amount: 20)).to include("No entry #{bonus.id} to change")
    end
  end

  describe 'the id of an earlier answer' do
    let(:id) { answer(**battery)[:entry][:id] }

    it 'changes only what the call gives' do
      expect(answer(id:, amount: 33.3)).to include(result: 'updated', previous: include(amount: 30.33))
      expect(Bonus.sole).to have_attributes(category: 'battery', amount: 33.3, period_start: Date.new(2026, 11, 1), period_end: Date.new(2026, 11, 30))
    end

    it 'moves the bonus to the car and back' do
      Car.create!(id: 1)

      answer(id:, category: 'car')
      expect(Bonus.sole).to have_attributes(category: 'car', car_id: 1)

      answer(id:, category: 'battery')
      expect(Bonus.sole).to have_attributes(category: 'battery', car_id: nil)
    end

    it 'does not move the bonus to a car without the category' do
      Car.create!(id: 1)

      expect(error(id:, car: 1, amount: 33.3)).to include('not to battery')
      expect(Bonus.sole).to have_attributes(category: 'battery', car_id: nil, amount: 30.33)
    end

    it 'sets and removes the note' do
      answer(id:, note: 'SmartConnect')
      expect(Bonus.sole.note).to eq('SmartConnect')

      answer(id:, note: nil)
      expect(Bonus.sole.note).to be_nil
    end
  end

  describe 'the rules of a bonus' do
    it 'names what a new bonus needs' do
      expect(error(category: 'battery', amount: 30.33)).to eq('Missing from, to: they are needed without `id`.')
    end

    it 'rejects a period that is not over' do
      expect(error(**battery, from: '2026-12-01', to: '2026-12-31')).to eq('Nothing was saved: to must be in the past.')
    end

    it 'rejects an amount that is not positive' do
      expect(error(**battery, amount: -5)).to include('amount must be greater than 0')
    end

    it 'rejects a car for another consumer' do
      Car.create!(id: 1)

      expect(error(**battery, car: 1)).to include('not to battery')
    end

    it 'names the consumers of the instance' do
      allow(Bonus).to receive(:assignments).and_return(%w[contract car_1])

      expect(error(**battery)).to eq('This instance has no battery for a bonus. Possible: contract, car.')
    end
  end
end
