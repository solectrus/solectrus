describe 'Top 10' do
  include ActiveSupport::Testing::TimeHelpers

  %w[
    inverter_power
    house_power
    grid_import_power
    grid_export_power
    battery_discharging_power
    battery_charging_power
    wallbox_power
    heatpump_power
  ].each do |sensor|
    describe "#{sensor} sensor" do
      it 'loads top10 pages and allows navigation' do
        # Start with day view
        visit "/top10/day/#{sensor}/sum/desc"
        expect(page.status_code).to eq(200)
        expect(page).to have_text('TAG')

        # Wait for turbo frame to load with chart content
        expect(page).to have_css('#chart-day')
        expect(page).to have_text('1.')

        # Navigate to week
        first('a', text: 'WOCHE').click
        expect(page).to have_current_path("/top10/week/#{sensor}/sum/desc")
        expect(page).to have_css('#chart-week')

        # Navigate to month
        first('a', text: 'MONAT').click
        expect(page).to have_current_path("/top10/month/#{sensor}/sum/desc")
        expect(page).to have_css('#chart-month')

        # Navigate to year
        first('a', text: 'JAHR').click
        expect(page).to have_current_path("/top10/year/#{sensor}/sum/desc")
        expect(page).to have_css('#chart-year')
      end

      it 'allows sorting functionality' do
        visit "/top10/year/#{sensor}/sum/desc"
        # Accept various energy units depending on sensor and values
        expect(page).to have_text(/[kMGT]?Wh/)

        find('button[aria-label="Optionen"]').click
        click_on 'Aufsteigend'
        expect(page).to have_current_path("/top10/year/#{sensor}/sum/asc")

        find('button[aria-label="Optionen"]').click
        click_on 'Absteigend'
        expect(page).to have_current_path("/top10/year/#{sensor}/sum/desc")
      end

      it 'displays chart elements correctly' do
        visit "/top10/day/#{sensor}/sum/desc"
        # Accept both Wh and kWh units depending on value size
        expect(page).to have_text(/[kMGT]?Wh/)

        # Verify chart table exists
        expect(page).to have_css('#chart-day')

        # Verify chart contains data rows
        within '#chart-day' do
          expect(page).to have_css('.table-row', minimum: 1)
        end

        # Verify ranking numbers are present (1., 2., etc.)
        expect(page).to have_text('1.')

        # Verify the chart shows dates and energy values
        expect(page).to have_text(/\d{4}/) # Year pattern
      end
    end
  end

  # A phone has the order among the options beside the sensor select
  it 'switches the order on a phone' do
    driven_by :playwright_mobile
    visit '/top10/year/inverter_power/sum/desc'
    expect(page).to have_css('#chart-year')

    find('button[aria-label="Optionen"]').click
    click_on 'Aufsteigend'
    expect(page).to have_current_path('/top10/year/inverter_power/sum/asc')

    find('button[aria-label="Optionen"]').click
    expect(page).to have_css('[role="group"] a[aria-current="page"]', text: 'Aufsteigend')
  end

  # The bar label is rounded, so the exact value lives in a tooltip
  it 'closes the options with Escape' do
    visit '/top10/year/inverter_power/sum/desc'

    find('button[aria-label="Optionen"]').click
    expect(page).to have_css('button[aria-label="Optionen"][aria-expanded="true"]')
    expect(page).to have_link('Aufsteigend')

    find('button[aria-label="Optionen"]').send_keys(:escape)
    expect(page).to have_css('button[aria-label="Optionen"][aria-expanded="false"]')
    expect(page).to have_no_link('Aufsteigend')
  end

  it 'reveals the exact value on hover' do
    visit '/top10/day/inverter_power/sum/desc'
    expect(page).to have_css('#chart-day')

    first('#chart-day [data-controller="tooltip"]').hover
    expect(page).to have_css('.floating-tooltip.show', text: /\d,\d{3}\s*kWh/)
  end
end
