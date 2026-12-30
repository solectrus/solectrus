# == Schema Information
#
# Table name: bonuses
#
#  id           :bigint           not null, primary key
#  amount       :decimal(10, 2)   not null
#  category     :string           not null
#  note         :string
#  origin       :string           default("user"), not null
#  period_end   :date             not null
#  period_start :date             not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  car_id       :integer
#
# Indexes
#
#  index_bonuses_on_car_id  (car_id)
#
# Foreign Keys
#
#  fk_rails_...  (car_id => cars.id)
#
describe Bonus do
  before do
    stub_feature(:heatpump, :car, :power_splitter)
    travel_to Time.zone.local(2025, 3, 10, 12)
  end

  let(:car) { Car.configured.first }
  let(:february) { Date.new(2025, 2, 1) }

  def build(**) = described_class.new(assignment: 'battery', period_start: '2025-02-01', period_end: '2025-02-28', amount: 10, **)

  describe 'the period' do
    def contract(**) = build(assignment: 'contract', **)

    it 'can have any days, like a billing from the 12th to the 11th' do
      bonus = build(period_start: '2025-01-12', period_end: '2025-02-11').tap(&:save!)

      expect(bonus.period).to eq(Date.new(2025, 1, 12)..Date.new(2025, 2, 11))
      expect(bonus).not_to be_whole_months
      expect(build).to be_whole_months
    end

    it 'must be over for a consumer, but not for the contract' do
      expect(build(period_end: '2025-03-09')).to be_valid
      expect(build(period_end: '2025-03-10')).not_to be_valid
      expect(contract(period_end: '2026-01-31')).to be_valid
    end

    it 'starts today at the latest' do
      expect(contract(period_start: '2025-03-10', period_end: '2026-03-09')).to be_valid
      expect(contract(period_start: '2025-03-11', period_end: '2026-03-09')).not_to be_valid
    end

    it 'does not start before the month of the installation' do
      expect(build(period_start: '2020-11-01')).to be_valid
      expect(build(period_start: '2020-10-31')).not_to be_valid
    end

    # No day before the installation has a summary, so the amount would count
    # nowhere
    it 'does not end before the installation' do
      expect(build(period_start: '2020-11-01', period_end: '2020-11-27')).to be_valid
      expect(contract(period_start: '2020-11-01', period_end: '2020-11-27')).to be_valid

      bonus = build(period_start: '2020-11-01', period_end: '2020-11-26')
      expect(bonus).not_to be_valid
      expect(bonus.errors[:period_end]).to eq(['cannot be before the installation'])
      expect(contract(period_start: '2020-11-01', period_end: '2020-11-26')).not_to be_valid
    end

    it 'has an end that is not before its start' do
      expect(build(period_end: '2025-02-01')).to be_valid
      expect(build(period_end: '2025-01-31')).not_to be_valid
      expect(build(period_end: nil)).not_to be_valid
    end

    it 'must be over as soon as the bonus belongs to a consumer' do
      bonus = contract(period_end: '2026-01-31').tap(&:save!)
      bonus.assignment = 'battery'

      expect(bonus).not_to be_valid
    end
  end

  # The bonuses that touch the dates bring their whole period along
  it 'extends dates by the period of each bonus of a consumer' do
    build(period_start: '2025-01-12', period_end: '2025-02-11').save!
    build(period_start: '2025-02-12', period_end: '2025-02-20').save!
    contract_year = build(assignment: 'contract', period_end: '2026-01-31')
    contract_year.save!

    expect(described_class.days_to_build(february..Date.new(2025, 2, 2))).to eq(Date.new(2025, 1, 12)..Date.new(2025, 2, 11))
    expect(described_class.days_to_build(Date.new(2025, 2, 10)..Date.new(2025, 2, 15))).to eq(Date.new(2025, 1, 12)..Date.new(2025, 2, 20))
    expect(described_class.days_to_build(Date.new(2025, 2, 25)..Date.new(2025, 2, 26))).to eq(Date.new(2025, 2, 25)..Date.new(2025, 2, 26))
    expect(described_class.any_in?(Date.new(2025, 2, 20)..Date.new(2025, 2, 26))).to be(true)
    expect(described_class.any_in?(Date.new(2025, 2, 21)..Date.new(2025, 2, 26))).to be(false)
  end

  describe 'the assignment' do
    it 'names the category and the car' do
      expect(build(assignment: "car_#{car.id}")).to have_attributes(category: 'car', car_id: car.id, assignment: "car_#{car.id}")
      expect(build(assignment: 'battery')).to have_attributes(category: 'battery', car_id: nil, assignment: 'battery')
    end

    it 'is required' do
      bonus = build(assignment: '')

      expect(bonus).not_to be_valid
      expect(bonus.errors[:assignment]).to be_present
    end

    it 'offers each consumer and the contract, also without a sponsorship' do
      expected = ['contract', *Car.configured.map { "car_#{it.id}" }, 'heatpump', 'battery']
      expect(described_class.assignments).to eq(expected)

      stub_feature
      expect(described_class.assignments).to eq(expected)
      expect(build(assignment: 'battery')).to be_valid
    end

    context 'with a part of the consumers' do
      before { Sensor::Config.setup(ENV.to_h.except(*removed)) }

      after { Sensor::Config.setup(ENV) }

      context 'without a heat pump and a battery' do
        let(:removed) { %w[INFLUX_SENSOR_HEATPUMP_POWER INFLUX_SENSOR_BATTERY_CHARGING_POWER] }

        it 'offers the others' do
          expect(described_class.assignments).to eq(['contract', *Car.configured.map { "car_#{it.id}" }])
          expect(build(assignment: 'heatpump')).not_to be_valid
        end
      end

      context 'with a wallbox alone' do
        let(:removed) { ENV.keys.grep(/\AINFLUX_SENSOR_(CAR_|HEATPUMP_POWER|BATTERY_CHARGING_POWER)/) }

        it 'offers the car without a number' do
          expect(described_class.assignments).to eq(%w[contract car])
          expect(build(assignment: 'car').tap(&:save!)).to have_attributes(category: 'car', car_id: nil, assignment: 'car', assignment_name: 'Electric vehicle')
        end
      end
    end
  end

  it 'refuses an amount of zero or below' do
    expect(build(amount: 0)).not_to be_valid
    expect(build(amount: -5)).not_to be_valid
  end

  # The database refuses what a write past the model could leave behind
  it 'keeps a car out of the bonus of another consumer' do
    expect { described_class.new(category: 'battery', car:, period_start: february, period_end: february, amount: 10).save!(validate: false) }
      .to raise_error(ActiveRecord::StatementInvalid, /bonuses_car/)
  end

  it 'refuses a car that was not in use in the period' do
    car.update!(active_from: Date.new(2025, 3, 1))

    expect(build(assignment: "car_#{car.id}")).not_to be_valid
  end

  # A build of the summaries writes charging sessions as well
  it 'waits for a build of the summaries' do
    allow(Price::Invalidation).to receive(:lock)

    bonus = build.tap(&:save!)
    expect(Price::Invalidation).to have_received(:lock).once

    bonus.destroy!
    expect(Price::Invalidation).to have_received(:lock).twice
  end

  it 'is in use as soon as there is one' do
    expect { build.save! }.to change(described_class, :in_use?).from(false).to(true)
    expect { described_class.sole.destroy! }.to change(described_class, :in_use?).to(false)
  end

  it 'keeps a bonus of the contract apart from the ones of the consumers' do
    expect { build(assignment: 'contract', period_end: '2025-02-28').save! }.to change(described_class, :contract_in_use?).from(false).to(true)
    expect(described_class).not_to be_in_use
  end
end
