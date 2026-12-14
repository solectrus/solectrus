require 'rails_helper'

describe Sensor::Forecast::LabelBuilder do
  let(:today_analyzer) { instance_double(Sensor::Forecast::TodayAnalyzer) }
  let(:label_builder) do
    described_class.new(
      forecast_data,
      today_analyzer,
    )
  end

  let(:forecast_data) do
    {
      Date.parse('2024-01-15') => {
        noon_timestamp: Time.zone.parse('2024-01-15 12:00').to_i * 1000,
        total_wh: 25_000,
      },
      Date.parse('2024-01-16') => {
        noon_timestamp: Time.zone.parse('2024-01-16 12:00').to_i * 1000,
        total_wh: 30_000,
      },
    }
  end

  before do
    allow(today_analyzer).to receive_messages(
      past_production?: false,
      show_today?: true,
    )
  end

  describe '#build_labels' do
    subject(:labels) { label_builder.build_labels }

    it 'returns label for each day' do
      expect(labels.size).to eq(2)
    end

    it 'includes noon timestamp' do
      expect(labels.first[:x]).to eq(
        Time.zone.parse('2024-01-15 12:00').to_i * 1000,
      )
    end

    it 'shows the day above its energy' do
      expect(labels.first[:lines].pluck(:text)).to eq([I18n.l(Date.new(2024, 1, 15), format: '%A'), '25', 'kWh'])
    end

    it 'colors the energy like the PV forecast' do
      expect(labels.first[:lines].second[:colorVar]).to eq('--color-signal-positive')
    end

    context 'without the names of the days' do
      subject(:labels) { described_class.new(forecast_data, today_analyzer, day_names: false).build_labels }

      it 'moves the energy up to the place of the name' do
        named = described_class.new(forecast_data, today_analyzer).build_labels.first[:lines].second

        expect(labels.first[:lines].pluck(:text)).to eq(%w[25 kWh])
        expect(labels.first[:lines].first[:offsetY]).to be < named[:offsetY]
      end
    end

    context 'with more than three days' do
      let(:forecast_data) do
        (15..18).to_h do |day|
          date = Date.new(2024, 1, day)
          [date, { noon_timestamp: date.in_time_zone.change(hour: 12).to_i * 1000, total_wh: 25_000 }]
        end
      end

      it 'abbreviates the weekday on a phone and spells it out from md up' do
        day_line = labels.first[:lines].first

        expect(day_line[:text]).to eq(I18n.l(Date.new(2024, 1, 15), format: '%a'))
        expect(day_line.dig(:md, :text)).to eq(I18n.l(Date.new(2024, 1, 15), format: '%A'))
      end
    end

    context 'when total_wh is nil' do
      let(:forecast_data) do
        {
          Date.parse('2024-01-15') => {
            noon_timestamp: Time.zone.parse('2024-01-15 12:00').to_i * 1000,
            total_wh: nil,
          },
        }
      end

      it 'includes only day label without energy labels' do
        expect(labels.first[:lines].size).to eq(1)
      end
    end

    context 'when date is today with past production' do
      let(:forecast_data) do
        {
          Date.current => {
            noon_timestamp:
              Time.zone.parse("#{Date.current} 12:00").to_i * 1000,
            total_wh: 15_000,
          },
          Date.tomorrow => {
            noon_timestamp:
              Time.zone.parse("#{Date.tomorrow} 12:00").to_i * 1000,
            total_wh: 20_000,
          },
        }
      end

      before do
        allow(today_analyzer).to receive_messages(
          past_production?: true,
          show_today?: true,
          total_wh: 15_000,
        )
      end

      it 'shows total kWh label for today' do
        today_label = labels.first[:lines].find { |l| l[:text]&.include?('15') }
        expect(today_label).to be_present
      end

      it 'names today and tomorrow' do
        expect(labels.map { it[:lines].first[:text] }).to eq(
          [I18n.t('forecast.today'), I18n.t('forecast.tomorrow')],
        )
      end
    end
  end
end
