describe 'The electricity price in the segment of the grid import' do
  before do
    stub_feature(:finance_charts)
    Price.create!(name: :electricity, starts_at: '2020-01-01', amount_per_kwh: 0.32)
  end

  # The segment is a link to the chart of the grid import. A click with the
  # middle button fires no click, so the price takes the auxclick, or the
  # browser opens the link of the segment.
  it 'opens the chart of the price in a new tab on a click with the middle button' do
    visit '/house_power/2022'
    rate = find('.rate[role=link]', visible: :all)

    page.driver.with_playwright_page do |pw|
      # The seed gives the grid import a segment below the height of the price
      pw.add_style_tag(content: '.segment .rate { display: block !important }')
      popup = pw.expect_popup { pw.locator('.rate[role=link]').first.click(button: 'middle') }

      expect(popup.url).to include(rate['data-href'])
    end
  end
end
