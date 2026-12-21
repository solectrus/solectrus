describe 'Cash flow settings' do
  after { CashFlow.delete_all }

  context 'when admin user is logged in' do
    before { login_as_admin }

    # System tests are not transactional, so reset the persisted setting
    after { Setting.enable_amortization = true }

    it 'hides the amortization page from the navigation without a reload' do
      visit '/settings/cash_flows'

      expect(page).to have_css("#primary-nav-desktop a[href='/amortization']")

      select 'Für niemanden (Seite ausblenden)', from: 'Amortisationsrechnung anzeigen'

      expect(page).to have_text('Gespeichert')
      expect(page).to have_no_css("#primary-nav-desktop a[href='/amortization']")
      expect(Setting.enable_amortization).to be(false)
    end

    it 'creates an entry via modal' do
      visit '/settings/cash_flows'

      expect(page).to have_text('Noch keine Zahlungen')

      click_link 'Neue Zahlung'

      within '#modal' do
        fill_in 'cash_flow_date', with: '2023-08-01'
        fill_in 'cash_flow_amount', with: '-5000'
        fill_in 'cash_flow_note', with: 'Wechselrichter'
        click_on 'Speichern'
      end

      expect(page).to have_text('Gespeichert')

      # The list refreshes in place, without reloading the page.
      expect(page).to have_text('Wechselrichter')
      expect(page).to have_text('5.000')
    end

    it 'deletes an entry from the edit form' do
      CashFlow.create!(date: Date.new(2023, 8, 1), amount: -5000, note: 'Wechselrichter')
      visit '/settings/cash_flows'

      expect(page).to have_text('Wechselrichter')
      expect(page).to have_no_button('Löschen')

      click_on '01.08.2023'
      within('#modal') { accept_confirm_dialog { click_on 'Löschen' } }

      expect(page).to have_text('Noch keine Zahlungen')
    end

    # The save button of a narrow window stands in the title bar or in the head
    # of the sheet, and the modal of the desktop has neither
    it 'keeps the buttons of the modal when the window gets narrow' do
      CashFlow.create!(date: Date.new(2023, 8, 1), amount: -5000, note: 'Wechselrichter')
      visit '/settings/cash_flows'
      click_on '01.08.2023'
      expect(page).to have_css('#modal form')

      page.current_window.resize_to(800, 800)

      within '#modal' do
        expect(page).to have_button('Löschen', count: 1)
        fill_in 'cash_flow_note', with: 'Speicher'
        click_on 'Speichern'
      end

      expect(page).to have_text('Gespeichert').and have_text('Speicher')
      expect(CashFlow.sole.note).to eq('Speicher')
    ensure
      page.current_window.resize_to(1280, 800)
    end

    it 'asks before the modal closes with unsaved changes' do
      CashFlow.create!(date: Date.new(2023, 8, 1), amount: -5000, note: 'Wechselrichter')
      visit '/settings/cash_flows'

      click_on '01.08.2023'
      within('#modal') { fill_in 'cash_flow_note', with: 'Speicher' }

      message = dismiss_confirm_dialog { within('#modal') { click_on 'Schließen' } }
      expect(message).to eq('Änderungen verwerfen?')
      expect(page).to have_field('cash_flow_note', with: 'Speicher')

      accept_confirm_dialog { within('#modal') { click_on 'Schließen' } }
      expect(page).to have_no_css('#modal dialog')
      expect(CashFlow.last.note).to eq('Wechselrichter')
    end

    it 'discards the input that a save refused, in the modal and on a page' do
      CashFlow.create!(date: Date.new(2023, 8, 1), amount: -5000, note: 'Wechselrichter')
      visit '/settings/cash_flows'

      click_on '01.08.2023'
      within('#modal') do
        save_without_note
        click_on 'Änderungen verwerfen'

        expect(page).to have_field('cash_flow_note', with: 'Wechselrichter')
        expect(page).to have_field('cash_flow_date', with: '2023-08-01')
        expect(page).to have_button('Speichern', disabled: true)
      end

      visit '/settings/cash_flows/new'
      save_without_note
      click_on 'Änderungen verwerfen'

      expect(page).to have_no_css('form[data-form-dirty-unsaved-value]')
      expect(page).to have_no_field('cash_flow_date', with: '2023-09-15')
      expect(page).to have_button('Speichern', disabled: true)
    end

    def save_without_note
      fill_in 'cash_flow_date', with: '2023-09-15'
      fill_in 'cash_flow_amount', with: '-77'
      fill_in 'cash_flow_note', with: ' '
      click_on 'Speichern'
      expect(page).to have_css('form[data-form-dirty-unsaved-value]')
    end

    it 'closes the modal without unsaved changes at once' do
      CashFlow.create!(date: Date.new(2023, 8, 1), amount: -5000, note: 'Wechselrichter')
      visit '/settings/cash_flows'

      click_on '01.08.2023'
      within('#modal') { click_on 'Schließen' }

      expect(page).to have_no_css('#modal dialog')
      expect(page.document).to have_no_css('#confirm-dialog[open]')
    end
  end

  context 'when admin user is logged in on a phone' do
    before do
      driven_by :playwright_mobile
      login_as_admin
    end

    # The form opens in a sheet over the filtered list, and a save refreshes
    # that list with its filter
    it 'saves in a sheet over the filtered list' do
      CashFlow.create!(date: Date.new(2023, 8, 1), amount: -5000, note: 'Wechselrichter', category: 'investment')
      visit '/settings/cash_flows?category=investment'

      click_on '01.08.2023'
      within('dialog#modal-sheet') do
        expect(page).to have_css('h2', text: 'Zahlung bearbeiten')
        fill_in 'cash_flow_note', with: 'Neuer Wechselrichter'
        click_on 'Speichern'
      end

      expect(page).to have_no_css('dialog#modal-sheet[open]')
      expect(page).to have_current_path('/settings/cash_flows?category=investment')
      expect(page).to have_text('Neuer Wechselrichter')
    end
  end

  context 'when admin user is logged in with sponsoring' do
    before do
      allow(ApplicationPolicy).to receive(:amortization?).and_return(true)
      login_as_admin
    end

    # System tests are not transactional, so reset the persisted setting
    after { Setting.amortization_public = false }

    it 'shows the amortization calculation to all users' do
      visit '/settings/cash_flows'

      select 'Für alle Nutzer', from: 'Amortisationsrechnung anzeigen'

      expect(page).to have_text('Gespeichert')
      expect(Setting.amortization_public).to be(true)
    end
  end
end
