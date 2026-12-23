# A sponsorship opens pages, so the summaries hold the values before it (see
# Sensor::Config#sensors_for_build)
describe Sensor::Summarizer do
  let(:date) { Date.new(2026, 10, 1) }
  let(:values) { { grid_import_power: 1000, house_power: 1400, house_power_grid: 700, heatpump_power: 400, heatpump_power_grid: 300, wallbox_power: 200, wallbox_power_grid: 100, case_temp: 20, outdoor_temp: 5 } }

  before do
    travel_to Time.zone.local(2026, 10, 10, 12)

    influx_batch do
      (0...288).each do |slot|
        time = date.in_time_zone + (slot * 5).minutes
        values.each { |sensor, value| add_influx_point(name: Sensor::Config.measurement(sensor), fields: { Sensor::Config.field(sensor) => value }, time:) }
      end
    end
  end

  def build(*features)
    stub_feature(*features)
    Summary.delete_all
    Rails.cache.clear
    described_class.call(date)
    SummaryValue.where(date:).pluck(:field, :aggregation, :value).sort
  end

  it 'stores the same values with and without the permission' do
    locked = build
    open = build(:power_splitter, :heatpump)

    expect(locked).to eq(open)
    expect(locked.map(&:first)).to include('house_power_grid', 'heatpump_power_grid', 'wallbox_power_grid')
  end
end
