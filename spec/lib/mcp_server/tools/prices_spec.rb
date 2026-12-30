describe McpServer::Tools::Prices do
  before do
    Price.create!(name: 'electricity', starts_at: '2024-01-01', amount_per_kwh: 0.30)
    Price.create!(
      name: 'electricity',
      starts_at: '2025-01-01',
      amount_per_kwh: 0.35,
      note: 'New contract',
    )
    Price.create!(name: 'feed_in', starts_at: '2024-01-01', amount_per_kwh: 0.08)
  end

  describe '.call' do
    def prices(**)
      response = described_class.call(server_context: nil, **)

      JSON.parse(response.content.first[:text], symbolize_names: true)[:prices]
    end

    def electricity(**)
      prices(**).find { _1[:name] == 'electricity' }
    end

    it 'returns the price effective on the given date plus history' do
      response = described_class.call(server_context: nil, date: '2025-06-15')

      expect(response.error?).to be(false)
      data = JSON.parse(response.content.first[:text], symbolize_names: true)

      electricity = data[:prices].find { _1[:name] == 'electricity' }
      expect(electricity[:effective]).to eq(0.35)
      expect(electricity[:unit_per_kwh]).to eq("#{Rails.configuration.x.currency}/kWh")
      expect(electricity[:history].pluck(:value)).to include(0.35, 0.30)

      latest = electricity[:history].find { _1[:starts_at] == '2025-01-01' }
      expect(latest[:note]).to eq('New contract')

      feed_in = data[:prices].find { _1[:name] == 'feed_in' }
      expect(feed_in[:effective]).to eq(0.08)
    end

    context 'with tiers' do
      before do
        Price.find_by!(name: 'electricity', starts_at: '2025-01-01').update!(
          tier_amounts: [0.22],
          tier_labels: %w[HT NT],
          holidays: %w[12-25 easter+1],
          windows: [
            { tier: 2, day_type: 'weekday', from: '22:00', to: '24:00', months: [1, 2] },
            { tier: 2, day_type: 'sunday', from: '00:00', to: '24:00' },
          ],
        )
      end

      it 'reports each tier with its windows, and the holidays of the price' do
        response = described_class.call(server_context: nil, date: '2025-06-15')
        data = JSON.parse(response.content.first[:text], symbolize_names: true)
        entry = data[:prices].find { _1[:name] == 'electricity' }

        expect(entry[:effective]).to eq(0.35)
        expect(entry[:effective_tiers]).to eq(
          [
            { tier: 1, value: 0.35, label: 'HT' },
            {
              tier: 2,
              value: 0.22,
              label: 'NT',
              windows: [{ days: 'weekday', from: '22:00', to: '24:00', months: [1, 2] }, { days: 'sunday', from: '00:00', to: '24:00' }],
            },
          ],
        )
        expect(entry[:history].find { _1[:starts_at] == '2024-01-01' }).not_to have_key(:tiers)
        expect(entry[:effective_holidays]).to eq(%w[easter+1 12-25])
      end

      it 'reports the amounts of some months, and the ones of the month of the date as effective' do
              Price.find_by!(name: 'electricity', starts_at: '2025-01-01').update!(season_amounts: { '11' => [0.4, nil], '12' => [0.4, nil] })

              entry = electricity(date: '2025-11-15')
              history = entry[:history].find { _1[:starts_at] == '2025-01-01' }

              expect(entry[:effective]).to eq(0.4)
              expect(entry[:effective_tiers].pluck(:value)).to eq([0.4, 0.22])
              expect(entry).not_to have_key(:seasons)
              expect(history[:value]).to eq(0.35)
              expect(history[:seasons]).to eq([{ months: [11, 12], values: [0.4] }])
              expect(electricity(date: '2025-06-15')[:effective]).to eq(0.35)
      end

      it 'reports an empty list of holidays' do
        Price.find_by!(name: 'electricity', starts_at: '2025-01-01').update!(holidays: [])

        response = described_class.call(server_context: nil, date: '2025-06-15')
        data = JSON.parse(response.content.first[:text], symbolize_names: true)
        entry = data[:prices].find { _1[:name] == 'electricity' }

        expect(entry[:effective_holidays]).to eq([])
      end
    end

    context 'with a base fee' do
      before do
        Price
          .find_by!(name: 'electricity', starts_at: '2025-01-01')
          .update!(amount_per_month: 12.5)
      end

      it 'reports the base fee next to the rate per kWh' do
        entry = electricity(date: '2025-06-15')
        latest = entry[:history].find { _1[:starts_at] == '2025-01-01' }

        expect(entry[:effective_base_fee_per_month]).to eq(12.5)
        expect(latest[:base_fee_per_month]).to eq(12.5)
      end

      it 'omits the base fee where a tariff has none' do
        history = electricity(date: '2025-06-15')[:history]
        older = history.find { _1[:starts_at] == '2024-01-01' }
        expect(older).not_to have_key(:base_fee_per_month)

        feed_in = prices(date: '2025-06-15').find { _1[:name] == 'feed_in' }
        expect(feed_in).not_to have_key(:effective_base_fee_per_month)
      end
    end

    it 'reports the flat reduction of the grid fee, without a value' do
      Price.create!(name: :grid_fee, starts_at: '2025-01-01', reduction_per_year: 121)
      grid_fee = prices(date: '2025-06-15').find { it[:name] == 'grid_fee' }

      expect(grid_fee).to include(effective: nil, effective_reduction_per_year: 121)
      expect(grid_fee[:history].sole).to include(value: nil, reduction_per_year: 121)
      expect(electricity(date: '2025-06-15')).not_to have_key(:effective_reduction_per_year)
    end

    # "current" claimed today's tariff for a value that follows `date`, so a
    # question about 2024 came back labelled as the price now.
    it 'names the value after the date it belongs to, not after today' do
      response = described_class.call(server_context: nil, date: '2024-06-15')

      data = JSON.parse(response.content.first[:text], symbolize_names: true)
      electricity = data[:prices].find { _1[:name] == 'electricity' }

      expect(electricity).not_to have_key(:current)
      expect(electricity[:effective]).to eq(0.30)
      expect(data[:date]).to eq('2024-06-15')
    end

    # A date before the first configured tariff has no price to be effective,
    # and the tool says so instead of reaching forward to the oldest entry.
    # The description now states this, so the behaviour is pinned next to it.
    it 'reports null where the history begins after the date' do
      before_any_price = (Price.minimum(:starts_at) - 1.day).iso8601
      response = described_class.call(server_context: nil, date: before_any_price)

      data = JSON.parse(response.content.first[:text], symbolize_names: true)
      electricity = data[:prices].find { _1[:name] == 'electricity' }

      expect(electricity).to have_key(:effective)
      expect(electricity[:effective]).to be_nil
    end

    it 'sorts the history by value and limits it' do
      response =
        described_class.call(
          server_context: nil,
          sort: 'value',
          order: 'desc',
          limit: 1,
        )

      data = JSON.parse(response.content.first[:text], symbolize_names: true)
      expect(data).to include(sort: 'value', order: 'desc', limit: 1)

      electricity = data[:prices].find { _1[:name] == 'electricity' }
      expect(electricity[:history].size).to eq(1)
      expect(electricity[:history].first[:value]).to eq(0.35)
      # effective is still derived from the full history, not the limited slice
      expect(electricity[:effective]).to eq(0.35)
    end

    context 'with a dynamic price' do
      before { Price.create!(name: 'electricity', starts_at: '2025-06-01', dynamic: true, spot_factor: 1.19, spot_surcharge: 0.15) }

      it 'names the sensor of the rates instead of a value' do
        price = electricity(date: '2025-06-15')

        expect(price[:effective]).to be_nil
        expect(price[:effective_price_sensor]).to eq('public_grid_price')
        expect(price[:history].first).to include(dynamic: true, price_sensor: 'public_grid_price', spot_factor: 1.19, spot_surcharge: 0.15, value: nil)
        expect(price[:history].second).not_to have_key(:dynamic)
      end

      # A mean of the rates is not the price paid, so no total
      it 'offers the sensor for its current value and its curve alone' do
        expect(McpServer::SupportedTools.code(Sensor::Registry[:electricity_price_1])).to eq('cs')
      end

      it 'leaves the sensor out for a date with a fixed price' do
        expect(electricity(date: '2025-03-01')).not_to have_key(:effective_price_sensor)
      end

      it 'sorts the dynamic entry by value after the fixed ones, in either order' do
        descending = electricity(date: '2025-06-15', sort: 'value')[:history].pluck(:value)
        ascending = electricity(date: '2025-06-15', sort: 'value', order: 'asc')[:history].pluck(:value)

        expect(descending.first(2)).to eq([0.35, 0.3])
        expect(descending.last).to be_nil
        expect(ascending.last(2)).to eq([0.35, nil])
      end
    end

    it 'clamps the limit into 1..100' do
      response = described_class.call(server_context: nil, limit: 0)

      data = JSON.parse(response.content.first[:text], symbolize_names: true)
      expect(data[:limit]).to eq(1)
      expect(data[:prices].first[:history].size).to eq(1)
    end

    it 'defaults to today when no date is given' do
      response = described_class.call(server_context: nil)

      data = JSON.parse(response.content.first[:text], symbolize_names: true)
      expect(data[:date]).to eq(Date.current.iso8601)
    end

    it 'reports an invalid date' do
      response = described_class.call(server_context: nil, date: 'not-a-date')

      expect(response.error?).to be(true)
      expect(response.content.first[:text]).to include('Invalid date')
    end

    # The history used to be cut from the newest end regardless of `date`, so a
    # question about 2024 came back with `effective` from 2024 next to a list
    # holding only 2025 - the number above the list appeared nowhere in it.
    context 'with a date the history reaches past' do
      it 'cuts the history at the date, not at the newest entry' do
        entry = electricity(date: '2024-06-15', limit: 1)

        expect(entry[:effective]).to eq(0.30)
        expect(entry[:history].pluck(:starts_at)).to eq(%w[2024-01-01])
      end

      it 'keeps `effective` in the history even at a limit of 1' do
        entry = electricity(date: '2024-06-15', limit: 1)

        expect(entry[:history].pluck(:value)).to include(entry[:effective])
      end

      # The tariff of today is a change after the date, but no scheduled one
      it 'lists a change after the date that is in force by today as later' do
        entry = electricity(date: '2024-06-15')

        expect(entry[:history].pluck(:starts_at)).not_to include('2025-01-01')
        expect(entry[:later].pluck(:starts_at)).to eq(%w[2025-01-01])
        expect(entry).not_to have_key(:upcoming)
      end

      context 'with a change after today' do
        let(:scheduled) { Date.current.next_month.beginning_of_month }

        before { Price.create!(name: 'electricity', starts_at: scheduled, amount_per_kwh: 0.40) }

        it 'lists it as upcoming, also for a past date' do
          entry = electricity(date: '2024-06-15')

          expect(entry[:later].pluck(:starts_at)).to eq(%w[2025-01-01])
          expect(entry[:upcoming].pluck(:starts_at)).to eq([scheduled.iso8601])
        end

        it 'lists nothing as later for today' do
          entry = electricity

          expect(entry).not_to have_key(:later)
          expect(entry[:upcoming].pluck(:starts_at)).to eq([scheduled.iso8601])
        end
      end

      it 'omits `later` and `upcoming` where nothing changed' do
        entry = electricity(date: '2025-06-15')

        expect(entry).not_to have_key(:later)
        expect(entry).not_to have_key(:upcoming)
      end

      it 'still orders what it kept' do
        dates = electricity(date: '2025-06-15', order: 'asc')[:history].pluck(:starts_at)

        expect(dates).to eq(dates.sort)
        expect(dates.last).to eq('2025-01-01')
      end
    end
  end
end
