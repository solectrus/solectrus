describe McpServer::Tools::SetOffsiteSession do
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

  # The address keeps its text without Nominatim. The lookup is the one of
  # the form (see ChargingSession::AddressLookup).
  before { allow(Place::Nominatim).to receive(:enabled?).and_return(false) }

  let!(:car) { Car.create!(id: 1, active_from: Date.new(2025, 1, 1)) }
  let(:receipt) do
    { car: 1, started_at: '2026-06-15T10:00:00+02:00', ended_at: '2026-06-15T10:40:00+02:00', kwh: 31.2, cost: 18.4, provider: 'Provider A', address: 'Main Street 15, 12345 Town' }
  end

  it 'needs the admin to allow writing' do
    expect(described_class.available?).to be(false)

    Setting.mcp_write = true
    expect(described_class.available?).to be(true)
  end

  it 'adds a charge, marked as written over MCP' do
    data = answer(**receipt)

    expect(data).to include(result: 'created')
    expect(data[:entry]).to include(car: 1, kwh: 31.2, cost: 18.4, provider: 'Provider A')
    expect(ChargingSession.offsite.sole).to have_attributes(origin: 'mcp', assigned_manually: true, started_at: Time.zone.parse('2026-06-15T08:00:00Z'))
  end

  context 'with a rise of the state of charge in the time' do
    before do
      Sensor::Config.setup(ENV.to_h.merge('INFLUX_SENSOR_CAR_ODOMETER_1' => 'Trabant:odometer'))
      influx_batch do
        [['09:00', 19], ['09:55', 19], ['10:20', 50], ['10:40', 80], ['11:30', 80]].each do |time, soc|
          add_influx_point(name: 'Trabant', fields: { 'soc' => soc }, time: Time.zone.parse("2026-06-15T#{time}:00+02:00"))
        end
      end
      Summary.create!(date: Date.new(2026, 6, 15))
    end

    after { Sensor::Config.setup(ENV) }

    it 'gives a new charge its state of charge at once' do
      data = answer(**receipt)

      expect(data[:entry]).to include(soc_from: 19.0, soc_to: 80.0)
      expect(ChargingSession.offsite.sole).to have_attributes(soc_from: 19, soc_to: 80)
    end
  end

  describe 'the location' do
    it 'keeps the address, but gives it back only while locations are allowed' do
      expect(answer(**receipt)[:entry]).not_to include(:address, :latitude, :longitude)
      expect(ChargingSession.offsite.sole.address).to eq('Main Street 15, 12345 Town')

      Setting.mcp_locations = true
      expect(answer(**receipt)[:entry]).to include(address: 'Main Street 15, 12345 Town')
    end

    context 'with Nominatim' do
      before do
        allow(Place::Nominatim).to receive(:enabled?).and_return(true)
        allow(Place).to receive(:search).and_return(
          Place.new(latitude: 50.5, longitude: 6.2, geocoding: { 'address' => { 'country_code' => 'de', 'postcode' => '54321', 'town' => 'Other Town', 'road' => 'Main Street', 'house_number' => '15' } }),
        )
      end

      it 'keeps the address, and gives the found address beside it' do
        Setting.mcp_locations = true
        data = answer(**receipt)

        expect(data[:entry]).to include(address: 'Main Street 15, 12345 Town', found_address: 'DE-54321 Other Town, Main Street 15', latitude: 50.5, longitude: 6.2)
      end

      it 'gives no found address while locations are not allowed' do
        expect(answer(**receipt)[:entry]).not_to include(:found_address)
      end

      it 'gives no hint for an address that is found' do
        expect(answer(**receipt)).not_to include(:hint)
      end

      it 'keeps an address that is not found as text, and tells it' do
        allow(Place).to receive(:search).and_return(nil)
        data = answer(**receipt, address: 'A1 --, 12345 Town')

        expect(data).to include(result: 'created', hint: include('no street or building was found'))
        expect(ChargingSession.offsite.sole).to have_attributes(address: 'A1 --, 12345 Town', location: nil)
      end

      it 'changes the rest of a charge with an address that is not found' do
        allow(Place).to receive(:search).and_return(nil)
        id = answer(**receipt)[:entry][:id]

        expect(answer(id:, cost: 20)).to include(result: 'updated')
        expect(ChargingSession.find(id)).to have_attributes(cost: 20, address: receipt[:address])
      end

      it 'saves nothing while Nominatim does not answer' do
        allow(Place).to receive(:search).and_raise(Place::Nominatim::Unavailable)

        expect(error(**receipt)).to include('Nothing was saved', 'OpenStreetMap does not answer')
        expect(ChargingSession.count).to eq(0)
      end
    end
  end

  context 'with a proposal in the time' do
    let!(:proposal) do
      ChargingSession.insert!({ kind: 'offsite', origin: 'detection', car_id: car.id, started_at: Time.zone.parse('2026-06-15T07:50:00Z'), ended_at: Time.zone.parse('2026-06-15T08:50:00Z'), soc_from: 30, soc_to: 70, kwh: 28 }) # rubocop:disable Rails/SkipsModelValidations
      ChargingSession.sole
    end

    it 'completes and accepts the proposal, and keeps its state of charge' do
      data = answer(**receipt)

      expect(data).to include(result: 'accepted')
      expect(data[:previous]).to include(kwh: 28.0)
      expect(data[:entry]).to include(soc_from: 30.0, soc_to: 70.0, kwh: 31.2)
      expect(proposal.reload).to have_attributes(origin: 'mcp', assigned_manually: true, cost: 18.4)
    end

    it 'accepts the proposal by its id, and a second call changes nothing' do
      expect(answer(**receipt, id: proposal.id)).to include(result: 'accepted')
      expect(proposal.reload).to have_attributes(origin: 'mcp', assigned_manually: true, cost: 18.4, soc_from: 30)

      expect(answer(**receipt, id: proposal.id)).to include(result: 'unchanged')
    end

    it 'keeps the car and the time of the proposal when the call gives its id alone' do
      expect(answer(id: proposal.id, kwh: 31.2, cost: 18.4)).to include(result: 'accepted')
      expect(proposal.reload).to have_attributes(car_id: 1, started_at: Time.zone.parse('2026-06-15T07:50:00Z'), kwh: 31.2)
    end

    it 'rejects the id of a proposal at another time, and keeps each proposal' do
      other = proposal.dup.tap { it.assign_attributes(started_at: proposal.started_at + 8.hours, ended_at: proposal.ended_at + 8.hours) }
      other.save!(validate: false)
      other.update_columns(assigned_manually: false) # rubocop:disable Rails/SkipsModelValidations

      expect(error(**receipt, id: other.id)).to include("proposal #{other.id} is a charge of car 1 at 2026-06-15T17:50:00+02:00")
      expect(ChargingSession.proposals).to contain_exactly(proposal, other)
    end

    it 'rejects the id of a proposal of another car' do
      Car.create!(id: 2, active_from: Date.new(2025, 1, 1))
      allow(Car).to receive(:configured).and_return(Car.find([1, 2]))

      expect(error(**receipt, car: 2, id: proposal.id)).to include('does not fit the car or the time')
      expect(proposal.reload).to be_proposal
    end

    it 'needs the cost to accept the proposal by its id' do
      expect(error(id: proposal.id, kwh: 31.2)).to include("cost can't be blank")
      expect(proposal.reload).to be_proposal
    end

    it 'does not accept a dismissed proposal by its id' do
      proposal.dismiss!

      expect(error(**receipt, id: proposal.id)).to include("No entry #{proposal.id} to change")
    end

    it 'finds the proposal by its time for an id of null' do
      expect { described_class.input_schema.validate_arguments({ **receipt, id: nil }) }.not_to raise_error
      expect(answer(**receipt, id: nil)).to include(result: 'accepted')
    end
  end

  context 'with a charge in the time' do
    let!(:entered) do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.parse('2026-06-15T08:00:00Z'), ended_at: Time.zone.parse('2026-06-15T08:40:00Z'), kwh: 30, cost: 18.4, note: 'Trip')
    end

    it 'changes the charge, keeps what the call leaves out, and gives the previous one' do
      data = answer(**receipt.except(:address))

      expect(data).to include(result: 'updated')
      expect(data[:previous]).to include(kwh: 30.0)
      expect(entered.reload).to have_attributes(kwh: 31.2, note: 'Trip', origin: 'mcp')
    end

    it 'changes nothing for the same values' do
      data = answer(car: 1, started_at: '2026-06-15T10:00:00+02:00', kwh: 30, cost: 18.4)

      expect(data).to include(result: 'unchanged')
      expect(entered.reload.origin).to eq('user')
    end
  end

  context 'with an equal charge at another time of the day' do
    let!(:entered) do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.parse('2026-06-15T14:00:00Z'), ended_at: Time.zone.parse('2026-06-15T14:40:00Z'), kwh: 31.2, cost: 18.4)
    end

    it 'adds nothing and names the charge' do
      data = answer(**receipt)

      expect(data).to include(result: 'exists', hint: include('`id`'))
      expect(data[:entry]).to include(id: entered.id)
      expect(ChargingSession.sole).to have_attributes(origin: 'user', started_at: entered.started_at)
    end

    it 'adds a charge with another cost' do
      expect(answer(**receipt, cost: 18.5)).to include(result: 'created')
    end

    it 'accepts a proposal in the time of the receipt, because that is a charge of its own' do
      ChargingSession.insert!({ kind: 'offsite', origin: 'detection', car_id: car.id, started_at: Time.zone.parse('2026-06-15T07:50:00Z'), ended_at: Time.zone.parse('2026-06-15T08:50:00Z') }) # rubocop:disable Rails/SkipsModelValidations

      expect(answer(**receipt)).to include(result: 'accepted')
    end
  end

  # Both charges of a trip can stand within PROPOSAL_MARGIN (see
  # ChargingSession::Proposal#blocks?)
  context 'with an equal charge beside a proposal that only the margin reaches' do
    before do
      ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.parse('2026-06-15T07:20:00Z'), ended_at: Time.zone.parse('2026-06-15T07:55:00Z'), kwh: 31.2, cost: 18.4)
      ChargingSession.insert!({ kind: 'offsite', origin: 'detection', car_id: car.id, started_at: Time.zone.parse('2026-06-15T06:20:00Z'), ended_at: Time.zone.parse('2026-06-15T07:10:00Z'), soc_from: 30, soc_to: 70, kwh: 28 }) # rubocop:disable Rails/SkipsModelValidations
    end

    it 'names the charge, and keeps the proposal' do
      expect(answer(**receipt)).to include(result: 'exists')
      expect(ChargingSession.proposals.sole).to have_attributes(kwh: 28, cost: nil)
    end

    it 'accepts the proposal for a charge with another cost' do
      expect(answer(**receipt, cost: 18.5)).to include(result: 'accepted')
    end
  end

  it 'names what a new charge needs without an id' do
    expect(error(**receipt.except(:car, :started_at))).to eq('Missing car, started_at: they are needed without `id`.')
    expect(ChargingSession.count).to eq(0)
  end

  describe 'the id of an earlier answer' do
    it 'moves a charge of the agent to another time' do
      id = answer(**receipt)[:entry][:id]

      data = answer(**receipt, started_at: '2026-06-15T11:00:00+02:00', ended_at: '2026-06-15T11:40:00+02:00', id:)

      expect(data).to include(result: 'updated')
      expect(ChargingSession.find(id)).to have_attributes(started_at: Time.zone.parse('2026-06-15T09:00:00Z'), origin: 'mcp')
    end

    it 'changes only what the call gives, and keeps the car and the time' do
      id = answer(**receipt)[:entry][:id]

      data = answer(id:, provider: 'Provider B', power_type: 'dc')

      expect(data).to include(result: 'updated')
      expect(ChargingSession.find(id)).to have_attributes(car_id: 1, started_at: Time.zone.parse('2026-06-15T08:00:00Z'), kwh: 31.2, provider: 'Provider B', power_type: 'dc')
    end

    it 'moves a charge to another car, and the previous entry names the old one' do
      Car.create!(id: 2, active_from: Date.new(2025, 1, 1))
      allow(Car).to receive(:configured).and_return(Car.find([1, 2]))
      id = answer(**receipt)[:entry][:id]

      data = answer(id:, car: 2)

      expect(data[:previous]).to include(car: 1)
      expect(data[:entry]).to include(car: 2)
    end

    it 'answers unchanged for an id without anything to change' do
      id = answer(**receipt)[:entry][:id]

      expect(answer(id:)).to include(result: 'unchanged')
    end

    it 'does not change a charge of the admin' do
      entered = ChargingSession.create!(kind: :offsite, origin: :user, car:, started_at: Time.zone.parse('2026-06-14T08:00:00Z'), kwh: 30, cost: 18.4)

      expect(error(**receipt, id: entered.id)).to include("No entry #{entered.id} to change")
      expect(entered.reload.kwh).to eq(30)
    end
  end

  describe 'the rules of a charge' do
    it 'needs the energy and the cost of a new charge' do
      expect(error(car: 1, started_at: '2026-06-15T10:00:00+02:00')).to include('kwh can\'t be blank', 'cost can\'t be blank')
    end

    it 'rejects a time without its offset' do
      expect(error(**receipt, started_at: '2026-06-15T10:00:00')).to include('Invalid started_at', 'offset')
    end

    it 'rejects an impossible date' do
      expect(error(**receipt, started_at: '2026-02-30T10:00:00+01:00')).to include('Invalid started_at')
    end

    it 'rejects a charge in the future' do
      expect(error(**receipt, started_at: 1.day.from_now.iso8601, ended_at: 2.days.from_now.iso8601)).to include('started_at')
    end

    it 'names the cars for an unknown one' do
      expect(error(**receipt, car: 3)).to include('Unknown car 3', '1 (')
    end
  end
end
