describe 'The electricity price in the segment of the grid import' do
  # The bar shows a price that changes within a day alone
  let!(:price) do
    # A save of the price keeps the summaries of the seed (see Price::Invalidation)
    allow(Price::Invalidation).to receive(:price_changed)
    Price.create!(name: :electricity, starts_at: '2021-01-01', amount_per_kwh: 0.32, tier_amounts: [0.12], windows: [{ tier: 2, day_type: 'weekday', from: '13:00', to: '15:00' }])
  end

  before { stub_feature(:finance_charts) }

  # A system spec runs without a transaction
  after { Price.where(id: price.id).delete_all }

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
