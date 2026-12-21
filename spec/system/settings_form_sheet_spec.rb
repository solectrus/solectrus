# On a phone, the lists of the settings open their forms in a sheet over the
# list. The prices have a spec of their own (settings_prices_mobile_spec.rb).
describe 'Settings forms in a sheet (mobile)' do
  before do
    driven_by :playwright_mobile
    login_as_admin
  end

  # A system spec runs without a transaction
  after { Bonus.delete_all }

  def in_sheet(title, &)
    within('dialog#modal-sheet') do
      expect(page).to have_css('h2', text: title)
      yield
    end
    expect(page).to have_no_css('dialog#modal-sheet[open]')
  end

  it 'adds, changes and deletes a bonus over the list' do
    visit '/settings/bonuses'

    click_on 'Neuer Bonus'
    in_sheet('Neuer Bonus') do
      fill_in 'bonus[amount]', with: '120'
      fill_in 'bonus[note]', with: 'Neukunde'
      click_on 'Speichern'
    end
    expect(page).to have_current_path('/settings/bonuses')

    find('a[data-ui--table-row--component-target]').click
    in_sheet('Bonus bearbeiten') do
      fill_in 'bonus[note]', with: 'Treue'
      click_on 'Speichern'
    end

    expect(page).to have_current_path('/settings/bonuses')
    expect(page).to have_text('Treue')
    expect(page).to have_no_text('Neukunde')

    find('a[data-ui--table-row--component-target]').click
    in_sheet('Bonus bearbeiten') { accept_confirm_dialog { click_on 'Löschen' } }

    expect(page).to have_current_path('/settings/bonuses')
    expect(page).to have_text('Noch kein Bonus')
  end
end
