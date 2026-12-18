describe Sensor::Chart::OutdoorTempForecast do
  let(:timeframe) { Timeframe.new("#{Date.current}..#{Date.current + 7.days}") }
  let(:chart) { described_class.new(timeframe: timeframe) }

  describe '#type' do
    it 'draws a line' do
      expect(chart.type).to eq('line')
    end
  end

  describe '#use_sql_for_timeframe?' do
    it 'always returns false for InfluxDB usage' do
      expect(chart.use_sql_for_timeframe?).to be false
    end
  end

  describe '#chart_sensor_names' do
    it 'returns configured temperature sensor names' do
      allow(Sensor::Config).to receive(:sensors).and_return(
        [
          double(name: :outdoor_temp),
          double(name: :outdoor_temp_forecast),
          double(name: :other_sensor),
        ],
      )

      expect(chart.chart_sensor_names).to contain_exactly(
        :outdoor_temp,
        :outdoor_temp_forecast,
      )
    end
  end

  describe 'BoundaryAdjuster with edge strategy' do
    let(:boundary_interval) { 15.minutes }

    describe '#call' do
      context 'with future data' do
        let(:future_time) { 1.day.from_now.beginning_of_day + 8.hours }
        let(:series_raw_data) do
          {
            [:outdoor_temp_forecast] => {
              future_time => 5.0,
              future_time + 4.hours => 10.0,
              future_time + 8.hours => 8.0,
            },
          }
        end

        it 'adds boundary before first entry with first value' do
          Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(
            series_raw_data,
          )
          boundary_time = future_time - boundary_interval

          expect(
            series_raw_data[[:outdoor_temp_forecast]][boundary_time],
          ).to eq(5.0)
        end

        it 'adds boundary after last entry with last value' do
          Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(
            series_raw_data,
          )
          last_time = future_time + 8.hours
          boundary_time = last_time + boundary_interval

          expect(
            series_raw_data[[:outdoor_temp_forecast]][boundary_time],
          ).to eq(8.0)
        end

        it 'preserves existing data' do
          Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(
            series_raw_data,
          )

          expect(series_raw_data[[:outdoor_temp_forecast]][future_time]).to eq(
            5.0,
          )
        end

        it 'does not overwrite existing boundaries' do
          boundary_time = future_time - boundary_interval
          series_raw_data[[:outdoor_temp_forecast]][boundary_time] = 99.0

          Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(
            series_raw_data,
          )
          expect(
            series_raw_data[[:outdoor_temp_forecast]][boundary_time],
          ).to eq(99.0)
        end
      end

      context 'with past data' do
        let(:past_time) { 1.day.ago.beginning_of_day + 8.hours }
        let(:series_raw_data) do
          {
            [:outdoor_temp_forecast] => {
              past_time => 5.0,
              past_time + 4.hours => 10.0,
              past_time + 8.hours => 8.0,
            },
          }
        end

        it 'skips boundary before first entry (in the past)' do
          Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(
            series_raw_data,
          )
          boundary_time = past_time - boundary_interval

          expect(
            series_raw_data[[:outdoor_temp_forecast]][boundary_time],
          ).to be_nil
        end

        it 'still adds boundary after last entry' do
          Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(
            series_raw_data,
          )
          last_time = past_time + 8.hours
          boundary_time = last_time + boundary_interval

          expect(
            series_raw_data[[:outdoor_temp_forecast]][boundary_time],
          ).to eq(8.0)
        end
      end

      context 'with empty data' do
        let(:series_raw_data) { { [:outdoor_temp_forecast] => {} } }

        it 'does not add boundaries' do
          Sensor::Forecast::BoundaryAdjuster.add_edge_boundaries!(
            series_raw_data,
          )
          expect(series_raw_data[[:outdoor_temp_forecast]]).to eq({})
        end
      end
    end
  end

  describe '#data' do
    subject(:curve) { chart.data[:datasets].find { it[:id] == 'outdoor_temp_forecast_curve' } }

    let(:now) { Date.new(2026, 3, 10).in_time_zone.change(hour: 9) }
    let(:measured) { { now - 2.hours => 4.0, now - 1.hour => 5.5, now + 1.hour => 99.0 } }
    let(:forecast) { { now - 1.hour => 99.0, now + 1.hour => 7.0, now + 1.day => 12.4 } }

    before do
      travel_to(now)
      allow(chart).to receive_messages(
        chart_sensor_names: described_class::FORECAST_SENSOR_NAMES,
        series: Sensor::Data::Series.new(
          {
            %i[outdoor_temp avg avg] => measured,
            %i[outdoor_temp_forecast avg avg] => forecast,
          },
          timeframe:,
        ),
      )
    end

    it 'joins the measured values up to now and the forecast after them' do
      expect(curve[:data].pluck(:y)).to eq([4.0, 5.5, 7.0, 12.4])
    end

    it 'fills an area below the line as a dataset without a line' do
      area = chart.data[:datasets].find { it[:id] == 'outdoor_temp_forecast_curve_area' }

      expect(area).to include(data: curve[:data], fill: 'start', borderWidth: 0, tooltip: false)
    end

    it 'marks the coldest and the warmest time of the line' do
      expect(chart.options.dig(:plugins, :extremes)).to eq(dataset: 'outdoor_temp_forecast_curve')
    end

    it 'follows the hover over the other charts of the outlook' do
      expect(chart.options.dig(:plugins, :hoverSync)).to eq(group: 'outlook')
    end

    it 'names the current time, as the top chart of the outlook' do
      expect(chart.options.dig(:plugins, :nowLine)).to include(label: I18n.t('outlook.now'), shade: true)
    end

    it 'spans the axis around the values instead of from zero, from tick to tick' do
      y = chart.options.dig(:scales, :y)

      expect(y.values_at(:min, :max)).to eq([0, 15])
      expect(y.dig(:ticks, :stepSize)).to eq(5)
    end

    context 'with a small span below zero' do
      let(:measured) { { now - 1.hour => -3.4 } }
      let(:forecast) { { now + 1.hour => -0.6 } }

      it 'takes a smaller round step' do
        y = chart.options.dig(:scales, :y)

        expect(y.values_at(:min, :max)).to eq([-6, 2])
        expect(y.dig(:ticks, :stepSize)).to eq(2)
      end
    end

    context 'without a value' do
      let(:measured) { {} }
      let(:forecast) { {} }

      it 'has no data' do
        expect(chart.data).to be_nil
      end
    end
  end
end
