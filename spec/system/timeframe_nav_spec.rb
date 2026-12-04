describe 'Timeframe navigation' do
  before { stub_feature(:relative_timeframe) }

  # Measured in the browser on each call: a handle from `find` can point to a
  # tab bar that the chart frame has replaced in the meantime.
  def tab_bar_height
    page.evaluate_script(
      %(document.querySelector('nav[data-tabs]').getBoundingClientRect().height),
    )
  end

  # The chart frame sends a fresh tab bar along when it arrives, so wait for it
  # before measuring one.
  def visit_settled(path, stats_id)
    visit path
    expect(page).to have_css("#stats-#{stats_id}")
  end

  def within_tabs(&) = within('nav[data-tabs]', &)

  # optimistic-nav moves the marking to the tapped tab before the page it
  # points to arrives. A tab that opens a menu holds links of its own, and
  # those are not tabs: dressed as one, the tapped tab took the size of a menu
  # entry for as long as the page took to load, and the whole bar jumped.
  it 'keeps the height of the tab bar while a page loads' do
    visit_settled '/house_power/all', 'all'
    height = tab_bar_height

    within_tabs { click_on 'Jahr' }

    expect(page).to have_current_path(%r{/house_power/\d{4}\z})
    expect(tab_bar_height).to eq(height)
  end

  context 'with a phone' do
    before { driven_by :playwright_mobile }

    # The current tab of a period opens a menu and wears the marking as a
    # button. On a phone, the marking slides from there to the tapped tab.
    it 'slides the marking from a tab with a menu' do
      visit_settled '/house_power/year', 'year'

      # The slide adds its marking to the bar at the tap
      page.execute_script(<<~JS)
        new MutationObserver((records) => {
          const added = records.flatMap((record) => [...record.addedNodes]);
          if (added.some((node) => node.style?.position === 'absolute'))
            document.documentElement.dataset.slid = '';
        }).observe(document.querySelector('nav[data-tabs]'), { childList: true });
      JS
      within_tabs { click_on 'Monat' }

      expect(page).to have_current_path(%r{/house_power/\d{4}-\d{2}\z})
      expect(page).to have_css('html[data-slid]')
    end
  end

  # The current tab opens a menu with the readings of its period. Picking one
  # navigates, and the bar keeps its height doing so.
  it 'navigates from the menu of the current tab' do
    visit_settled '/house_power/year', 'year'
    height = tab_bar_height

    within_tabs do
      click_on 'Jahr'
      click_on 'Letzte 12 Monate'
    end

    expect(page).to have_current_path('/house_power/P12M')
    expect(tab_bar_height).to eq(height)
  end
end
