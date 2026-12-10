describe 'Outlook' do
  it 'displays the outlook with its charts' do
    visit '/outlook'

    expect(page).to have_current_path('/outlook')
    expect(page.title).to include('Ausblick')

    # Check that navigation links are present
    expect(page).to have_link('Aktuell')
    expect(page).to have_link('Tag')
    expect(page).to have_link('Woche')
    expect(page).to have_link('Monat')
    expect(page).to have_link('Jahr')
    expect(page).to have_link('Gesamt')

    # Check that the timeframe navigation of the outlook is present
    expect(page).to have_css('#outlook-timeframe')

    # The page shows today and tomorrow first
    expect(page).to have_text('Heute und morgen')

    # Check that the inverter power forecast chart is loaded and displayed
    within('#inverter-power-forecast-chart') do
      expect(page).to have_css('canvas')
    end

    # Check that the outdoor temperature forecast chart is loaded and displayed
    within('#outdoor-temp-forecast-chart') do
      expect(page).to have_css('canvas')
    end
  end

  it 'switches between today and tomorrow and the full outlook' do
    visit '/outlook'

    within('#outlook-timeframe') { find('a[data-nav=next]').click }

    expect(page).to have_current_path('/outlook/full')
    expect(page).to have_text('Die nächsten 3 Tage')

    within('#outlook-timeframe') { find('a[data-nav=prev]').click }

    expect(page).to have_current_path('/outlook')
    expect(page).to have_text('Heute und morgen')
  end

  it 'navigates to day view from the outlook' do
    visit '/outlook'

    # Find and click the "TAG" link
    first('a', text: 'TAG').click

    expect(page).to have_current_path('/inverter_power/day')
    expect(page).to have_css('#stats-day')
  end
end
